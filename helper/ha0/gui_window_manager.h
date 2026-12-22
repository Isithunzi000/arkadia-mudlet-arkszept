// gui_window_manager.h — menedzer pojedynczego procesu okna GUI w `gui serve`.
// Okno jest procesem potomnym tego samego pliku wykonywalnego w trybie
// `gui window` (Linux: biblioteka dlopen, macOS/Windows: wprost). Rodzic
// komunikuje sie z dzieckiem przez potoki stdin/stdout (bez dodatkowych
// portow TCP): komendy `show`, `focus`, `quit` w dol, raporty `loaded`,
// `visible`, `hidden`, `focused`, `blurred` w gore. EOF na stdin okna
// zamyka okno takze przy twardym zabiciu rodzica (SIGKILL).
// Jednowatkowy i nieblokujacy — wolany z petli GuiServer (tick / run exit).

#ifndef ARKSZEPT_GUI_WINDOW_MANAGER_H
#define ARKSZEPT_GUI_WINDOW_MANAGER_H

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <string>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#else
#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <poll.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#endif

namespace gui {

inline int64_t wmMonotonicMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

inline std::string selfExecutablePath() {
#ifdef _WIN32
    std::vector<char> buf(MAX_PATH);
    for (;;) {
        DWORD n = GetModuleFileNameA(nullptr, buf.data(),
                                     static_cast<DWORD>(buf.size()));
        if (n == 0) return "";
        if (n < buf.size() - 1 || (n < buf.size()
                                  && GetLastError() != ERROR_INSUFFICIENT_BUFFER)) {
            return std::string(buf.data(), n);
        }
        if (buf.size() >= 32768) return std::string(buf.data(), n);
        buf.resize(buf.size() * 2);
    }
#elif defined(__APPLE__)
    uint32_t size = 0;
    _NSGetExecutablePath(nullptr, &size);
    if (size == 0) return "";
    std::vector<char> buf(size + 1, 0);
    if (_NSGetExecutablePath(buf.data(), &size) != 0) return "";
    std::string raw(buf.data());
    std::error_code ec;
    auto canon = std::filesystem::canonical(raw, ec);
    return ec ? raw : canon.string();
#else
    char buf[4096];
    ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    if (n <= 0) return "";
    return std::string(buf, static_cast<size_t>(n));
#endif
}

inline std::string wmHexEncode(const std::string& raw) {
    static const char* digits = "0123456789abcdef";
    std::string out;
    out.reserve(raw.size() * 2);
    for (unsigned char c : raw) {
        out.push_back(digits[c >> 4]);
        out.push_back(digits[c & 15]);
    }
    return out;
}

inline bool wmHexDecode(const std::string& hex, std::string& out) {
    if ((hex.size() % 2) != 0) return false;
    auto val = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    out.clear();
    out.reserve(hex.size() / 2);
    for (size_t i = 0; i < hex.size(); i += 2) {
        int hi = val(hex[i]);
        int lo = val(hex[i + 1]);
        if (hi < 0 || lo < 0) return false;
        out.push_back(static_cast<char>((hi << 4) | lo));
    }
    return true;
}

struct WindowManagerConfig {
    std::string exePath;
    std::string subcommand = "window";
    std::string url;
    std::string logDir;
    int64_t closeGraceMs = 1000;
    bool evalEnabled = false;
    bool autostartHidden = false;
};

inline std::string wmJsonEscape(const std::string& value) {
    std::string out;
    for (char c : value) {
        unsigned char uc = static_cast<unsigned char>(c);
        if (c == '"' || c == '\\') { out += '\\'; out += c; }
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (uc < 0x20) {
            char buf[7];
            std::snprintf(buf, sizeof(buf), "\\u%04x", uc);
            out += buf;
        } else out += c;
    }
    return out;
}

inline std::string wmExtractJsonMessage(const std::string& line) {
    const std::string key = "\"message\":\"";
    size_t p = line.find(key);
    if (p == std::string::npos) return "";
    p += key.size();
    std::string out;
    while (p < line.size()) {
        char c = line[p++];
        if (c == '"') return out;
        if (c == '\\' && p < line.size()) {
            char e = line[p++];
            if (e == 'n') out += '\n';
            else if (e == 'r') out += '\r';
            else if (e == 't') out += '\t';
            else out += e;
        } else out += c;
    }
    return out;
}

class WindowManager {
public:
    WindowManager() {
#ifndef _WIN32
        signal(SIGPIPE, SIG_IGN);
#endif
    }
    ~WindowManager() { closeNow(); }
    WindowManager(const WindowManager&) = delete;
    WindowManager& operator=(const WindowManager&) = delete;

    std::function<void(const std::string&)> onError;

    void configure(const WindowManagerConfig& cfg) {
        closeNow();
        cfg_ = cfg;
    }

    uint64_t childPid() const {
#ifdef _WIN32
        return running() ? static_cast<uint64_t>(childPid_) : 0;
#else
        return childPid_ > 0 ? static_cast<uint64_t>(childPid_) : 0;
#endif
    }

    bool running() const {
#ifdef _WIN32
        return process_ != nullptr;
#else
        return childPid_ > 0;
#endif
    }

    bool isWindowFocused() const { return running() && focused_; }

    bool evalJs(const std::string& id, const std::string& js) {
        if (!cfg_.evalEnabled || !running() || closingSinceMs_ != 0) return false;
        evalResults_.erase(id);
        return sendLine("eval " + id + " " + wmHexEncode(js) + "\n");
    }

    bool evalResultDone(const std::string& id) const {
        return evalResults_.find(id) != evalResults_.end();
    }

    std::string takeEvalResult(const std::string& id) {
        auto it = evalResults_.find(id);
        if (it == evalResults_.end()) return "";
        std::string out = it->second;
        evalResults_.erase(it);
        return out;
    }

    bool autostartHidden() const { return cfg_.autostartHidden; }

    // Start procesu okna w ukryciu (bez komendy show po loaded).
    bool startHidden() {
        reapIfExited();
        if (running() || closingSinceMs_ != 0) return false;
        spawnChild();
        showAfterLoad_ = false;
        return true;
    }

    // Jedno okno na serwer. Widoczne z fokusem = noop; widoczne bez fokusu
    // = focus; ukryte = show (po zaladowaniu strony); brak procesu = spawn.
    std::string showOrFocus() {
        reapIfExited();
        if (closingSinceMs_ != 0) return "closing";
        if (!running()) {
            spawnChild();
            showAfterLoad_ = true;
            return "spawning";
        }
        if (!visible_) {
            showAfterLoad_ = true;
            if (loaded_) {
                sendLine("show\n");
                showAfterLoad_ = false;
            }
            return "show";
        }
        if (!focused_) {
            sendLine("focus\n");
            return "focus";
        }
        return "noop";
    }

    std::string closeGraceful() {
        reapIfExited();
        if (!running()) {
            closingSinceMs_ = 0;
            return "closed";
        }
        closeWritePipe();
        if (closingSinceMs_ == 0) closingSinceMs_ = wmMonotonicMs();
        return "closing";
    }

    void tick() {
        reapIfExited();
        if (running()) drainStdout();
        reapIfExited();
        if (closingSinceMs_ != 0) {
            if (!running()) {
                closingSinceMs_ = 0;
            } else if (wmMonotonicMs() - closingSinceMs_ >= cfg_.closeGraceMs) {
                terminateAndReap();
                closingSinceMs_ = 0;
            }
        }
    }

    void closeNow() noexcept {
        try {
            if (running()) {
                closeWritePipe();
                terminateAndReap();
            } else {
                resetPipes();
            }
        } catch (...) {
            resetPipes();
        }
    }

private:
    WindowManagerConfig cfg_;
    bool loaded_ = false;
    bool visible_ = false;
    bool focused_ = false;
    bool showAfterLoad_ = false;
    int64_t closingSinceMs_ = 0;
    std::string stdoutBuf_;
    std::string pendingError_;
    bool errorReported_ = false;
    std::map<std::string, std::string> evalResults_;

#ifdef _WIN32
    HANDLE process_ = nullptr;
    DWORD childPid_ = 0;
    HANDLE stdinWrite_ = nullptr;
    HANDLE stdoutRead_ = nullptr;
#else
    pid_t childPid_ = -1;
    int stdinWriteFd_ = -1;
    int stdoutReadFd_ = -1;
#endif

    void resetFlags() {
        loaded_ = false;
        visible_ = false;
        focused_ = false;
        showAfterLoad_ = false;
        closingSinceMs_ = 0;
        stdoutBuf_.clear();
        evalResults_.clear();
    }

    void closeWritePipe() noexcept {
#ifdef _WIN32
        if (stdinWrite_) { CloseHandle(stdinWrite_); stdinWrite_ = nullptr; }
#else
        if (stdinWriteFd_ >= 0) { ::close(stdinWriteFd_); stdinWriteFd_ = -1; }
#endif
    }

    void closeReadPipe() noexcept {
#ifdef _WIN32
        if (stdoutRead_) { CloseHandle(stdoutRead_); stdoutRead_ = nullptr; }
#else
        if (stdoutReadFd_ >= 0) { ::close(stdoutReadFd_); stdoutReadFd_ = -1; }
#endif
    }

    void resetPipes() noexcept {
        closeWritePipe();
        closeReadPipe();
#ifdef _WIN32
        if (process_) { CloseHandle(process_); process_ = nullptr; }
        childPid_ = 0;
#else
        childPid_ = -1;
#endif
        resetFlags();
    }

    void reapIfExited() {
        if (!running()) return;
#ifdef _WIN32
        DWORD code = 0;
        if (GetExitCodeProcess(process_, &code) && code != STILL_ACTIVE) {
            drainStdout();
            bool beforeLoad = !loaded_;
            bool intentional = closingSinceMs_ != 0;
            resetPipes();
            reportStartupFailure(static_cast<long>(code), beforeLoad, intentional);
        }
#else
        int status = 0;
        pid_t r = waitpid(childPid_, &status, WNOHANG);
        if (r == childPid_ || (r < 0 && errno == ECHILD)) {
            drainStdout();
            long code = (WIFEXITED(status)) ? static_cast<long>(WEXITSTATUS(status)) : -1L;
            bool beforeLoad = !loaded_;
            bool intentional = closingSinceMs_ != 0;
            resetPipes();
            reportStartupFailure(code, beforeLoad, intentional);
        }
#endif
    }

    void terminateAndReap() noexcept {
        if (!running()) { resetPipes(); return; }
#ifdef _WIN32
        TerminateProcess(process_, 0);
        WaitForSingleObject(process_, 2000);
#else
        kill(-childPid_, SIGKILL);
        kill(childPid_, SIGKILL);
        int status = 0;
        waitpid(childPid_, &status, 0);
#endif
        resetPipes();
    }

    bool sendLine(const std::string& line) {
        if (!running() || closingSinceMs_ != 0) return false;
#ifdef _WIN32
        if (!stdinWrite_) return false;
        size_t offset = 0;
        while (offset < line.size()) {
            DWORD chunk = static_cast<DWORD>(
                (line.size() - offset) > 65536 ? 65536 : (line.size() - offset));
            DWORD written = 0;
            if (!WriteFile(stdinWrite_, line.data() + offset, chunk,
                           &written, nullptr) || written == 0) {
                closeWritePipe();
                return false;
            }
            offset += written;
        }
        return true;
#else
        if (stdinWriteFd_ < 0) return false;
        size_t offset = 0;
        const int64_t deadlineMs = wmMonotonicMs() + 10000;
        while (offset < line.size()) {
            ssize_t n = ::write(stdinWriteFd_, line.data() + offset,
                                line.size() - offset);
            if (n > 0) {
                offset += static_cast<size_t>(n);
                continue;
            }
            if (n < 0 && errno == EINTR) continue;
            if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
                if (wmMonotonicMs() >= deadlineMs || !running()) {
                    closeWritePipe();
                    return false;
                }
                struct pollfd pfd;
                pfd.fd = stdinWriteFd_;
                pfd.events = POLLOUT;
                pfd.revents = 0;
                ::poll(&pfd, 1, 25);
                continue;
            }
            closeWritePipe();
            return false;
        }
        return true;
#endif
    }

    void reportStartupFailure(long exitCode, bool beforeLoad, bool intentional) {
        if (!beforeLoad || intentional || errorReported_) return;
        errorReported_ = true;
        if (!onError) return;
        std::string msg = pendingError_;
        std::string errPath = cfg_.logDir.empty()
            ? std::string("gui-window-stderr.log")
            : cfg_.logDir + "/gui-window-stderr.log";
        std::ifstream in(errPath.c_str(), std::ios::binary);
        if (in) {
            in.seekg(0, std::ios::end);
            std::streamoff size = in.tellg();
            std::streamoff start = size > 8192 ? size - 8192 : 0;
            in.seekg(start);
            std::string tail(static_cast<size_t>(size - start), '\0');
            if (!tail.empty()) in.read(&tail[0], static_cast<std::streamsize>(tail.size()));
            size_t endPos = tail.find_last_not_of(" \t\r\n");
            if (endPos != std::string::npos) {
                size_t lineStart = tail.find_last_of('\n', endPos);
                lineStart = (lineStart == std::string::npos) ? 0 : lineStart + 1;
                std::string lastLine = tail.substr(lineStart, endPos - lineStart + 1);
                if (lastLine.size() > 240) lastLine.resize(240);
                if (!lastLine.empty() && msg.find(lastLine) == std::string::npos) {
                    if (!msg.empty()) msg += " | ";
                    msg += lastLine;
                }
            }
        }
        if (msg.empty()) {
            msg = "proces okna zakonczyl sie przed zaladowaniem (kod "
                + std::to_string(exitCode) + ")";
        }
        onError(msg);
    }

    void handleLine(const std::string& line) {
        if (line.rfind("{\"ok\":false", 0) == 0) {
            pendingError_ = wmExtractJsonMessage(line);
            return;
        }
        if (line.rfind("eval-result ", 0) == 0) {
            size_t sep = line.find(' ', 12);
            if (sep != std::string::npos && sep > 12) {
                std::string id = line.substr(12, sep - 12);
                std::string decoded;
                if (wmHexDecode(line.substr(sep + 1), decoded)) {
                    if (evalResults_.size() >= 256) evalResults_.erase(evalResults_.begin());
                    evalResults_[id] = decoded;
                }
            }
            return;
        }
        if (line == "loaded") {
            loaded_ = true;
            if (showAfterLoad_ && !visible_ && running()
                    && closingSinceMs_ == 0) {
                sendLine("show\n");
                showAfterLoad_ = false;
            }
        } else if (line == "visible") {
            visible_ = true;
            showAfterLoad_ = false;
        } else if (line == "hidden") {
            visible_ = false;
            focused_ = false;
            showAfterLoad_ = false;
        } else if (line == "focused") {
            focused_ = true;
        } else if (line == "blurred") {
            focused_ = false;
        }
    }

    void drainStdout() {
#ifdef _WIN32
        if (!stdoutRead_) return;
        for (;;) {
            DWORD avail = 0;
            if (!PeekNamedPipe(stdoutRead_, nullptr, 0, nullptr,
                               &avail, nullptr)) {
                closeReadPipe();
                break;
            }
            if (avail == 0) break;
            char buf[4096];
            DWORD toRead = avail < sizeof(buf) ? avail : static_cast<DWORD>(sizeof(buf));
            DWORD got = 0;
            if (!ReadFile(stdoutRead_, buf, toRead, &got, nullptr) || got == 0) {
                closeReadPipe();
                break;
            }
            stdoutBuf_.append(buf, got);
        }
#else
        if (stdoutReadFd_ < 0) return;
        char buf[4096];
        for (;;) {
            ssize_t n = ::read(stdoutReadFd_, buf, sizeof(buf));
            if (n > 0) {
                stdoutBuf_.append(buf, static_cast<size_t>(n));
                continue;
            }
            if (n == 0) { closeReadPipe(); break; }
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            closeReadPipe();
            break;
        }
#endif
        size_t pos = 0;
        while ((pos = stdoutBuf_.find('\n')) != std::string::npos) {
            std::string line = stdoutBuf_.substr(0, pos);
            stdoutBuf_.erase(0, pos + 1);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            handleLine(line);
        }
        if (stdoutBuf_.size() > 65536) stdoutBuf_.clear();
    }

    void spawnChild() {
        require(!cfg_.exePath.empty() && !cfg_.url.empty(),
                "brak konfiguracji procesu okna", "INTERNAL", 8);
#ifdef _WIN32
        SECURITY_ATTRIBUTES sa{sizeof(sa), nullptr, TRUE};
        HANDLE inRead = nullptr, inWrite = nullptr;
        HANDLE outRead = nullptr, outWrite = nullptr;
        bool okPipes = CreatePipe(&inRead, &inWrite, &sa, 65536)
            && CreatePipe(&outRead, &outWrite, &sa, 65536);
        if (!okPipes) {
            if (inRead) CloseHandle(inRead);
            if (inWrite) CloseHandle(inWrite);
            if (outRead) CloseHandle(outRead);
            if (outWrite) CloseHandle(outWrite);
            require(false, "nie mozna utworzyc potokow okna", "INTERNAL", 8);
        }
        SetHandleInformation(inWrite, HANDLE_FLAG_INHERIT, 0);
        SetHandleInformation(outRead, HANDLE_FLAG_INHERIT, 0);

        std::string errPath = cfg_.logDir.empty()
            ? std::string("gui-window-stderr.log")
            : cfg_.logDir + "/gui-window-stderr.log";
        HANDLE errFile = CreateFileA(errPath.c_str(), GENERIC_WRITE,
                                     FILE_SHARE_READ | FILE_SHARE_WRITE,
                                     &sa, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL,
                                     nullptr);
        if (errFile == INVALID_HANDLE_VALUE) errFile = nullptr;

        auto quote = [](const std::string& value) {
            std::string out = "\"";
            for (char c : value) {
                if (c == '"') out += '\\';
                out += c;
            }
            return out + "\"";
        };
        std::string cmd = quote(cfg_.exePath) + " gui " + cfg_.subcommand
            + " --url " + quote(cfg_.url) + " --log-dir " + quote(cfg_.logDir);
        if (cfg_.evalEnabled) cmd += " --eval-stdin yes";
        std::vector<char> mutableCmd(cmd.begin(), cmd.end());
        mutableCmd.push_back('\0');
        STARTUPINFOA si{};
        si.cb = sizeof(si);
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = inRead;
        si.hStdOutput = outWrite;
        si.hStdError = errFile ? errFile : GetStdHandle(STD_ERROR_HANDLE);
        PROCESS_INFORMATION pi{};
        BOOL created = CreateProcessA(cfg_.exePath.c_str(), mutableCmd.data(),
            nullptr, nullptr, TRUE, CREATE_NO_WINDOW, nullptr, nullptr,
            &si, &pi);
        CloseHandle(inRead);
        CloseHandle(outWrite);
        if (errFile) CloseHandle(errFile);
        if (!created) {
            CloseHandle(inWrite);
            CloseHandle(outRead);
            require(false, "nie mozna uruchomic procesu okna", "DEVICE", 4);
        }
        CloseHandle(pi.hThread);
        process_ = pi.hProcess;
        childPid_ = pi.dwProcessId;
        stdinWrite_ = inWrite;
        stdoutRead_ = outRead;
#else
        std::string exe = cfg_.exePath;
        std::string sub = cfg_.subcommand;
        std::string url = cfg_.url;
        std::string logDir = cfg_.logDir;
        std::string errPath = logDir.empty()
            ? std::string("gui-window-stderr.log")
            : logDir + "/gui-window-stderr.log";
        int inPipe[2] = {-1, -1};
        int outPipe[2] = {-1, -1};
        require(pipe(inPipe) == 0, "potok stdin okna nie powstal", "INTERNAL", 8);
        if (pipe(outPipe) != 0) {
            ::close(inPipe[0]);
            ::close(inPipe[1]);
            require(false, "potok stdout okna nie powstal", "INTERNAL", 8);
        }
        pid_t pid = fork();
        if (pid < 0) {
            ::close(inPipe[0]); ::close(inPipe[1]);
            ::close(outPipe[0]); ::close(outPipe[1]);
            require(false, "fork procesu okna nie powiodl sie", "INTERNAL", 8);
        }
        if (pid == 0) {
            setsid();
            dup2(inPipe[0], STDIN_FILENO);
            dup2(outPipe[1], STDOUT_FILENO);
            int efd = ::open(errPath.c_str(), O_WRONLY | O_CREAT | O_APPEND,
                             0600);
            if (efd >= 0) dup2(efd, STDERR_FILENO);
            if (inPipe[0] > 2) ::close(inPipe[0]);
            if (inPipe[1] > 2) ::close(inPipe[1]);
            if (outPipe[0] > 2) ::close(outPipe[0]);
            if (outPipe[1] > 2) ::close(outPipe[1]);
            if (efd > 2) ::close(efd);
            std::string a0 = exe;
            std::string a1 = "gui";
            std::string a2 = sub;
            std::string a3 = "--url";
            std::string a4 = url;
            std::string a5 = "--log-dir";
            std::string a6 = logDir;
            std::string a7 = "--eval-stdin";
            std::string a8 = "yes";
            std::vector<char*> argv = {a0.data(), a1.data(), a2.data(), a3.data(),
                                       a4.data(), a5.data(), a6.data(), nullptr};
            if (cfg_.evalEnabled) {
                argv[argv.size() - 1] = a7.data();
                argv.push_back(a8.data());
                argv.push_back(nullptr);
            }
            execv(exe.c_str(), argv.data());
            _exit(127);
        }
        ::close(inPipe[0]);
        ::close(outPipe[1]);
        int flags = fcntl(inPipe[1], F_GETFL, 0);
        if (flags >= 0) fcntl(inPipe[1], F_SETFL, flags | O_NONBLOCK);
        flags = fcntl(outPipe[0], F_GETFL, 0);
        if (flags >= 0) fcntl(outPipe[0], F_SETFL, flags | O_NONBLOCK);
        childPid_ = pid;
        stdinWriteFd_ = inPipe[1];
        stdoutReadFd_ = outPipe[0];
#endif
        pendingError_.clear();
        errorReported_ = false;
        resetFlags();
    }
};

#ifdef ARKSZEPT_TEST_HOOKS
// Tylko testy lokalne (nigdy w binariach produkcyjnych): udaje proces okna
// zgodny z protokolem stdin/stdout menedzera. Flagi przez zmienne srodowiska:
// ARKSZEPT_STUB_HOLD_OPEN, ARKSZEPT_STUB_NO_FOCUS, ARKSZEPT_STUB_HIDE_AFTER_MS.
inline int guiWindowStub(const std::string& logDir) {
    std::string logPath = logDir + "/window-stub.log";
    auto logLine = [&logPath](const std::string& line) {
#ifdef _WIN32
        HANDLE h = CreateFileA(logPath.c_str(), FILE_APPEND_DATA,
                               FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                               OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (h == INVALID_HANDLE_VALUE) return;
        std::string data = line + "\r\n";
        DWORD w = 0;
        WriteFile(h, data.data(), static_cast<DWORD>(data.size()), &w, nullptr);
        CloseHandle(h);
#else
        int fd = ::open(logPath.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0600);
        if (fd < 0) return;
        std::string data = line + "\n";
        ssize_t unused = ::write(fd, data.data(), data.size());
        (void)unused;
        ::close(fd);
#endif
    };
    auto outLine = [](const std::string& line) {
#ifdef _WIN32
        HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
        DWORD w = 0;
        WriteFile(h, line.data(), static_cast<DWORD>(line.size()), &w, nullptr);
#else
        size_t off = 0;
        while (off < line.size()) {
            ssize_t n = ::write(STDOUT_FILENO, line.data() + off,
                                line.size() - off);
            if (n <= 0) break;
            off += static_cast<size_t>(n);
        }
#endif
    };
    auto envFlag = [](const char* name) {
        const char* v = std::getenv(name);
        return v && std::string(v) == "1";
    };
    bool holdOpen = envFlag("ARKSZEPT_STUB_HOLD_OPEN");
    bool noFocus = envFlag("ARKSZEPT_STUB_NO_FOCUS");
    long hideAfterMs = 0;
    if (const char* raw = std::getenv("ARKSZEPT_STUB_HIDE_AFTER_MS")) {
        hideAfterMs = std::atol(raw);
    }
    int64_t startedAt = wmMonotonicMs();
    bool hideFired = false;
    bool eofSeen = false;
    std::string in;
    logLine("BOOT");
    outLine("loaded\n");

#ifdef _WIN32
    HANDLE inHandle = GetStdHandle(STD_INPUT_HANDLE);
#else
    fcntl(STDIN_FILENO, F_SETFL,
          fcntl(STDIN_FILENO, F_GETFL, 0) | O_NONBLOCK);
#endif

    for (;;) {
        bool gotData = false;
        bool gotEof = false;
#ifdef _WIN32
        char buf[1024];
        DWORD avail = 0;
        if (!PeekNamedPipe(inHandle, nullptr, 0, nullptr, &avail, nullptr)) {
            gotEof = true;
        } else if (avail > 0) {
            DWORD toRead = avail < sizeof(buf) ? avail : sizeof(buf);
            DWORD readNow = 0;
            if (ReadFile(inHandle, buf, toRead, &readNow, nullptr) && readNow) {
                in.append(buf, readNow);
                gotData = true;
            }
        } else {
            Sleep(20);
        }
#else
        struct pollfd pfd{};
        pfd.fd = STDIN_FILENO;
        pfd.events = POLLIN;
        int ready = ::poll(&pfd, 1, 20);
        if (ready > 0 && (pfd.revents & (POLLIN | POLLHUP | POLLERR))) {
            char buf[1024];
            ssize_t n = ::read(STDIN_FILENO, buf, sizeof(buf));
            if (n > 0) { in.append(buf, static_cast<size_t>(n)); gotData = true; }
            else if (n == 0) gotEof = true;
        }
#endif
        (void)gotData;
        if (gotEof && !eofSeen) {
            eofSeen = true;
            logLine("EOF");
            if (!holdOpen) return 0;
        }
        size_t pos = 0;
        while ((pos = in.find('\n')) != std::string::npos) {
            std::string line = in.substr(0, pos);
            in.erase(0, pos + 1);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line == "show") {
                logLine("CMD show");
                outLine("visible\n");
                if (!noFocus) outLine("focused\n");
            } else if (line == "focus") {
                logLine("CMD focus");
                outLine("focused\n");
            } else if (line == "quit") {
                logLine("QUIT");
                if (!holdOpen) return 0;
            }
        }
        if (hideAfterMs > 0 && !hideFired
                && wmMonotonicMs() - startedAt >= hideAfterMs) {
            hideFired = true;
            logLine("HIDE");
            outLine("hidden\n");
        }
        if (eofSeen) {
#ifdef _WIN32
            Sleep(50);
#else
            usleep(50000);
#endif
        }
    }
    return 0;
}
#endif

} // namespace gui

#endif // ARKSZEPT_GUI_WINDOW_MANAGER_H
