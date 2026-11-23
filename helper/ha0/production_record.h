// Produkcyjne sesje rekordera F3; plik wlaczany do jedynego CLI po parserze.
static std::string sha256(const Bytes& input) {
    static const uint32_t constants[64] = {
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
        0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
        0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
        0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
        0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
    Bytes data = input;
    uint64_t bits = static_cast<uint64_t>(data.size()) * 8;
    data.push_back(0x80);
    while (data.size() % 64 != 56) data.push_back(0);
    for (int shift = 56; shift >= 0; shift -= 8) data.push_back(static_cast<uint8_t>(bits >> shift));
    uint32_t hash[8] = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,
                        0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    auto rotate = [](uint32_t value, int count) {
        return (value >> count) | (value << (32 - count));
    };
    for (size_t offset = 0; offset < data.size(); offset += 64) {
        uint32_t words[64];
        for (int i = 0; i < 16; ++i) {
            size_t at = offset + i * 4;
            words[i] = (static_cast<uint32_t>(data[at]) << 24) |
                       (static_cast<uint32_t>(data[at + 1]) << 16) |
                       (static_cast<uint32_t>(data[at + 2]) << 8) | data[at + 3];
        }
        for (int i = 16; i < 64; ++i) {
            uint32_t s0 = rotate(words[i-15],7) ^ rotate(words[i-15],18) ^ (words[i-15] >> 3);
            uint32_t s1 = rotate(words[i-2],17) ^ rotate(words[i-2],19) ^ (words[i-2] >> 10);
            words[i] = words[i-16] + s0 + words[i-7] + s1;
        }
        uint32_t a=hash[0],b=hash[1],c=hash[2],d=hash[3];
        uint32_t e=hash[4],f=hash[5],g=hash[6],h=hash[7];
        for (int i = 0; i < 64; ++i) {
            uint32_t s1 = rotate(e,6) ^ rotate(e,11) ^ rotate(e,25);
            uint32_t choice = (e & f) ^ (~e & g);
            uint32_t t1 = h + s1 + choice + constants[i] + words[i];
            uint32_t s0 = rotate(a,2) ^ rotate(a,13) ^ rotate(a,22);
            uint32_t majority = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = s0 + majority;
            h=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
        }
        hash[0]+=a;hash[1]+=b;hash[2]+=c;hash[3]+=d;
        hash[4]+=e;hash[5]+=f;hash[6]+=g;hash[7]+=h;
    }
    static const char hex[] = "0123456789abcdef";
    std::string output;
    for (uint32_t value : hash) {
        for (int shift = 28; shift >= 0; shift -= 4) output += hex[(value >> shift) & 15];
    }
    return output;
}

static int64_t monotonicMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

static void validateSession(const std::string& session) {
    require(!session.empty() && session.size() <= 128, "nieprawidlowa sesja", "ARGUMENT", 2);
    for (unsigned char c : session) {
        require(std::isalnum(c) || c == '_' || c == '-',
                "sesja moze zawierac tylko litery, cyfry, _ i -", "ARGUMENT", 2);
    }
}

struct RecordPaths {
    std::string session;
    std::string state;
    std::string result;
    std::string output;
    std::string stop;
    std::string lock;
    std::string log;
};

static RecordPaths recordPaths(const std::string& session, const std::string& dir) {
    validateSession(session);
    require(std::filesystem::is_directory(dir), "katalog sesji nie istnieje", "ARGUMENT", 2);
    std::string base = (std::filesystem::path(dir) / ("record-" + session)).string();
    return {session, base + ".state.json", base + ".result.json", base + ".wav",
            base + ".stop", base + ".start-lock", base + ".log"};
}

static std::string stateString(const std::string& raw, const std::string& key,
                               const std::string& fallback = "") {
    std::string marker = "\"" + key + "\":\"";
    size_t at = raw.find(marker);
    if (at == std::string::npos) return fallback;
    at += marker.size();
    size_t end = raw.find('"', at);
    return end == std::string::npos ? fallback : raw.substr(at, end - at);
}

static uint64_t stateNumber(const std::string& raw, const std::string& key,
                            uint64_t fallback = 0) {
    std::string marker = "\"" + key + "\":";
    size_t at = raw.find(marker);
    if (at == std::string::npos) return fallback;
    at += marker.size();
    size_t end = at;
    while (end < raw.size() && std::isdigit(static_cast<unsigned char>(raw[end]))) ++end;
    if (end == at) return fallback;
    try { return std::stoull(raw.substr(at, end - at)); }
    catch (...) { return fallback; }
}

static std::string readState(const RecordPaths& paths) {
    try {
        Bytes bytes = readFile(paths.state);
        return std::string(bytes.begin(), bytes.end());
    } catch (const Failure&) {
        return "";
    }
}

static void validateRecordState(const std::string& raw, const std::string& session) {
    std::string trimmed = raw;
    while (!trimmed.empty() && (trimmed.back() == '\n' || trimmed.back() == '\r')) trimmed.pop_back();
    std::string status = stateString(trimmed, "status");
    bool known = status == "starting" || status == "recording" ||
                 status == "stopped" || status == "failed";
    require(trimmed.size() >= 2 && trimmed.front() == '{' && trimmed.back() == '}' &&
            trimmed.find("\"protocol\":1") != std::string::npos &&
            stateString(trimmed, "session") == session && known &&
            stateNumber(trimmed, "pid") > 0,
            "uszkodzony stan sesji", "INVALID_DATA", 6);
}

static bool processAlive(uint64_t pid) {
    if (!pid) return false;
#ifdef _WIN32
    HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, static_cast<DWORD>(pid));
    if (!process) return false;
    bool alive = WaitForSingleObject(process, 0) == WAIT_TIMEOUT;
    CloseHandle(process);
    return alive;
#else
    if (kill(static_cast<pid_t>(pid), 0) == 0) return true;
    return errno == EPERM;
#endif
}

class StartLock {
    std::string path_;
    bool owned_ = false;
public:
    explicit StartLock(const std::string& path) : path_(path) {
#ifdef _WIN32
        HANDLE handle = CreateFileA(path.c_str(), GENERIC_WRITE, 0, nullptr,
                                    CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        owned_ = handle != INVALID_HANDLE_VALUE;
        if (owned_) CloseHandle(handle);
#else
        int descriptor = open(path.c_str(), O_CREAT | O_EXCL | O_WRONLY, 0600);
        owned_ = descriptor >= 0;
        if (owned_) close(descriptor);
#endif
        require(owned_, "sesja jest juz uruchamiana", "BUSY", 7);
    }
    ~StartLock() { if (owned_) removeFileNoThrow(path_); }
};

static void writeRecordState(const RecordPaths& paths, const std::string& status,
                             uint64_t pid, int64_t started, uint64_t maxMs,
                             uint64_t samples, const std::string& reason = "",
                             const std::string& outputHash = "",
                             const Failure* failure = nullptr) {
    std::string json = "{\"protocol\":1,\"session\":\"" + paths.session +
        "\",\"status\":\"" + status + "\",\"pid\":" + std::to_string(pid) +
        ",\"monotonicMs\":" + std::to_string(started) +
        ",\"maxMs\":" + std::to_string(maxMs) +
        ",\"samples\":" + std::to_string(samples) +
        ",\"result\":\"" + jsonEscape(paths.result) +
        "\",\"output\":\"" + jsonEscape(paths.output) + "\"";
    if (!reason.empty()) json += ",\"reason\":\"" + jsonEscape(reason) + "\"";
    if (!outputHash.empty()) json += ",\"outputSha256\":\"" + outputHash + "\"";
    if (failure) {
        json += ",\"errorCode\":\"" + jsonEscape(failure->code) +
                "\",\"errorMessage\":\"" + jsonEscape(failure->what()) +
                "\",\"errorStatus\":" + std::to_string(failure->status);
    }
    json += "}\n";
    writeTextFile(paths.state, json);
}

static std::string recordData(const RecordPaths& paths, const std::string& raw) {
    std::string status = stateString(raw, "status", "unknown");
    std::string data = "{\"session\":\"" + paths.session +
        "\",\"status\":\"" + status + "\",\"pid\":" +
        std::to_string(stateNumber(raw, "pid")) +
        ",\"state\":\"" + jsonEscape(paths.state) +
        "\",\"result\":\"" + jsonEscape(paths.result) +
        "\",\"output\":\"" + jsonEscape(paths.output) +
        "\",\"maxMs\":" + std::to_string(stateNumber(raw, "maxMs")) +
        ",\"samples\":" + std::to_string(stateNumber(raw, "samples"));
    std::string reason = stateString(raw, "reason");
    std::string hash = stateString(raw, "outputSha256");
    if (!reason.empty()) data += ",\"reason\":\"" + jsonEscape(reason) + "\"";
    if (!hash.empty()) data += ",\"outputSha256\":\"" + hash + "\"";
    return data + "}";
}

[[noreturn]] static void throwStateFailure(const std::string& raw) {
    std::string code = stateString(raw, "errorCode", "INTERNAL");
    std::string message = stateString(raw, "errorMessage", "rekorder zakonczyl sie bledem");
    throw Failure(code, message, static_cast<int>(stateNumber(raw, "errorStatus", 8)));
}

static std::string executablePath;

static uint64_t spawnRecorder(const Arguments& args, const RecordPaths& paths,
                              const std::string& maxMs) {
    std::vector<std::string> command = {executablePath, "record", "worker",
        "--session", paths.session, "--dir", required(args, "--dir"),
        "--max-ms", maxMs, "--bind", required(args, "--bind")};
    if (args.options.count("--ptt")) command.push_back("--ptt");
    if (args.options.count("--watch-focus")) command.push_back("--watch-focus");
#ifdef _WIN32
    auto quote = [](const std::string& value) {
        std::string out = "\"";
        for (char c : value) { if (c == '"') out += '\\'; out += c; }
        return out + "\"";
    };
    std::string line;
    for (const auto& part : command) line += quote(part) + " ";
    STARTUPINFOA startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    std::vector<char> mutableLine(line.begin(), line.end());
    mutableLine.push_back(0);
    BOOL created = CreateProcessA(executablePath.c_str(), mutableLine.data(),
        nullptr, nullptr, FALSE, DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP,
        nullptr, nullptr, &startup, &process);
    require(created, "nie mozna uruchomic rekordera", "DEVICE", 4);
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return process.dwProcessId;
#else
    pid_t pid = fork();
    require(pid >= 0, "nie mozna uruchomic rekordera", "DEVICE", 4);
    if (pid == 0) {
        setsid();
        umask(077);
        int descriptor = open(paths.log.c_str(), O_CREAT | O_WRONLY | O_APPEND, 0600);
        if (descriptor >= 0) {
            dup2(descriptor, STDOUT_FILENO);
            dup2(descriptor, STDERR_FILENO);
            close(descriptor);
        }
        int null = open("/dev/null", O_RDONLY);
        if (null >= 0) { dup2(null, STDIN_FILENO); close(null); }
        std::vector<char*> raw;
        for (auto& part : command) raw.push_back(part.data());
        raw.push_back(nullptr);
        execv(executablePath.c_str(), raw.data());
        _exit(127);
    }
    return static_cast<uint64_t>(pid);
#endif
}

static std::string syntheticCaptureMode() {
#ifdef ARKSZEPT_TEST_HOOKS
    const char* value = std::getenv("ARKSZEPT_TEST_CAPTURE");
    if (value && (std::string(value) == "silence" || std::string(value) == "tone")) {
        return value;
    }
#endif
    return "";
}

static std::string testRecordFault() {
#ifdef ARKSZEPT_TEST_HOOKS
    const char* value = std::getenv("ARKSZEPT_TEST_RECORD_FAULT");
    return value ? value : "";
#else
    return "";
#endif
}

static void runRecorder(const Arguments& args, const RecordPaths& paths,
                        uint64_t maxMs, int64_t started) {
#ifdef ARKSZEPT_TEST_HOOKS
    std::string fault = testRecordFault();
    if (fault == "busy") throw Failure("BUSY", "mikrofon jest zajety", 7);
    if (fault == "permission") throw Failure("PERMISSION", "brak uprawnien do mikrofonu", 4);
    if (fault == "start-hang") {
        std::this_thread::sleep_for(std::chrono::seconds(60));
        throw Failure("INTERNAL", "testowy hang rekordera", 8);
    }
#endif
    auto monitor = std::make_unique<PlatformMonitor>(args);
    Capture capture{{}, {}, static_cast<size_t>(maxMs * 8)};
    ma_device device;
    bool deviceInitialized = false;
    const std::string synthetic = syntheticCaptureMode();
    if (synthetic.empty()) {
        ma_device_config config = ma_device_config_init(ma_device_type_capture);
        config.capture.format = ma_format_s16;
        config.capture.channels = 1;
        config.sampleRate = 8000;
        config.dataCallback = captureCallback;
        config.pUserData = &capture;
        ma_result result = ma_device_init(nullptr, &config, &device);
        require(result == MA_SUCCESS, "mikrofon niedostepny", "DEVICE", 4);
        deviceInitialized = true;
        result = ma_device_start(&device);
        if (result != MA_SUCCESS) {
            ma_device_uninit(&device);
            throw Failure("DEVICE", "nie mozna uruchomic mikrofonu", 4);
        }
    }
    writeRecordState(paths, "recording", processId(), started, maxMs, 0);
    std::string reason;
    int64_t lastUpdate = 0;
    try {
        while (true) {
            reason = monitor->poll();
            if (!reason.empty()) break;
            if (std::filesystem::exists(paths.stop)) {
                Bytes bytes = readFile(paths.stop);
                reason.assign(bytes.begin(), bytes.end());
                while (!reason.empty() && (reason.back() == '\n' || reason.back() == '\r')) reason.pop_back();
                if (reason.empty()) reason = "stop";
                break;
            }
            size_t samples;
            {
                std::lock_guard<std::mutex> lock(capture.mutex);
                samples = capture.samples.size();
            }
            if (samples >= capture.limit) { reason = "timeout"; break; }
            int64_t now = monotonicMs();
            if (now - lastUpdate >= 25) {
                writeRecordState(paths, "recording", processId(), started, maxMs, samples);
                lastUpdate = now;
            }
            if (!synthetic.empty()) {
                std::this_thread::sleep_for(std::chrono::milliseconds(5));
                std::lock_guard<std::mutex> lock(capture.mutex);
                size_t count = std::min<size_t>(40, capture.limit - capture.samples.size());
                if (synthetic == "tone") {
                    size_t offset = capture.samples.size();
                    for (size_t i = 0; i < count; ++i) {
                        size_t at = offset + i;
                        double value = 9000.0 * std::sin(2.0 * M_PI * 440.0 * at / 8000.0)
                                     + 5000.0 * std::sin(2.0 * M_PI * 880.0 * at / 8000.0);
                        capture.samples.push_back(static_cast<int16_t>(std::llround(value)));
                    }
                } else {
                    capture.samples.insert(capture.samples.end(), count, 0);
                }
            } else {
                std::this_thread::sleep_for(std::chrono::milliseconds(5));
            }
        }
        if (deviceInitialized) ma_device_uninit(&device);
        deviceInitialized = false;
        std::vector<int16_t> samples;
        {
            std::lock_guard<std::mutex> lock(capture.mutex);
            samples = capture.samples;
        }
        writeWav(paths.output, 8000, samples);
        std::string hash = sha256(readFile(paths.output));
        writeRecordState(paths, "stopped", processId(), started, maxMs,
                         samples.size(), reason, hash);
        success("record.stop", recordData(paths, readState(paths)));
    } catch (...) {
        if (deviceInitialized) ma_device_uninit(&device);
        throw;
    }
}

static void recordWorker(const Arguments& args) {
    std::string session = required(args, "--session");
    RecordPaths paths = recordPaths(session, required(args, "--dir"));
    uint64_t maxMs = static_cast<uint64_t>(number(args, "--max-ms"));
    int64_t started = monotonicMs();
    resultPath = paths.result;
    writeRecordState(paths, "starting", processId(), started, maxMs, 0);
    try {
        runRecorder(args, paths, maxMs, started);
    } catch (const Failure& error) {
        writeRecordState(paths, "failed", processId(), started, maxMs, 0, "", "", &error);
        throw;
    }
}

static void recordStart(const Arguments& args) {
    std::string session = required(args, "--session");
    RecordPaths paths = recordPaths(session, required(args, "--dir"));
    double rawMax = number(args, "--max-ms");
    require(rawMax >= 1 && rawMax <= 30000 && std::floor(rawMax) == rawMax,
            "max-ms musi byc liczba calkowita 1..30000", "ARGUMENT", 2);
    uint64_t maxMs = static_cast<uint64_t>(rawMax);
    required(args, "--bind");
    StartLock lock(paths.lock);
    std::string old = readState(paths);
    if (!old.empty()) {
        std::string status = stateString(old, "status");
        if ((status == "starting" || status == "recording") &&
            processAlive(stateNumber(old, "pid"))) {
            throw Failure("BUSY", "sesja nagrywania jest juz aktywna", 7);
        }
    }
    for (const std::string* path : {&paths.state, &paths.result, &paths.output,
                                    &paths.stop, &paths.log}) {
        removeFileNoThrow(*path);
    }
    uint64_t pid = spawnRecorder(args, paths, std::to_string(maxMs));
    int64_t deadline = monotonicMs() + 5000;
    while (monotonicMs() < deadline) {
        std::string state = readState(paths);
        std::string status = stateString(state, "status");
        if (status == "recording" && stateNumber(state, "pid") == pid) {
            success("record.start", recordData(paths, state));
            return;
        }
        if (status == "failed") throwStateFailure(state);
        if (!processAlive(pid)) {
            throw Failure("INTERNAL", "rekorder zakonczyl sie przed gotowoscia", 8);
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
#ifndef _WIN32
    kill(static_cast<pid_t>(pid), SIGTERM);
#else
    HANDLE process = OpenProcess(PROCESS_TERMINATE, FALSE, static_cast<DWORD>(pid));
    if (process) { TerminateProcess(process, 1); CloseHandle(process); }
#endif
    throw Failure("TIMEOUT", "rekorder nie osiagnal gotowosci", 5);
}

static void recordStatus(const Arguments& args) {
    RecordPaths paths = recordPaths(required(args, "--session"), required(args, "--dir"));
    std::string state = readState(paths);
    require(!state.empty(), "sesja nagrywania nie istnieje", "INVALID_DATA", 6);
    validateRecordState(state, paths.session);
    std::string status = stateString(state, "status");
    if (status == "failed") throwStateFailure(state);
    if ((status == "starting" || status == "recording") &&
        !processAlive(stateNumber(state, "pid"))) {
        throw Failure("INTERNAL", "proces rekordera zniknal bez wyniku", 8);
    }
    require(status == "recording" || status == "stopped",
            "sesja nie jest jeszcze gotowa", "BUSY", 7);
    success("record.status", recordData(paths, state));
}

static void recordStop(const Arguments& args) {
    RecordPaths paths = recordPaths(required(args, "--session"), required(args, "--dir"));
    std::string reason = required(args, "--reason");
    require(!reason.empty() && reason.size() <= 64, "nieprawidlowy powod stop", "ARGUMENT", 2);
    std::string state = readState(paths);
    require(!state.empty(), "sesja nagrywania nie istnieje", "INVALID_DATA", 6);
    validateRecordState(state, paths.session);
    std::string status = stateString(state, "status");
    if (status == "failed") throwStateFailure(state);
    if (status != "stopped") {
        require(status == "starting" || status == "recording",
                "nieznany stan sesji", "INTERNAL", 8);
        require(processAlive(stateNumber(state, "pid")),
                "proces rekordera zniknal bez wyniku", "INTERNAL", 8);
        writeTextFile(paths.stop, reason + "\n");
        int64_t deadline = monotonicMs() + 5000;
        while (monotonicMs() < deadline) {
            state = readState(paths);
            status = stateString(state, "status");
            if (status == "stopped") break;
            if (status == "failed") throwStateFailure(state);
            require(processAlive(stateNumber(state, "pid")),
                    "proces rekordera zniknal bez wyniku", "INTERNAL", 8);
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        require(status == "stopped", "timeout zatrzymywania rekordera", "TIMEOUT", 5);
    }
    success("record.stop", recordData(paths, state));
}

static void recordCommand(const Arguments& args) {
    require(args.positional.size() == 2, "record start|status|stop", "ARGUMENT", 2);
    const std::string& action = args.positional[1];
    if (action == "start") recordStart(args);
    else if (action == "status") recordStatus(args);
    else if (action == "stop") recordStop(args);
    else if (action == "worker") recordWorker(args);
    else throw Failure("ARGUMENT", "nieznana operacja record", 2);
}
