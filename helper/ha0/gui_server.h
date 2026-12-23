// gui_server.h — tryb `gui serve`: minimalny serwer HTTP/1.1 wiazany na
// 127.0.0.1 dla mostka GUI (docs/GUI-MOSTEK.md). Jednowatkowy,
// nieblokujacy, deterministyczny; HTTP: jedno zadanie na polaczenie
// (brak keep-alive). Fala B: WebSocket /ws (RFC 6455, jeden klient) i
// statyczne assety UI z katalogu --ui-dir.

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <dlfcn.h>
#endif

#include <algorithm>
#include <array>
#include <cstring>
#include <sys/stat.h>
#include <deque>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <map>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "gui_window_manager.h"
#include "gui_ptt.h"

// Przenosny poll: WSAPoll ma taki sam kontrakt jak POSIX poll
// dla naszych flag (POLLIN/POLLOUT/POLLERR/POLLHUP).
#ifdef _WIN32
typedef WSAPOLLFD pollfd;
typedef ULONG nfds_t;
inline int pollSockets(pollfd* fds, nfds_t count, int timeoutMs) {
    return WSAPoll(fds, count, timeoutMs);
}
#else
inline int pollSockets(pollfd* fds, nfds_t count, int timeoutMs) {
    return ::poll(fds, count, timeoutMs);
}
#endif

namespace gui {

#ifdef _WIN32
using SocketFd = SOCKET;
const SocketFd kInvalidSocket = INVALID_SOCKET;
inline int lastSocketError() { return WSAGetLastError(); }
inline bool wouldBlock(int error) { return error == WSAEWOULDBLOCK; }
#else
using SocketFd = int;
const SocketFd kInvalidSocket = -1;
inline int lastSocketError() { return errno; }
inline bool wouldBlock(int error) {
    return error == EAGAIN || error == EWOULDBLOCK;
}
#endif

class Socket {
public:
    SocketFd fd = kInvalidSocket;
    Socket() = default;
    explicit Socket(SocketFd value) : fd(value) {}
    Socket(const Socket&) = delete;
    Socket& operator=(const Socket&) = delete;
    Socket(Socket&& other) noexcept : fd(other.fd) { other.fd = kInvalidSocket; }
    Socket& operator=(Socket&& other) noexcept {
        close();
        fd = other.fd;
        other.fd = kInvalidSocket;
        return *this;
    }
    ~Socket() { close(); }
    void close() {
        if (fd == kInvalidSocket) return;
#ifdef _WIN32
        closesocket(fd);
#else
        ::close(fd);
#endif
        fd = kInvalidSocket;
    }
    explicit operator bool() const { return fd != kInvalidSocket; }
};

class SocketRuntime {
public:
    SocketRuntime() {
#ifdef _WIN32
        WSADATA data;
        require(WSAStartup(MAKEWORD(2, 2), &data) == 0,
                "WSAStartup nie powiodl sie", "INTERNAL", 8);
#endif
    }
    ~SocketRuntime() {
#ifdef _WIN32
        WSACleanup();
#endif
    }
};

inline void setNonBlocking(SocketFd fd) {
#ifdef _WIN32
    u_long mode = 1;
    require(ioctlsocket(fd, FIONBIO, &mode) == 0,
            "nie mozna ustawic nieblokujacego gniazda", "INTERNAL", 8);
#else
    int flags = fcntl(fd, F_GETFL, 0);
    require(flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0,
            "nie mozna ustawic nieblokujacego gniazda", "INTERNAL", 8);
#endif
}

// --- minimalny skaner JSON: walidacja kopert /event bez pelnego DOM ---
// Pozwala odczytac liczbe "v" i string "type" z obiektu najwyzszego
// poziomu oraz iterowac po elementach tablicy kopert. Zadnych kopii
// tekstu: koperta trafia na kolejke jako surowy JSON (most nie
// interpretuje tresci — docs/GUI-MOSTEK.md).

class JsonCursor {
public:
    explicit JsonCursor(const std::string& text) : text(text) {}

    const std::string& raw() const { return text; }
    size_t pos() const { return position; }
    bool atEnd() const { return position >= text.size(); }

    void skipSpaces() {
        while (position < text.size() &&
               (text[position] == ' ' || text[position] == '\t' ||
                text[position] == '\n' || text[position] == '\r')) {
            ++position;
        }
    }

    bool expect(char wanted) {
        skipSpaces();
        if (position >= text.size() || text[position] != wanted) return false;
        ++position;
        return true;
    }

    bool readString(std::string& result) {
        skipSpaces();
        if (position >= text.size() || text[position] != '"') return false;
        ++position;
        result.clear();
        while (position < text.size()) {
            char c = text[position++];
            if (c == '\\') {
                if (position >= text.size()) return false;
                char escaped = text[position++];
                switch (escaped) {
                    case '"': result += '"'; break;
                    case '\\': result += '\\'; break;
                    case '/': result += '/'; break;
                    case 'n': result += '\n'; break;
                    case 't': result += '\t'; break;
                    case 'r': result += '\r'; break;
                    default: return false;
                }
            } else if (c == '"') {
                return true;
            } else {
                result += c;
            }
        }
        return false;
    }

    bool skipValue() {
        skipSpaces();
        if (position >= text.size()) return false;
        char c = text[position];
        if (c == '"') return skipStringRaw();
        if (c == '{' || c == '[') return skipComposite();
        return skipLiteral();
    }

    // Wyciaga pole <wanted> z obiektu najwyzszego poziomu (kursor stoi
    // na '{'). Po sukcesie kursor jest tuz za wartoscia pola.
    bool fieldNumber(const std::string& wanted, double& result) {
        return fieldValue(wanted, [&] {
            skipSpaces();
            size_t used = 0;
            try {
                result = std::stod(text.substr(position), &used);
            } catch (...) {
                return false;
            }
            position += used;
            return true;
        });
    }

    bool fieldString(const std::string& wanted, std::string& result) {
        return fieldValue(wanted, [&] { return readString(result); });
    }

private:
    const std::string& text;
    size_t position = 0;

    bool skipStringRaw() {
        if (position >= text.size() || text[position] != '"') return false;
        ++position;
        while (position < text.size()) {
            char c = text[position++];
            if (c == '\\') {
                if (position >= text.size()) return false;
                ++position;
            } else if (c == '"') {
                return true;
            }
        }
        return false;
    }

    bool skipLiteral() {
        size_t start = position;
        while (position < text.size() &&
               std::string("-+.0123456789eEtruefalsn").find(text[position])
                   != std::string::npos) {
            ++position;
        }
        return position > start;
    }

    bool skipComposite() {
        char open = text[position];
        char close = open == '{' ? '}' : ']';
        int depth = 0;
        while (position < text.size()) {
            char c = text[position];
            if (c == '"') {
                if (!skipStringRaw()) return false;
                continue;
            }
            ++position;
            if (c == open) ++depth;
            if (c == close && --depth == 0) return true;
        }
        return false;
    }

    template <typename Reader>
    bool fieldValue(const std::string& wanted, Reader reader) {
        if (!expect('{')) return false;
        skipSpaces();
        if (expect('}')) return false;
        for (;;) {
            std::string key;
            if (!readString(key)) return false;
            if (!expect(':')) return false;
            if (key == wanted) return reader();
            if (!skipValue()) return false;
            if (expect(',')) continue;
            if (expect('}')) return false;
            return false;
        }
    }
};

// Walidacja pojedynczej koperty: pole "v" == 1 (liczba) i niepusty
// string "type" — docs/GUI-MOSTEK.md.
inline bool validEnvelopeRef(const std::string& body, std::string& type) {
    double version = 0;
    {
        JsonCursor cursor(body);
        if (!cursor.fieldNumber("v", version) || version != 1) return false;
    }
    // Swiezy kursor per pole: fieldValue zaczyna od '{' obiektu.
    JsonCursor cursor(body);
    return cursor.fieldString("type", type) && !type.empty();
}

// Koperta /event: jeden obiekt albo tablica obiektow; kazdy musi miec
// v == 1 (liczba) i niepusty typ. Zwraca surowe teksty kopert.
inline bool collectEnvelopes(const std::string& body,
                             std::vector<std::string>& envelopes) {
    JsonCursor outer(body);
    outer.skipSpaces();
    if (outer.atEnd()) return false;
    bool array = body[outer.pos()] == '[';
    if (!outer.skipValue()) return false;
    outer.skipSpaces();
    if (!outer.atEnd()) return false;

    if (!array) {
        std::string type;
        if (!validEnvelopeRef(body, type)) return false;
        envelopes.push_back(body);
        return true;
    }
    // tablica: iteruj elementy kursorem pomocniczym
    JsonCursor inner(body);
    if (!inner.expect('[')) return false;
    inner.skipSpaces();
    if (inner.expect(']')) return envelopes.empty();
    for (;;) {
        size_t start = inner.pos();
        if (!inner.skipValue()) return false;
        std::string item = body.substr(start, inner.pos() - start);
        std::string type;
        if (!validEnvelopeRef(item, type)) return false;
        envelopes.push_back(item);
        inner.skipSpaces();
        if (inner.expect(']')) return true;
        if (!inner.expect(',')) return false;
    }
}

// --- SHA-1 + base64: reczna autoryzacja WebSocket (RFC 6455) ---
// Zero zewnetrznych zaleznosci; SHA-1 tu nie jest kryptografia, tylko
// element handshake'u zdefiniowanym przez standard.

class Sha1 {
public:
    Sha1() { reset(); }

    void reset() {
        state[0] = 0x67452301u; state[1] = 0xEFCDAB89u;
        state[2] = 0x98BADCFEu; state[3] = 0x10325476u;
        state[4] = 0xC3D2E1F0u;
        totalBytes = 0;
        buffered = 0;
    }

    void update(const uint8_t* data, size_t size) {
        totalBytes += size;
        while (size > 0) {
            size_t take = 64 - buffered;
            if (take > size) take = size;
            std::memcpy(block + buffered, data, take);
            buffered += take;
            data += take;
            size -= take;
            if (buffered == 64) {
                process(block);
                buffered = 0;
            }
        }
    }

    std::array<uint8_t, 20> digest() {
        uint64_t bits = totalBytes * 8;
        uint8_t marker = 0x80;
        update(&marker, 1);
        uint8_t zero = 0;
        if (buffered > 56) {
            while (buffered != 0) update(&zero, 1);
        }
        while (buffered != 56) update(&zero, 1);
        uint8_t lengthBytes[8];
        for (int i = 0; i < 8; ++i) {
            lengthBytes[i] = static_cast<uint8_t>(bits >> (56 - 8 * i));
        }
        // recznie: update zmienilby totalBytes, a liczymy z zamrozonego bits
        std::memcpy(block + buffered, lengthBytes, 8);
        buffered += 8;
        process(block);
        std::array<uint8_t, 20> out{};
        for (int i = 0; i < 5; ++i) {
            out[static_cast<size_t>(4 * i)] =
                static_cast<uint8_t>(state[i] >> 24);
            out[static_cast<size_t>(4 * i) + 1] =
                static_cast<uint8_t>(state[i] >> 16);
            out[static_cast<size_t>(4 * i) + 2] =
                static_cast<uint8_t>(state[i] >> 8);
            out[static_cast<size_t>(4 * i) + 3] =
                static_cast<uint8_t>(state[i]);
        }
        return out;
    }

private:
    uint32_t state[5];
    uint64_t totalBytes = 0;
    uint8_t block[64];
    size_t buffered = 0;

    static uint32_t rotate(uint32_t value, int bits) {
        return (value << bits) | (value >> (32 - bits));
    }

    void process(const uint8_t* chunk) {
        uint32_t w[80];
        for (int i = 0; i < 16; ++i) {
            w[i] = (static_cast<uint32_t>(chunk[4 * i]) << 24)
                | (static_cast<uint32_t>(chunk[4 * i + 1]) << 16)
                | (static_cast<uint32_t>(chunk[4 * i + 2]) << 8)
                | static_cast<uint32_t>(chunk[4 * i + 3]);
        }
        for (int i = 16; i < 80; ++i) {
            w[i] = rotate(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        }
        uint32_t a = state[0], b = state[1], c = state[2],
                 d = state[3], e = state[4];
        for (int i = 0; i < 80; ++i) {
            uint32_t f, k;
            if (i < 20) { f = (b & c) | (~b & d); k = 0x5A827999u; }
            else if (i < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1u; }
            else if (i < 60) {
                f = (b & c) | (b & d) | (c & d);
                k = 0x8F1BBCDCu;
            } else { f = b ^ c ^ d; k = 0xCA62C1D6u; }
            uint32_t temp = rotate(a, 5) + f + e + k + w[i];
            e = d;
            d = c;
            c = rotate(b, 30);
            b = a;
            a = temp;
        }
        state[0] += a; state[1] += b; state[2] += c;
        state[3] += d; state[4] += e;
    }
};

inline std::string base64Encode(const uint8_t* data, size_t size) {
    static const char* alphabet =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    for (size_t i = 0; i < size; i += 3) {
        uint32_t value = static_cast<uint32_t>(data[i]) << 16;
        if (i + 1 < size) value |= static_cast<uint32_t>(data[i + 1]) << 8;
        if (i + 2 < size) value |= static_cast<uint32_t>(data[i + 2]);
        out += alphabet[(value >> 18) & 63];
        out += alphabet[(value >> 12) & 63];
        out += i + 1 < size ? alphabet[(value >> 6) & 63] : '=';
        out += i + 2 < size ? alphabet[value & 63] : '=';
    }
    return out;
}

// Zwraca zdekodowane bajty albo pusty string przy zlym formacie.
inline std::string base64Decode(const std::string& text) {
    auto rank = [](char c) -> int {
        if (c >= 'A' && c <= 'Z') return c - 'A';
        if (c >= 'a' && c <= 'z') return c - 'a' + 26;
        if (c >= '0' && c <= '9') return c - '0' + 52;
        if (c == '+') return 62;
        if (c == '/') return 63;
        return -1;
    };
    std::string out;
    int value = 0, bits = -8;
    for (char c : text) {
        if (c == '=') break;
        int r = rank(c);
        if (r < 0) return "";
        value = (value << 6) | r;
        bits += 6;
        if (bits >= 0) {
            out += static_cast<char>((value >> bits) & 0xFF);
            bits -= 8;
        }
    }
    return out;
}

// Ramka serwera (niezamaskowana, FIN=1).
inline std::string wsFrame(unsigned opcode, const std::string& payload) {
    std::string frame;
    frame += static_cast<char>(0x80 | static_cast<char>(opcode));
    if (payload.size() < 126) {
        frame += static_cast<char>(payload.size());
    } else if (payload.size() < 65536) {
        frame += static_cast<char>(126);
        frame += static_cast<char>((payload.size() >> 8) & 0xFF);
        frame += static_cast<char>(payload.size() & 0xFF);
    } else {
        frame += static_cast<char>(127);
        for (int i = 7; i >= 0; --i) {
            frame += static_cast<char>(
                (payload.size() >> (8 * i)) & 0xFF);
        }
    }
    frame += payload;
    return frame;
}

// --- model serwera ---

struct Event {
    uint64_t seq;
    std::string json;
};

struct Request {
    std::string method;
    std::string path;
    std::map<std::string, std::string> query;
    std::map<std::string, std::string> headers;
    std::string body;
};

struct Connection {
    Socket socket;
    std::string incoming;
    std::string outgoing;
    bool respondAndClose = false;
    bool parked = false;
    uint64_t after = 0;
    uint64_t inboxAfter = 0;
    int64_t parkedAtMs = 0;
    // WebSocket: po handshake polaczenie mowi ramkami zamiast HTTP.
    bool isWebsocket = false;
    bool wsClosing = false;
};

inline std::string lower(std::string value) {
    for (char& c : value) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return value;
}

struct GuiRecordSession {
    std::string id;
    std::string dir;
    std::string status = "starting";
    std::string error;
    bool discard = false;
    int64_t createdMs = 0;
    int64_t updatedMs = 0;
};

struct GuiRecordManager {
    std::mutex mtx;
    std::map<std::string, GuiRecordSession> sessions;
    uint64_t counter = 0;

    ~GuiRecordManager() {
        for (const auto& kv : sessions) {
            const GuiRecordSession& s = kv.second;
            if (s.status == "starting" || s.status == "recording"
                    || s.status == "stopping") {
                try {
                    RecordPaths p = recordPaths(s.id, s.dir);
                    writeTextFile(p.stop, "shutdown\n");
                } catch (...) { /* best effort */ }
            }
        }
    }
};

inline bool validRecordId(const std::string& id) {
    if (id.empty() || id.size() > 128) return false;
    for (unsigned char c : id) {
        if (!(std::isalnum(c) || c == '_' || c == '-')) return false;
    }
    return true;
}

inline std::vector<std::string> recordPathsCleanup(const RecordPaths& paths) {
    return {paths.state, paths.result, paths.stop, paths.lock, paths.log};
}

// Uruchamia proces pomocniczy (CLI) z przekierowaniem wyjscia do logu i
// twardym limitem czasu — wykonywane WYLACZNIE na watkach roboczych, nigdy
// na glownej petli serwera GUI.
inline bool runGuiChildProcess(const std::vector<std::string>& extraArgs,
                               const std::string& logPath, int timeoutMs) {
    const std::string exe = selfExecutablePath();
    if (exe.empty() || extraArgs.empty()) return false;
#ifdef _WIN32
    auto quoteWin = [](const std::string& s) {
        std::string out = "\"";
        size_t slashes = 0;
        for (char c : s) {
            if (c == '\\') {
                ++slashes;
            } else if (c == '"') {
                out.append(slashes * 2 + 1, '\\');
                out += '"';
                slashes = 0;
            } else {
                out.append(slashes, '\\');
                slashes = 0;
                out += c;
            }
        }
        out.append(slashes * 2, '\\');
        return out + "\"";
    };
    std::string line = quoteWin(exe);
    for (const auto& part : extraArgs) line += " " + quoteWin(part);

    SECURITY_ATTRIBUTES sa{};
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;
    HANDLE hLog = CreateFileA(logPath.c_str(), GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, CREATE_ALWAYS,
        FILE_ATTRIBUTE_NORMAL, nullptr);
    STARTUPINFOA si{};
    si.cb = sizeof(si);
    if (hLog != INVALID_HANDLE_VALUE) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdOutput = hLog;
        si.hStdError = hLog;
    }
    HANDLE hIn = GetStdHandle(STD_INPUT_HANDLE);
    if (hIn != nullptr && hIn != INVALID_HANDLE_VALUE) si.hStdInput = hIn;
    std::vector<char> cmd(line.begin(), line.end());
    cmd.push_back('\0');
    PROCESS_INFORMATION pi{};
    BOOL ok = CreateProcessA(exe.c_str(), cmd.data(), nullptr, nullptr,
        hLog != INVALID_HANDLE_VALUE ? TRUE : FALSE, CREATE_NO_WINDOW,
        nullptr, nullptr, &si, &pi);
    if (hLog != INVALID_HANDLE_VALUE) CloseHandle(hLog);
    if (!ok) {
        if (pi.hProcess) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
        return false;
    }
    CloseHandle(pi.hThread);
    DWORD waitRc = WaitForSingleObject(pi.hProcess, static_cast<DWORD>(timeoutMs));
    DWORD exitCode = 1;
    if (waitRc == WAIT_OBJECT_0) {
        GetExitCodeProcess(pi.hProcess, &exitCode);
    } else {
        TerminateProcess(pi.hProcess, 1);
        WaitForSingleObject(pi.hProcess, 2000);
    }
    CloseHandle(pi.hProcess);
    return waitRc == WAIT_OBJECT_0 && exitCode == 0;
#else
    std::vector<std::string> full = {exe};
    for (const auto& a : extraArgs) full.push_back(a);
    pid_t pid = fork();
    if (pid < 0) return false;
    if (pid == 0) {
        int fd = ::open(logPath.c_str(), O_CREAT | O_WRONLY | O_TRUNC, 0600);
        if (fd >= 0) {
            dup2(fd, STDOUT_FILENO);
            dup2(fd, STDERR_FILENO);
            close(fd);
        }
        int nul = ::open("/dev/null", O_RDONLY);
        if (nul >= 0) { dup2(nul, STDIN_FILENO); close(nul); }
        std::vector<char*> argv;
        for (auto& s : full) argv.push_back(const_cast<char*>(s.c_str()));
        argv.push_back(nullptr);
        execv(exe.c_str(), argv.data());
        _exit(127);
    }
    int64_t deadline = monotonicMs() + timeoutMs;
    int status = 0;
    for (;;) {
        pid_t done = waitpid(pid, &status, WNOHANG);
        if (done == pid) return WIFEXITED(status) && WEXITSTATUS(status) == 0;
        if (done < 0 && errno != EINTR) return false;
        if (monotonicMs() > deadline) {
            kill(pid, SIGKILL);
            while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {}
            return false;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(25));
    }
#endif
}

inline void launchRecordStopWorker(const std::shared_ptr<GuiRecordManager>& mgr,
                                   const std::string& id,
                                   const std::string& dir) {
    auto task = [mgr, id, dir]() {
        try {
            RecordPaths paths = recordPaths(id, dir);
            const std::string resultFile =
                (std::filesystem::path(dir) / "cli-stop-result.json").string();
            const std::string logFile =
                (std::filesystem::path(dir) / "cli-stop.log").string();
            bool stopped = false;
            for (int attempt = 0; attempt < 30 && !stopped; ++attempt) {
                std::vector<std::string> args = {
                    "record", "stop", "--session", id, "--dir", dir,
                    "--reason", "ui-stop", "--result", resultFile
                };
                runGuiChildProcess(args, logFile, 12000);
                std::string st = stateString(readState(paths), "status", "");
                if (st == "stopped") { stopped = true; break; }
                if (st == "failed") break;
                std::this_thread::sleep_for(std::chrono::milliseconds(150));
            }
            std::lock_guard<std::mutex> lock(mgr->mtx);
            auto it = mgr->sessions.find(id);
            if (it == mgr->sessions.end()) return;
            it->second.status = stopped ? "stopped" : "error";
            if (!stopped) it->second.error = "stop-failed";
            it->second.updatedMs = monotonicMs();
        } catch (...) {
            std::lock_guard<std::mutex> lock(mgr->mtx);
            auto it = mgr->sessions.find(id);
            if (it != mgr->sessions.end()) {
                it->second.status = "error";
                it->second.error = "stop-exception";
                it->second.updatedMs = monotonicMs();
            }
        }
    };
    try {
        std::thread(task).detach();
    } catch (...) {
        std::lock_guard<std::mutex> lock(mgr->mtx);
        auto it = mgr->sessions.find(id);
        if (it != mgr->sessions.end()) {
            it->second.status = "error";
            it->second.error = "thread-failed";
            it->second.updatedMs = monotonicMs();
        }
    }
}

class GuiServer {
public:
    GuiServer(uint32_t requestedPort, std::string authToken,
              int64_t leaseMilliseconds, std::string staticUiDir = "")
        : token(std::move(authToken)), leaseMs(leaseMilliseconds),
          uiDir(std::move(staticUiDir)) {
        lastPingMs = monotonicMs();
        Socket listener;
        listener.fd = socket(AF_INET, SOCK_STREAM, 0);
        require(listener.fd != kInvalidSocket,
                "nie mozna utworzyc gniazda", "INTERNAL", 8);
        int reuse = 1;
        setsockopt(listener.fd, SOL_SOCKET, SO_REUSEADDR,
                   reinterpret_cast<const char*>(&reuse), sizeof(reuse));
        sockaddr_in address{};
        address.sin_family = AF_INET;
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        address.sin_port = htons(static_cast<uint16_t>(requestedPort));
        require(bind(listener.fd, reinterpret_cast<sockaddr*>(&address),
                     sizeof(address)) == 0,
                "nie mozna zbindowac 127.0.0.1 (port zajety?)", "BUSY", 5);
        require(listen(listener.fd, 16) == 0,
                "listen nie powiodl sie", "INTERNAL", 8);
        setNonBlocking(listener.fd);
        socklen_t length = sizeof(address);
        require(getsockname(listener.fd, reinterpret_cast<sockaddr*>(&address),
                            &length) == 0,
                "getsockname nie powiodl sie", "INTERNAL", 8);
        port = ntohs(address.sin_port);
        listenSocket = std::move(listener);
    }

    uint16_t port;

    void setWindowConfig(const WindowManagerConfig& cfg) {
        windows.configure(cfg);
        windows.onError = [this](const std::string& message) {
            enqueueUi(std::string("{\"v\":1,\"type\":\"window-error\",\"payload\":{\"message\":\"")
                + wmJsonEscape(message) + "\"}}");
        };
        windowEvalEnabled_ = cfg.evalEnabled;
    }

    void setAppMeta(const std::string& version, const std::string& buildDate) {
        appVersion = version;
        appBuildDate = buildDate;
    }

    // Petla serwera; zwraca status zakonczenia do wyniku (success()).
    // Shutdown dopiero po wyslaniu odpowiedzi na /shutdown — inaczej
    // helper wychodzi, zanim klient dostanie 200 (RemoteDisconnected).
    std::string run() {
        if (windows.autostartHidden()) windows.startHidden();
        enqueueShim("{\"v\":1,\"type\":\"hello\",\"payload\":{\"protocol\":1}}");
        wsPresentPrev_ = wsClient() != nullptr;
        std::string status;
        for (;;) {
            sweepParked();
            sweepRecordSessions();
            pollOnce();
            windows.tick();
            ptt.tick(windows.isWindowFocused(),
                     [this](const std::string& env) { enqueueShim(env); });
            syncWsPresence();
            if (pendingShutdown) {
                bool busy = false;
                for (auto& connection : connections) {
                    if (!connection.outgoing.empty()) busy = true;
                }
                if (!busy) {
                    status = "shutdown";
                    break;
                }
            }
            if (monotonicMs() - lastPingMs > leaseMs) {
                status = "lease-expired";
                break;
            }
        }
        windows.closeNow();
        return status;
    }

private:
    static const int64_t kPollTickMs = 200;
    static const int64_t kLongPollMs = 25000;

    // WSA musi zyc tak dlugo jak gniazda (Windows); na POSIX pusty.
    SocketRuntime socketRuntime;
    Socket listenSocket;
    std::string token;
    int64_t leaseMs;
    int64_t lastPingMs = 0;
    bool pendingShutdown = false;
    uint64_t nextShimSeq = 1;
    std::deque<Event> shimQueue;
    // Kolejka UI -> shim (WebSocket); zbierana przez shim z /poll.
    uint64_t nextUiSeq = 1;
    std::deque<Event> uiQueue;
    std::vector<Connection> connections;
    std::string uiDir;
    WindowManager windows;
    PttMonitor ptt;
    bool wsPresentPrev_ = false;
    bool windowEvalEnabled_ = false;
    std::shared_ptr<GuiRecordManager> recordMgr =
        std::make_shared<GuiRecordManager>();
    uint64_t imageSeq = 0;
    int64_t lastRecordSweepMs = 0;
    std::deque<std::string> clientEvents;
    std::string appVersion, appBuildDate;

    Connection* wsClient() {
        for (auto& connection : connections) {
            if (connection.isWebsocket && connection.socket) {
                return &connection;
            }
        }
        return nullptr;
    }

    void enqueueShim(std::string json) {
        uint64_t seq = nextShimSeq++;
        shimQueue.push_back({seq, json});
        if (Connection* client = wsClient()) {
            if (!client->wsClosing) {
                client->outgoing += wsFrame(0x1, withSeq(seq, json));
            }
        }
    }

    void enqueueUi(std::string json) {
        uiQueue.push_back({nextUiSeq++, std::move(json)});
    }

    void sweepParked() {
        int64_t nowMs = monotonicMs();
        for (auto& connection : connections) {
            if (!connection.parked) continue;
            std::string events;
            uint64_t next = connection.after;
            drainShim(connection.after, events, next);
            std::string inbox;
            uint64_t inboxNext = connection.inboxAfter;
            drainUi(connection.inboxAfter, inbox, inboxNext);
            bool timeout = nowMs - connection.parkedAtMs >= kLongPollMs;
            if (!events.empty() || !inbox.empty() || !clientEvents.empty()
                    || timeout) {
                std::string clients = drainClientEvents();
                connection.parked = false;
                respond(connection, 200,
                        pollBody(events, next, inbox, inboxNext, clients));
            }
        }
    }

    void syncWsPresence() {
        bool present = wsClient() != nullptr;
        if (present != wsPresentPrev_) {
            wsPresentPrev_ = present;
            clientEvents.push_back(present
                ? "{\"event\":\"connected\"}"
                : "{\"event\":\"disconnected\"}");
        }
    }

    std::string drainClientEvents() {
        std::string out;
        while (!clientEvents.empty()) {
            if (!out.empty()) out += ",";
            out += clientEvents.front();
            clientEvents.pop_front();
        }
        return out;
    }

    static std::string pollBody(const std::string& events, uint64_t next,
                                const std::string& inbox, uint64_t inboxNext,
                                const std::string& clients) {
        std::string out = std::string("{\"events\":[") + events
            + "],\"next\":" + std::to_string(next) + ",\"inbox\":["
            + inbox + "],\"inboxNext\":" + std::to_string(inboxNext);
        if (!clients.empty()) out += ",\"clients\":[" + clients + "]";
        return out + "}";
    }

    // Koperta w protokole ma pole seq nadawane przez helper
    // (docs/GUI-MOSTEK.md). Surowy JSON z kolejki jest obiektem —
    // wstrzykujemy seq tuz po otwierajacej klamrze.
    static std::string withSeq(uint64_t seq, const std::string& envelope) {
        size_t at = 0;
        while (at < envelope.size()
            && std::isspace(static_cast<unsigned char>(envelope[at]))) {
            ++at;
        }
        return std::string("{\"seq\":") + std::to_string(seq) + ","
            + envelope.substr(at + 1);
    }

    // Klient moze przeskoczyc seq (after pomija) — konsument pojedynczy,
    // wiec zdarzenia <= after trwale pomijane, a wszystkie > after leca
    // w tej odpowiedzi (docs/GUI-MOSTEK.md).
    void drainShim(uint64_t after, std::string& events, uint64_t& next) {
        while (!shimQueue.empty()) {
            Event event = std::move(shimQueue.front());
            shimQueue.pop_front();
            if (event.seq <= after) continue;
            if (!events.empty()) events += ",";
            events += withSeq(event.seq, event.json);
            next = event.seq;
        }
    }

    void drainUi(uint64_t after, std::string& events, uint64_t& next) {
        while (!uiQueue.empty()) {
            Event event = std::move(uiQueue.front());
            uiQueue.pop_front();
            if (event.seq <= after) continue;
            if (!events.empty()) events += ",";
            events += withSeq(event.seq, event.json);
            next = event.seq;
        }
    }

    static const char* reasonPhrase(int code) {
        return code == 200 ? "200 OK"
            : code == 400 ? "400 Bad Request"
            : code == 403 ? "403 Forbidden"
            : code == 409 ? "409 Conflict"
            : code == 500 ? "500 Internal Server Error" : "404 Not Found";
    }

    void respondRaw(Connection& connection, int code,
                    const std::string& contentType, const std::string& body) {
        connection.outgoing = std::string("HTTP/1.1 ") + reasonPhrase(code)
            + "\r\nContent-Type: " + contentType
            + "\r\nContent-Length: " + std::to_string(body.size())
            + "\r\nConnection: close\r\n\r\n" + body;
        connection.respondAndClose = true;
    }

    void respond(Connection& connection, int code, const std::string& body) {
        respondRaw(connection, code, "application/json", body);
    }

    bool authorized(const Request& request) const {
        auto queryToken = request.query.find("token");
        if (queryToken != request.query.end() && queryToken->second == token) {
            return true;
        }
        auto header = request.headers.find("authorization");
        if (header == request.headers.end()) return false;
        const std::string prefix = "Bearer ";
        return header->second.compare(0, prefix.size(), prefix) == 0
            && header->second.substr(prefix.size()) == token;
    }

    void handle(Connection& connection, const Request& request,
                size_t headerEnd) {
        const bool isStatic = request.method == "GET"
            && request.path != "/ws" && request.path != "/poll";
        if (!isStatic && !authorized(request)) {
            respond(connection, 403, "{\"error\":\"forbidden\"}");
            return;
        }
        if (request.method == "GET" && request.path == "/ws") {
            handleWs(connection, request, headerEnd);
            return;
        }
        if (request.method == "GET" && request.path == "/") {
            handleStatic(connection, "index.html", true);
            return;
        }
        if (request.method == "GET"
            && request.path.rfind("/ui/", 0) == 0) {
            handleStatic(connection, request.path.substr(1), false);
            return;
        }
        if (request.method == "GET" && request.path == "/poll") {
            handlePoll(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/event") {
            handleEvent(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/ping") {
            lastPingMs = monotonicMs();
            respond(connection, 200, "{\"ok\":true}");
            return;
        }
        if (request.method == "POST" && request.path == "/shutdown") {
            pendingShutdown = true;
            respond(connection, 200, "{\"ok\":true}");
            return;
        }
        if (request.method == "POST" && request.path == "/window") {
            handleWindow(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/ptt") {
            handlePtt(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/image/png") {
            handleImagePng(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/record/start") {
            handleRecordStart(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/record/state") {
            handleRecordState(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/record/stop") {
            handleRecordStop(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/record/wav") {
            handleRecordWav(connection, request);
            return;
        }
        if (request.method == "POST" && request.path == "/window/eval") {
            if (!windowEvalEnabled_) {
                respond(connection, 404, "{\"error\":\"not-found\"}");
            } else {
                handleWindowEval(connection, request);
            }
            return;
        }
#ifdef ARKSZEPT_TEST_HOOKS
        if (request.method == "POST" && request.path == "/ptt-test-keys") {
            handlePttTestKeys(connection, request);
            return;
        }
#endif
        if (request.method == "GET" && request.path.size() > 1
                && request.path[0] == '/') {
            handleStatic(connection, request.path.substr(1), false);
            return;
        }
        respond(connection, 404, "{\"error\":\"not-found\"}");
    }

    struct TempDirGuard {
        std::string path;
        ~TempDirGuard() {
            if (path.empty()) return;
            std::error_code ec;
            std::filesystem::remove_all(path, ec);
        }
    };

    void handleImagePng(Connection& connection, const Request& request) {
        if (request.body.size() < 12 || request.body.size() > 16 * 1024 * 1024) {
            respond(connection, 400, "{\"error\":\"bad-image\"}");
            return;
        }
        try {
            const uint64_t seq = ++imageSeq;
            std::filesystem::path dir = std::filesystem::temp_directory_path()
                / ("arkszept-img-" + std::to_string(seq) + "-"
                   + std::to_string(monotonicMs()));
            std::error_code ec;
            if (!std::filesystem::create_directories(dir, ec) && ec) {
                respond(connection, 400, "{\"error\":\"temp-failed\"}");
                return;
            }
            TempDirGuard guard{dir.string()};
            const std::string inPath = (dir / "input.bin").string();
            const std::string outPath = (dir / "output.png").string();
            writeFile(inPath, Bytes(request.body.begin(), request.body.end()));
            Image img = decodeImage(inPath);
            writePng(outPath, img);
            Bytes png = readFile(outPath);
            if (png.empty()) {
                respond(connection, 400, "{\"error\":\"image-decode-failed\"}");
                return;
            }
            std::string body(png.begin(), png.end());
            respondRaw(connection, 200, "image/png", body);
        } catch (const std::exception&) {
            respond(connection, 400, "{\"error\":\"image-decode-failed\"}");
        } catch (...) {
            respond(connection, 400, "{\"error\":\"image-decode-failed\"}");
        }
    }

    static bool parseRecordId(const Request& request, std::string& id) {
        id.clear();
        if (!validJsonObjectBody(request.body)) return false;
        JsonCursor field(request.body);
        if (!field.fieldString("id", id)) return false;
        return validRecordId(id);
    }

    void handleRecordStart(Connection& connection, const Request& request) {
        if (!request.body.empty() && !validJsonObjectBody(request.body)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string id;
        std::string dir;
        {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            int active = 0;
            for (const auto& kv : recordMgr->sessions) {
                const std::string& st = kv.second.status;
                if (st == "starting" || st == "recording" || st == "stopping") ++active;
            }
            if (active >= 4) {
                respond(connection, 409, "{\"error\":\"busy\"}");
                return;
            }
            id = "r" + std::to_string(++recordMgr->counter) + "_"
                + std::to_string(monotonicMs() % 1000000);
            dir = (std::filesystem::temp_directory_path() / ("arkszept-" + id)).string();
            std::error_code ec;
            std::filesystem::create_directories(dir, ec);
            if (ec || !std::filesystem::is_directory(dir)) {
                respond(connection, 400, "{\"error\":\"temp-failed\"}");
                return;
            }
            GuiRecordSession s;
            s.id = id;
            s.dir = dir;
            s.status = "starting";
            s.createdMs = monotonicMs();
            s.updatedMs = s.createdMs;
            recordMgr->sessions[id] = s;
        }

        const auto mgr = recordMgr;
        auto task = [mgr, id, dir]() {
            try {
                RecordPaths paths = recordPaths(id, dir);
                const std::string resultFile =
                    (std::filesystem::path(dir) / "cli-start-result.json").string();
                const std::string logFile =
                    (std::filesystem::path(dir) / "cli-start.log").string();
                std::vector<std::string> args = {
                    "record", "start", "--session", id, "--dir", dir,
                    "--max-ms", "30000", "--bind", "F5", "--result", resultFile
                };
                bool okRun = runGuiChildProcess(args, logFile, 12000);
                std::string rawState = readState(paths);
                std::string st = stateString(rawState, "status", "");
                std::lock_guard<std::mutex> lock(mgr->mtx);
                auto it = mgr->sessions.find(id);
                if (it == mgr->sessions.end()) return;
                it->second.updatedMs = monotonicMs();
                if (it->second.status == "stopping") return;
                if (okRun && st == "recording") {
                    it->second.status = "recording";
                } else {
                    it->second.status = "error";
                    it->second.error = stateString(rawState, "errorCode", "DEVICE");
                }
            } catch (...) {
                std::lock_guard<std::mutex> lock(mgr->mtx);
                auto it = mgr->sessions.find(id);
                if (it != mgr->sessions.end()) {
                    if (it->second.status != "stopping") {
                        it->second.status = "error";
                        it->second.error = "start-exception";
                    }
                    it->second.updatedMs = monotonicMs();
                }
            }
        };
        try {
            std::thread(task).detach();
        } catch (...) {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            recordMgr->sessions.erase(id);
            std::error_code ec;
            std::filesystem::remove_all(dir, ec);
            respond(connection, 500, "{\"error\":\"thread-failed\"}");
            return;
        }
        respond(connection, 200, std::string("{\"ok\":true,\"id\":\"") + id + "\"}");
    }

    void handleRecordState(Connection& connection, const Request& request) {
        std::string id;
        if (!parseRecordId(request, id)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string status, err, dir;
        {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            auto it = recordMgr->sessions.find(id);
            if (it == recordMgr->sessions.end()) {
                respond(connection, 404, "{\"error\":\"not-found\"}");
                return;
            }
            status = it->second.status;
            err = it->second.error;
            dir = it->second.dir;
        }
        if (status == "recording") {
            try {
                RecordPaths paths = recordPaths(id, dir);
                std::string raw = readState(paths);
                std::string diskSt = stateString(raw, "status", "");
                if (diskSt == "stopped" || diskSt == "failed") {
                    std::lock_guard<std::mutex> lock(recordMgr->mtx);
                    auto it = recordMgr->sessions.find(id);
                    if (it != recordMgr->sessions.end() && it->second.status == "recording") {
                        it->second.status = (diskSt == "stopped") ? "stopped" : "error";
                        if (diskSt == "failed") {
                            it->second.error = stateString(raw, "errorCode", "DEVICE");
                        }
                        it->second.updatedMs = monotonicMs();
                        status = it->second.status;
                        err = it->second.error;
                    }
                }
            } catch (...) { /* zostaw ostatni znany stan */ }
        }
        respond(connection, 200, std::string("{\"ok\":true,\"state\":\"")
            + status + "\",\"error\":\"" + wmJsonEscape(err) + "\"}");
    }

    void handleRecordStop(Connection& connection, const Request& request) {
        std::string id;
        if (!parseRecordId(request, id)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string compact = request.body;
        compact.erase(std::remove(compact.begin(), compact.end(), ' '), compact.end());
        const bool discard = compact.find("\"discard\":true") != std::string::npos;
        std::string dir;
        std::string curStatus;
        {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            auto it = recordMgr->sessions.find(id);
            if (it == recordMgr->sessions.end()) {
                respond(connection, 404, "{\"error\":\"not-found\"}");
                return;
            }
            curStatus = it->second.status;
            dir = it->second.dir;
            it->second.discard = it->second.discard || discard;
            if (it->second.status == "stopping") {
                respond(connection, 200, "{\"ok\":true,\"state\":\"stopping\"}");
                return;
            }
            if (it->second.status == "stopped" || it->second.status == "error") {
                recordMgr->sessions.erase(it);
                std::error_code ec;
                std::filesystem::remove_all(dir, ec);
                respond(connection, 200, "{\"ok\":true,\"state\":\"stopped\"}");
                return;
            }
            it->second.status = "stopping";
            it->second.updatedMs = monotonicMs();
        }
        launchRecordStopWorker(recordMgr, id, dir);
        respond(connection, 200, "{\"ok\":true,\"state\":\"stopping\"}");
    }

    void handleRecordWav(Connection& connection, const Request& request) {
        std::string id;
        if (!parseRecordId(request, id)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string dir;
        {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            auto it = recordMgr->sessions.find(id);
            if (it == recordMgr->sessions.end()) {
                respond(connection, 404, "{\"error\":\"not-found\"}");
                return;
            }
            if (it->second.status != "stopped") {
                respond(connection, 409, "{\"error\":\"not-stopped\"}");
                return;
            }
            dir = it->second.dir;
        }
        try {
            RecordPaths paths = recordPaths(id, dir);
            if (!std::filesystem::is_regular_file(paths.output)) {
                respond(connection, 404, "{\"error\":\"not-found\"}");
                return;
            }
            Bytes wav = readFile(paths.output);
            if (wav.size() < 44 || std::memcmp(wav.data(), "RIFF", 4) != 0
                    || std::memcmp(wav.data() + 8, "WAVE", 4) != 0) {
                respond(connection, 409, "{\"error\":\"invalid-wav\"}");
                return;
            }
            std::string body(wav.begin(), wav.end());
            respondRaw(connection, 200, "audio/wav", body);
            {
                std::lock_guard<std::mutex> lock(recordMgr->mtx);
                recordMgr->sessions.erase(id);
            }
            std::error_code ec;
            std::filesystem::remove_all(dir, ec);
        } catch (const std::exception&) {
            respond(connection, 409, "{\"error\":\"wav-read-failed\"}");
        }
    }

    void sweepRecordSessions() {
        const int64_t nowMs = monotonicMs();
        if (nowMs - lastRecordSweepMs < 1000) return;
        lastRecordSweepMs = nowMs;
        std::vector<std::string> dirsToRemove;
        struct StopJob { std::string id; std::string dir; };
        std::vector<StopJob> staleToStop;
        {
            std::lock_guard<std::mutex> lock(recordMgr->mtx);
            for (auto it = recordMgr->sessions.begin(); it != recordMgr->sessions.end();) {
                GuiRecordSession& s = it->second;
                if ((s.status == "stopped" || s.status == "error")
                        && nowMs - s.updatedMs > 60000) {
                    dirsToRemove.push_back(s.dir);
                    it = recordMgr->sessions.erase(it);
                    continue;
                }
                if ((s.status == "recording" || s.status == "starting")
                        && nowMs - s.createdMs > 90000) {
                    s.status = "stopping";
                    s.discard = true;
                    s.updatedMs = nowMs;
                    staleToStop.push_back({s.id, s.dir});
                }
                ++it;
            }
        }
        for (const auto& d : dirsToRemove) {
            std::error_code ec;
            std::filesystem::remove_all(d, ec);
        }
        for (const auto& job : staleToStop) {
            launchRecordStopWorker(recordMgr, job.id, job.dir);
        }
    }

    void handleWindow(Connection& connection, const Request& request) {
        JsonCursor shape(request.body);
        shape.skipSpaces();
        if (shape.atEnd() || request.body[shape.pos()] != '{') {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        JsonCursor check(request.body);
        if (!check.skipValue()) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        check.skipSpaces();
        if (!check.atEnd()) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string action;
        JsonCursor field(request.body);
        if (!field.fieldString("action", action)
                || (action != "show-or-focus" && action != "close")) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string result = action == "show-or-focus"
            ? windows.showOrFocus() : windows.closeGraceful();
        respond(connection, 200, std::string("{\"ok\":true,\"action\":\"")
            + result + "\",\"pid\":"
            + std::to_string(windows.childPid()) + "}");
    }

    // Parametr seq (after / inboxAfter): same cyfry; brak = 0; zly = 400.
    static bool parseSeq(const Request& request, const char* name,
                         uint64_t& value) {
        auto it = request.query.find(name);
        if (it == request.query.end()) {
            value = 0;
            return true;
        }
        bool digits = !it->second.empty();
        for (char c : it->second) digits = digits && std::isdigit(c);
        try {
            if (digits) value = std::stoull(it->second);
        } catch (...) {
            digits = false;
        }
        return digits;
    }

    void handlePoll(Connection& connection, const Request& request) {
        uint64_t after = 0;
        uint64_t inboxAfter = 0;
        if (!parseSeq(request, "after", after)
            || !parseSeq(request, "inboxAfter", inboxAfter)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string events;
        uint64_t next = after;
        drainShim(after, events, next);
        std::string inbox;
        uint64_t inboxNext = inboxAfter;
        drainUi(inboxAfter, inbox, inboxNext);
        if (!events.empty() || !inbox.empty() || !clientEvents.empty()) {
            std::string clients = drainClientEvents();
            respond(connection, 200,
                    pollBody(events, next, inbox, inboxNext, clients));
            return;
        }
        connection.parked = true;
        connection.after = after;
        connection.inboxAfter = inboxAfter;
        connection.parkedAtMs = monotonicMs();
    }

    // --- WebSocket (RFC 6455): jeden klient, ramki tekstowe = koperty ---
    // Klient testowy: helper/ha0/test_gui_ws.py; kontrakt GUI-MOSTEK.md.

    void wsSendClose(Connection& connection, uint16_t code) {
        std::string payload;
        payload += static_cast<char>((code >> 8) & 0xFF);
        payload += static_cast<char>(code & 0xFF);
        connection.outgoing += wsFrame(0x8, payload);
        connection.wsClosing = true;
    }

    void handleWs(Connection& connection, const Request& request,
                  size_t headerEnd) {
        if (wsClient()) {
            respond(connection, 409, "{\"error\":\"conflict\"}");
            return;
        }
        auto upgrade = request.headers.find("upgrade");
        auto connectionHeader = request.headers.find("connection");
        auto version = request.headers.find("sec-websocket-version");
        auto key = request.headers.find("sec-websocket-key");
        bool wantsUpgrade = upgrade != request.headers.end()
            && lower(upgrade->second).find("websocket") != std::string::npos
            && connectionHeader != request.headers.end()
            && lower(connectionHeader->second).find("upgrade")
                != std::string::npos;
        bool keyOk = key != request.headers.end()
            && base64Decode(key->second).size() == 16;
        if (!wantsUpgrade || version == request.headers.end()
            || version->second != "13" || !keyOk) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        Sha1 sha1;
        std::string source = key->second + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
        sha1.update(reinterpret_cast<const uint8_t*>(source.data()),
                    source.size());
        auto digest = sha1.digest();
        connection.outgoing = std::string(
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            "Sec-WebSocket-Accept: ")
            + base64Encode(digest.data(), digest.size())
            + "\r\n\r\n";
        connection.isWebsocket = true;
        connection.incoming.erase(0, headerEnd + 4);
        // Kazdy klient WS dostaje dokladnie jedno hello: zalegla kolejka
        // shim->UI (m.in. startowe hello z run()) albo — gdy pusta —
        // syntetyczne hello per polaczenie. Seq monotoniczny per kierunek.
        if (shimQueue.empty()) {
            uint64_t seq = nextShimSeq++;
            connection.outgoing += wsFrame(0x1, withSeq(seq,
                "{\"v\":1,\"type\":\"hello\",\"payload\":{\"protocol\":1}}"));
        }
        while (!shimQueue.empty()) {
            Event event = std::move(shimQueue.front());
            shimQueue.pop_front();
            connection.outgoing += wsFrame(0x1, withSeq(event.seq, event.json));
        }
        processWs(connection);
    }

    static const size_t kMaxWsPayload = 65536;

    void processWs(Connection& connection) {
        std::string& incoming = connection.incoming;
        for (;;) {
            if (connection.wsClosing) {
                if (connection.outgoing.empty()) connection.socket.close();
                return;
            }
            if (incoming.size() < 2) return;
            unsigned char first =
                static_cast<unsigned char>(incoming[0]);
            unsigned char second =
                static_cast<unsigned char>(incoming[1]);
            bool fin = (first & 0x80) != 0;
            unsigned opcode = first & 0x0F;
            bool masked = (second & 0x80) != 0;
            uint64_t length = second & 0x7F;
            size_t headerSize = 2;
            if (length == 126) {
                if (incoming.size() < 4) return;
                length = (static_cast<uint64_t>(
                        static_cast<unsigned char>(incoming[2])) << 8)
                    | static_cast<unsigned char>(incoming[3]);
                headerSize = 4;
            } else if (length == 127) {
                if (incoming.size() < 10) return;
                length = 0;
                for (int i = 0; i < 8; ++i) {
                    length = (length << 8)
                        | static_cast<unsigned char>(incoming[2 + i]);
                }
                headerSize = 10;
            }
            if (length > kMaxWsPayload) {
                wsSendClose(connection, 1009);
                continue;
            }
            size_t frameSize = headerSize + (masked ? 4 : 0)
                + static_cast<size_t>(length);
            if (incoming.size() < frameSize) return;
            if (!masked) {
                incoming.erase(0, frameSize);
                wsSendClose(connection, 1002);
                continue;
            }
            std::string payload = incoming.substr(
                headerSize + 4, static_cast<size_t>(length));
            const unsigned char* mask =
                reinterpret_cast<const unsigned char*>(
                    incoming.data() + headerSize);
            for (size_t i = 0; i < payload.size(); ++i) {
                payload[i] = static_cast<char>(
                    static_cast<unsigned char>(payload[i]) ^ mask[i % 4]);
            }
            incoming.erase(0, frameSize);
            switch (opcode) {
                case 0x1:
                    if (!fin) {
                        wsSendClose(connection, 1003);
                        break;
                    }
                    {
                        std::string type;
                        if (!validEnvelopeRef(payload, type)) {
                            wsSendClose(connection, 1003);
                            break;
                        }
                        enqueueUi(payload);
                    }
                    break;
                case 0x2:
                    wsSendClose(connection, 1003);
                    break;
                case 0x8:
                    connection.outgoing += wsFrame(0x8, payload);
                    connection.wsClosing = true;
                    break;
                case 0x9:
                    connection.outgoing += wsFrame(0xA, payload);
                    break;
                case 0xA:
                    break;
                default:
                    wsSendClose(connection, 1002);
                    break;
            }
        }
    }

    // --- statyczne assety UI (--ui-dir) ---

    static std::string contentTypeFor(const std::string& name) {
        std::string ext = lower(name);
        size_t dot = ext.rfind('.');
        ext = dot == std::string::npos ? "" : ext.substr(dot);
        if (ext == ".html" || ext == ".htm") return "text/html";
        if (ext == ".js" || ext == ".mjs") return "text/javascript";
        if (ext == ".css") return "text/css";
        if (ext == ".json") return "application/json";
        if (ext == ".wasm") return "application/wasm";
        if (ext == ".png") return "image/png";
        if (ext == ".jpg" || ext == ".jpeg") return "image/jpeg";
        if (ext == ".svg") return "image/svg+xml";
        if (ext == ".ico") return "image/x-icon";
        return "application/octet-stream";
    }

    static void replaceMarker(std::string& body, const std::string& marker,
                              const std::string& value) {
        size_t at = 0;
        while ((at = body.find(marker, at)) != std::string::npos) {
            body.replace(at, marker.size(), value);
            at += value.size();
        }
    }

    static bool jsonFieldRaw(const std::string& body, const std::string& wanted,
                             std::string& rawValue, bool& found) {
        found = false;
        JsonCursor c(body);
        if (!c.expect('{')) return false;
        c.skipSpaces();
        if (c.expect('}')) return true;
        for (;;) {
            std::string key;
            if (!c.readString(key)) return false;
            if (!c.expect(':')) return false;
            c.skipSpaces();
            size_t start = c.pos();
            if (!c.skipValue()) return false;
            if (key == wanted) {
                found = true;
                rawValue = body.substr(start, c.pos() - start);
            }
            c.skipSpaces();
            if (c.expect(',')) continue;
            if (c.expect('}')) return true;
            return false;
        }
    }

    static bool validEvalId(const std::string& id) {
        if (id.empty() || id.size() > 64) return false;
        for (char c : id) {
            bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                || (c >= '0' && c <= '9') || c == '_' || c == '-';
            if (!ok) return false;
        }
        return true;
    }

    void handleWindowEval(Connection& connection, const Request& request) {
        if (!validJsonObjectBody(request.body)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string idRaw, jsRaw;
        bool idFound = false, jsFound = false;
        if (!jsonFieldRaw(request.body, "id", idRaw, idFound)
                || !jsonFieldRaw(request.body, "js", jsRaw, jsFound)
                || !idFound) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string id;
        JsonCursor ic(idRaw);
        if (!ic.readString(id)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        ic.skipSpaces();
        if (!ic.atEnd() || !validEvalId(id)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        if (jsFound) {
            std::string js;
            JsonCursor jc(jsRaw);
            if (!jc.readString(js)) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
            jc.skipSpaces();
            if (!jc.atEnd()) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
            if (!windows.evalJs(id, js)) {
                respond(connection, 409, "{\"error\":\"window-not-ready\"}");
                return;
            }
            respond(connection, 200, "{\"ok\":true,\"status\":\"submitted\"}");
            return;
        }
        if (windows.evalResultDone(id)) {
            std::string result = windows.takeEvalResult(id);
            if (result.empty()) result = "null";
            respond(connection, 200,
                    std::string("{\"ok\":true,\"status\":\"done\",\"result\":")
                    + result + "}");
            return;
        }
        respond(connection, 200, "{\"ok\":true,\"status\":\"pending\"}");
    }

    static bool validJsonObjectBody(const std::string& body) {
        JsonCursor shape(body);
        shape.skipSpaces();
        if (shape.atEnd() || body[shape.pos()] != '{') return false;
        JsonCursor check(body);
        if (!check.skipValue()) return false;
        check.skipSpaces();
        return check.atEnd();
    }

    static bool parseJsonBool(const std::string& raw, bool& value) {
        if (raw == "true") { value = true; return true; }
        if (raw == "false") { value = false; return true; }
        return false;
    }

    void handlePtt(Connection& connection, const Request& request) {
        if (!validJsonObjectBody(request.body)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        bool enabled = false, found = false, b = false;
        std::string raw;
        if (!jsonFieldRaw(request.body, "enabled", raw, found)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        bool enabledExplicit = found;
        if (found && !parseJsonBool(raw, enabled)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string codeRaw;
        bool codeFound = false;
        if (!jsonFieldRaw(request.body, "code", codeRaw, codeFound)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string code;
        if (codeFound) {
            JsonCursor vc(codeRaw);
            if (!vc.readString(code)) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
            vc.skipSpaces();
            if (!vc.atEnd()) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
        }
        if (!enabledExplicit) enabled = codeFound;
        GuiPttBinding bind;
        bind.code = code;
        struct Mod { const char* name; bool GuiPttBinding::* field; } mods[] = {
            {"ctrl", &GuiPttBinding::ctrl}, {"alt", &GuiPttBinding::alt},
            {"shift", &GuiPttBinding::shift}, {"meta", &GuiPttBinding::meta}};
        for (const auto& m : mods) {
            std::string mraw;
            bool mfound = false;
            if (!jsonFieldRaw(request.body, m.name, mraw, mfound)
                    || (mfound && !parseJsonBool(mraw, b))) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
            bind.*(m.field) = mfound ? b : false;
        }
        if (enabled && bind.code.empty()) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        ptt.configure(enabled, bind);
        respond(connection, 200, std::string("{\"ok\":true,\"enabled\":")
            + (enabled ? "true" : "false") + ",\"code\":\""
            + pttEscapeJson(bind.code) + "\"}");
    }

#ifdef ARKSZEPT_TEST_HOOKS
    void handlePttTestKeys(Connection& connection, const Request& request) {
        if (!validJsonObjectBody(request.body)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::string raw;
        bool found = false;
        if (!jsonFieldRaw(request.body, "keys", raw, found) || !found) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::vector<std::string> keys;
        JsonCursor ac(raw);
        if (!ac.expect('[')) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        ac.skipSpaces();
        if (!ac.expect(']')) {
            for (;;) {
                std::string item;
                if (!ac.readString(item)) {
                    respond(connection, 400, "{\"error\":\"bad-request\"}");
                    return;
                }
                keys.push_back(item);
                ac.skipSpaces();
                if (ac.expect(',')) continue;
                if (ac.expect(']')) break;
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
        }
        ac.skipSpaces();
        if (!ac.atEnd()) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        ptt.setTestKeys(keys);
        respond(connection, 200, "{\"ok\":true}");
    }
#endif

    void handleStatic(Connection& connection, const std::string& relative,
                      bool substituteToken) {
        if (uiDir.empty()) {
            respond(connection, 404, "{\"error\":\"not-found\"}");
            return;
        }
        if (relative.empty() || relative[0] == '/'
            || relative[0] == '\\'
            || relative.find("..") != std::string::npos) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        std::ifstream in(uiDir + "/" + relative,
                         std::ios::binary | std::ios::ate);
        if (!in.good()) {
            respond(connection, 404, "{\"error\":\"not-found\"}");
            return;
        }
        std::streamsize size = in.tellg();
        in.seekg(0);
        std::string body(static_cast<size_t>(size), '\0');
        if (size > 0) {
            in.read(&body[0], size);
        }
        if (!in.good() && !in.eof()) {
            respond(connection, 404, "{\"error\":\"not-found\"}");
            return;
        }
        if (substituteToken) {
            replaceMarker(body, "<!--TOKEN-->", token);
            replaceMarker(body, "<!--VERSION-->", appVersion);
            replaceMarker(body, "<!--BUILD_DATE-->", appBuildDate);
        }
        respondRaw(connection, 200, contentTypeFor(relative), body);
    }

    void handleEvent(Connection& connection, const Request& request) {
        std::vector<std::string> envelopes;
        if (!collectEnvelopes(request.body, envelopes)) {
            respond(connection, 400, "{\"error\":\"bad-request\"}");
            return;
        }
        // Shim wysyla przez /event; odbiera strona UI przez /poll — jedna
        // kolejka, sekwencja wlasna (docs/GUI-MOSTEK.md). Kierunek
        // UI -> shim dochodzi dopiero w Fali B (WebSocket).
        for (const std::string& envelope : envelopes) {
            enqueueShim(envelope);
        }
        respond(connection, 200, std::string("{\"ok\":true,\"queued\":")
            + std::to_string(envelopes.size()) + "}");
    }

    void pollOnce() {
        std::vector<pollfd> fds;
        fds.push_back({listenSocket.fd, POLLIN, 0});
        for (auto& connection : connections) {
            short events = POLLIN;
            if (!connection.outgoing.empty()) events |= POLLOUT;
            fds.push_back({connection.socket.fd, events, 0});
        }
        int tickMs = ptt.active() ? 25 : static_cast<int>(kPollTickMs);
        int ready = pollSockets(fds.data(), static_cast<nfds_t>(fds.size()),
                                tickMs);
        require(ready >= 0 || wouldBlock(lastSocketError()),
                "poll nie powiodl sie", "INTERNAL", 8);
        if (ready > 0 && (fds[0].revents & POLLIN)) acceptPending();
        for (size_t f = 1; f < fds.size(); ++f) {
            Connection& connection = connections[f - 1];
            short revents = fds[f].revents;
            if (revents & (POLLERR | POLLHUP | POLLNVAL)) {
                if (!connection.outgoing.empty() && (revents & POLLERR)) {
                    sendPending(connection);
                }
                if (!(revents & POLLOUT) || !connection.socket
                    || (connection.respondAndClose
                        && connection.outgoing.empty())) {
                    connection.socket.close();
                    connection.parked = false;
                }
            }
            if (connection.socket && (revents & POLLIN)) {
                if (!receive(connection)) {
                    // FIN od klienta: ostatnie ramki z bufora sa wazniejsze
                    // niz zamkniecie — najpierw je wykorzystaj (echo close).
                    if (connection.isWebsocket
                        && !connection.incoming.empty()) {
                        processWs(connection);
                    }
                    if (!(connection.isWebsocket && connection.wsClosing)) {
                        connection.socket.close();
                        connection.parked = false;
                    }
                } else if (connection.isWebsocket) {
                    processWs(connection);
                } else if (!connection.parked) {
                    process(connection);
                }
            }
            if (connection.socket && (revents & POLLOUT)
                && !connection.outgoing.empty()) {
                sendPending(connection);
            }
        }
        for (auto it = connections.begin(); it != connections.end();) {
            bool done = !it->socket
                || (it->respondAndClose && it->outgoing.empty())
                || (it->isWebsocket && it->wsClosing
                    && it->outgoing.empty());
            it = done ? connections.erase(it) : std::next(it);
        }
    }

    void acceptPending() {
        for (;;) {
            SocketFd fd = accept(listenSocket.fd, nullptr, nullptr);
            if (fd == kInvalidSocket) {
                require(wouldBlock(lastSocketError()),
                        "accept nie powiodl sie", "INTERNAL", 8);
                return;
            }
            setNonBlocking(fd);
            Connection connection;
            connection.socket.fd = fd;
            connections.push_back(std::move(connection));
        }
    }

    bool receive(Connection& connection) {
        char buffer[4096];
        for (;;) {
#ifdef _WIN32
            int count = recv(connection.socket.fd, buffer, sizeof(buffer), 0);
#else
            ssize_t count = recv(connection.socket.fd, buffer,
                                 sizeof(buffer), 0);
#endif
            if (count > 0) {
                connection.incoming.append(buffer, static_cast<size_t>(count));
                continue;
            }
            if (count == 0) return false;
            if (wouldBlock(lastSocketError())) return true;
            return false;
        }
    }

    void sendPending(Connection& connection) {
        for (;;) {
#ifdef _WIN32
            int count = send(connection.socket.fd,
                             connection.outgoing.data(),
                             static_cast<int>(connection.outgoing.size()), 0);
#else
            ssize_t count = send(connection.socket.fd,
                                 connection.outgoing.data(),
                                 connection.outgoing.size(), 0);
#endif
            if (count > 0) {
                connection.outgoing.erase(0, static_cast<size_t>(count));
                if (connection.outgoing.empty()) return;
                continue;
            }
            if (count < 0 && wouldBlock(lastSocketError())) return;
            connection.socket.close();
            connection.outgoing.clear();
            return;
        }
    }

    void process(Connection& connection) {
        size_t headerEnd = connection.incoming.find("\r\n\r\n");
        if (headerEnd == std::string::npos) {
            if (connection.incoming.size() > 16384) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
            }
            return;
        }
        size_t contentLength = 0;
        std::string headers = connection.incoming.substr(0, headerEnd);
        std::istringstream stream(headers);
        std::string line;
        std::getline(stream, line);
        while (std::getline(stream, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            std::string lowered = lower(line);
            if (lowered.rfind("content-length:", 0) == 0) {
                try {
                    contentLength = std::stoull(
                        lower(line).substr(std::string("content-length:").size()));
                } catch (...) {
                    respond(connection, 400, "{\"error\":\"bad-request\"}");
                    return;
                }
            }
        }
        Request request;
        if (!parseRequest(connection, request, headerEnd, contentLength)) {
            if (connection.incoming.size()
                > headerEnd + 4 + contentLength + 4096) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
            }
            return;
        }
        handle(connection, request, headerEnd);
    }

    static bool parseRequest(Connection& connection, Request& request,
                             size_t headerEnd, size_t contentLength) {
        const std::string& text = connection.incoming;
        size_t lineEnd = text.find("\r\n");
        if (lineEnd == std::string::npos || lineEnd > headerEnd) return false;
        std::istringstream line(text.substr(0, lineEnd));
        std::string version;
        line >> request.method >> request.path >> version;
        if (request.method.empty() || request.path.empty()) return false;
        size_t queryAt = request.path.find('?');
        if (queryAt != std::string::npos) {
            std::string pairs = request.path.substr(queryAt + 1);
            request.path = request.path.substr(0, queryAt);
            size_t cursor = 0;
            while (cursor <= pairs.size()) {
                size_t amp = pairs.find('&', cursor);
                std::string pair = pairs.substr(
                    cursor, amp == std::string::npos ? std::string::npos
                                                     : amp - cursor);
                size_t eq = pair.find('=');
                if (eq != std::string::npos) {
                    request.query[pair.substr(0, eq)] = pair.substr(eq + 1);
                }
                if (amp == std::string::npos) break;
                cursor = amp + 1;
            }
        }
        size_t cursor = lineEnd + 2;
        while (cursor < headerEnd) {
            size_t end = text.find("\r\n", cursor);
            if (end == std::string::npos || end > headerEnd) return false;
            std::string headerLine = text.substr(cursor, end - cursor);
            size_t colon = headerLine.find(':');
            if (colon != std::string::npos) {
                std::string value = headerLine.substr(colon + 1);
                while (!value.empty()
                    && (value[0] == ' ' || value[0] == '\t')) {
                    value.erase(value.begin());
                }
                request.headers[lower(headerLine.substr(0, colon))] = value;
            }
            cursor = end + 2;
        }
        size_t bodyOffset = headerEnd + 4;
        if (text.size() < bodyOffset + contentLength) return false;
        request.body = text.substr(bodyOffset, contentLength);
        return true;
    }
};

} // namespace gui

// Dispatch trybu: arkszept-audio gui serve ...
#if defined(__APPLE__) || defined(_WIN32)
extern "C" int arkszept_webview_main(int argc, char** argv);
#endif
static void guiCommand(const Arguments& args, int argc, char** argv) {
#ifdef ARKSZEPT_TEST_HOOKS
    if (args.positional.size() >= 2
            && args.positional[1] == "window-stub") {
        std::string logDir = args.options.count("--log-dir")
            ? required(args, "--log-dir") : std::string(".");
        int code = gui::guiWindowStub(logDir);
        std::exit(code);
    }
#endif
#ifdef __linux__
    if (args.positional.size() >= 2 && args.positional[1] == "window") {
        std::string url = required(args, "--url");
        require(url.rfind("http://127.0.0.1:", 0) == 0,
                "url okna musi wskazywac http://127.0.0.1 (loopback)",
                "ARGUMENT", 2);
        std::string launcher = (std::filesystem::path(gui::selfExecutablePath())
            .parent_path() / "arkszept-webview-window").string();
        require(std::filesystem::is_regular_file(launcher),
                "brak pliku wykonywalnego okna arkszept-webview-window obok helpera",
                "UNSUPPORTED", 3);
        if (::access(launcher.c_str(), X_OK) != 0) {
            ::chmod(launcher.c_str(), 0755);
        }
        std::vector<char*> execArgv;
        for (int i = 0; i < argc; ++i) execArgv.push_back(argv[i]);
        execArgv.push_back(nullptr);
        ::execv(launcher.c_str(), execArgv.data());
        require(false, std::string("nie mozna uruchomic procesu okna: ")
                + std::strerror(errno), "UNSUPPORTED", 3);
    }
#endif
#if defined(__APPLE__) || defined(_WIN32)
    if (args.positional.size() >= 2 && args.positional[1] == "window") {
        std::string url = required(args, "--url");
        require(url.rfind("http://127.0.0.1:", 0) == 0,
                "url okna musi wskazywac http://127.0.0.1 (loopback)",
                "ARGUMENT", 2);
        int rc = arkszept_webview_main(argc, argv);
        std::fflush(nullptr);
        std::_Exit(rc);
    }
#endif
    require(args.positional.size() >= 2 && args.positional[1] == "serve",
            "nieznana operacja gui", "UNSUPPORTED", 3);
    std::string token = required(args, "--token");
    require(token.size() >= 16, "token musi miec co najmniej 16 znakow",
            "ARGUMENT", 2);
    std::string readyPath = required(args, "--ready");
    double portValue = number(args, "--port");
    require(portValue >= 0 && portValue <= 65535
            && portValue == std::floor(portValue),
            "nieprawidlowy port", "ARGUMENT", 2);
    double leaseValue = 60;
    if (args.options.count("--lease-seconds")) {
        leaseValue = number(args, "--lease-seconds");
    }
    require(leaseValue >= 1 && leaseValue <= 3600,
            "nieprawidlowa leasa", "ARGUMENT", 2);
    std::string uiDir;
    if (args.options.count("--ui")) {
        uiDir = required(args, "--ui");
        require(!uiDir.empty(), "pusty katalog ui", "ARGUMENT", 2);
    }
    gui::GuiServer server(static_cast<uint32_t>(portValue), token,
                          static_cast<int64_t>(leaseValue * 1000), uiDir);
    gui::WindowManagerConfig wcfg;
    wcfg.exePath = gui::selfExecutablePath();
    wcfg.subcommand = "window";
#ifdef ARKSZEPT_TEST_HOOKS
    if (args.options.count("--window-subcommand")) {
        wcfg.subcommand = required(args, "--window-subcommand");
    }
#endif
    wcfg.url = "http://127.0.0.1:" + std::to_string(server.port) + "/";
    std::string logDir = std::filesystem::path(readyPath).parent_path().string();
    wcfg.logDir = logDir.empty() ? std::string(".") : logDir;
    if (args.options.count("--window-eval")) {
        std::string ev = args.options.at("--window-eval");
        wcfg.evalEnabled = (ev == "1" || ev == "yes" || ev == "true");
    }
    if (args.options.count("--window-autostart")) {
        std::string av = args.options.at("--window-autostart");
        wcfg.autostartHidden = (av == "1" || av == "yes" || av == "true");
    }
    server.setWindowConfig(wcfg);
    std::string appVersion = args.options.count("--version")
        ? args.options.at("--version") : std::string("");
    std::string appBuildDate = args.options.count("--build-date")
        ? args.options.at("--build-date") : std::string("");
    server.setAppMeta(appVersion, appBuildDate);
    std::string ready = std::string("{\"port\":")
        + std::to_string(server.port) + ",\"token\":\""
        + jsonEscape(token) + "\",\"protocol\":1}";
    writeTextFile(readyPath, ready);
    std::string status = server.run();
    success("gui serve", std::string("{\"status\":\"") + status + "\"}");
}
