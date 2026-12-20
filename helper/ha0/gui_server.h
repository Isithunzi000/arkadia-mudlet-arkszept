// gui_server.h — tryb `gui serve`: minimalny serwer HTTP/1.1 wiazany na
// 127.0.0.1 dla mostka GUI (docs/GUI-MOSTEK.md). Jednowatkowy,
// nieblokujacy, deterministyczny; jedno zadanie na polaczenie (brak
// keep-alive). Fala A serwuje wylacznie HTTP — WebSocket dochodzi w
// Fali B razem ze strona UI (i klientem testowym), zeby nie zostawiac
// niepokrytego kodu.

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#endif

#include <deque>
#include <sstream>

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
    int64_t parkedAtMs = 0;
};

inline std::string lower(std::string value) {
    for (char& c : value) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return value;
}

class GuiServer {
public:
    GuiServer(uint32_t requestedPort, std::string authToken,
              int64_t leaseMilliseconds)
        : token(std::move(authToken)), leaseMs(leaseMilliseconds) {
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

    // Petla serwera; zwraca status zakonczenia do wyniku (success()).
    // Shutdown dopiero po wyslaniu odpowiedzi na /shutdown — inaczej
    // helper wychodzi, zanim klient dostanie 200 (RemoteDisconnected).
    std::string run() {
        enqueueShim("{\"v\":1,\"type\":\"hello\",\"payload\":{\"protocol\":1}}");
        std::string status;
        for (;;) {
            sweepParked();
            pollOnce();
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
    std::vector<Connection> connections;

    void enqueueShim(std::string json) {
        shimQueue.push_back({nextShimSeq++, std::move(json)});
    }

    void sweepParked() {
        int64_t nowMs = monotonicMs();
        for (auto& connection : connections) {
            if (!connection.parked) continue;
            std::string events;
            uint64_t next = connection.after;
            drainShim(connection.after, events, next);
            bool timeout = nowMs - connection.parkedAtMs >= kLongPollMs;
            if (!events.empty() || timeout) {
                connection.parked = false;
                respond(connection, 200, pollBody(events, next));
            }
        }
    }

    static std::string pollBody(const std::string& events, uint64_t next) {
        return std::string("{\"events\":[") + events + "],\"next\":"
            + std::to_string(next) + "}";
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

    void respond(Connection& connection, int code, const std::string& body) {
        const char* reason = code == 200 ? "200 OK"
            : code == 400 ? "400 Bad Request"
            : code == 403 ? "403 Forbidden" : "404 Not Found";
        connection.outgoing = std::string("HTTP/1.1 ") + reason
            + "\r\nContent-Type: application/json\r\nContent-Length: "
            + std::to_string(body.size())
            + "\r\nConnection: close\r\n\r\n" + body;
        connection.respondAndClose = true;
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

    void handle(Connection& connection, const Request& request) {
        if (!authorized(request)) {
            respond(connection, 403, "{\"error\":\"forbidden\"}");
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
        respond(connection, 404, "{\"error\":\"not-found\"}");
    }

    void handlePoll(Connection& connection, const Request& request) {
        uint64_t after = 0;
        auto value = request.query.find("after");
        if (value != request.query.end()) {
            bool digits = !value->second.empty();
            for (char c : value->second) digits = digits && std::isdigit(c);
            try {
                if (digits) after = std::stoull(value->second);
            } catch (...) {
                digits = false;
            }
            if (!digits) {
                respond(connection, 400, "{\"error\":\"bad-request\"}");
                return;
            }
        }
        std::string events;
        uint64_t next = after;
        drainShim(after, events, next);
        if (!events.empty()) {
            respond(connection, 200, pollBody(events, next));
            return;
        }
        connection.parked = true;
        connection.after = after;
        connection.parkedAtMs = monotonicMs();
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
        int ready = pollSockets(fds.data(), static_cast<nfds_t>(fds.size()),
                                static_cast<int>(kPollTickMs));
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
                    connection.socket.close();
                    connection.parked = false;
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
                || (it->respondAndClose && it->outgoing.empty());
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
        handle(connection, request);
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
static void guiCommand(const Arguments& args) {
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
    gui::GuiServer server(static_cast<uint32_t>(portValue), token,
                          static_cast<int64_t>(leaseValue * 1000));
    std::string ready = std::string("{\"port\":")
        + std::to_string(server.port) + ",\"token\":\""
        + jsonEscape(token) + "\",\"protocol\":1}";
    writeTextFile(readyPath, ready);
    std::string status = server.run();
    success("gui serve", std::string("{\"status\":\"") + status + "\"}");
}
