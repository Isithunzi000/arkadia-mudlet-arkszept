// Odtwarzanie z jawnym stanem sesji i natychmiastowym anulowaniem.
struct AudioPlayPaths {
    std::string session;
    std::string state;
    std::string result;
    std::string stop;
    std::string lock;
};

static AudioPlayPaths audioPlayPaths(const std::string& session, const std::string& dir) {
    validateSession(session);
    require(std::filesystem::is_directory(dir), "katalog sesji nie istnieje", "ARGUMENT", 2);
    std::string base = (std::filesystem::path(dir) / ("audio-" + session)).string();
    return {session, base + ".state.json", base + ".result.json",
            base + ".stop", base + ".start-lock"};
}

struct Playback {
    std::mutex mutex;
    std::vector<int16_t> samples;
    size_t position = 0;
};

static void playbackDataCallback(ma_device* device, void* output, const void*,
                                 ma_uint32 frames) {
    auto* playback = static_cast<Playback*>(device->pUserData);
    auto* destination = static_cast<int16_t*>(output);
    std::lock_guard<std::mutex> lock(playback->mutex);
    size_t available = playback->samples.size() - playback->position;
    size_t count = std::min<size_t>(frames, available);
    if (count) {
        std::copy_n(playback->samples.data() + playback->position, count, destination);
        playback->position += count;
    }
    if (count < frames) std::fill(destination + count, destination + frames, 0);
}

static void writePlaybackState(const AudioPlayPaths& paths, const std::string& status,
                               uint64_t frames, uint64_t position,
                               const std::string& input, const std::string& result,
                               const std::string& reason = "",
                               const Failure* failure = nullptr) {
    std::string json = "{\"protocol\":1,\"session\":\"" + paths.session +
        "\",\"status\":\"" + status + "\",\"pid\":" + std::to_string(processId()) +
        ",\"monotonicMs\":" + std::to_string(monotonicMs()) +
        ",\"frames\":" + std::to_string(frames) +
        ",\"position\":" + std::to_string(position) +
        ",\"input\":\"" + jsonEscape(input) +
        "\",\"result\":\"" + jsonEscape(result) + "\"";
    if (!reason.empty()) json += ",\"reason\":\"" + jsonEscape(reason) + "\"";
    if (failure) {
        json += ",\"errorCode\":\"" + jsonEscape(failure->code) +
                "\",\"errorMessage\":\"" + jsonEscape(failure->what()) +
                "\",\"errorStatus\":" + std::to_string(failure->status);
    }
    writeTextFile(paths.state, json + "}\n");
}

static std::string playbackData(const AudioPlayPaths& paths, const std::string& raw) {
    std::string data = "{\"session\":\"" + paths.session +
        "\",\"status\":\"" + stateString(raw, "status", "unknown") +
        "\",\"pid\":" + std::to_string(stateNumber(raw, "pid")) +
        ",\"state\":\"" + jsonEscape(paths.state) +
        "\",\"result\":\"" + jsonEscape(stateString(raw, "result", paths.result)) +
        "\",\"input\":\"" + jsonEscape(stateString(raw, "input")) +
        "\",\"frames\":" + std::to_string(stateNumber(raw, "frames")) +
        ",\"position\":" + std::to_string(stateNumber(raw, "position"));
    std::string reason = stateString(raw, "reason");
    if (!reason.empty()) data += ",\"reason\":\"" + jsonEscape(reason) + "\"";
    return data + "}";
}

static std::string readPlaybackState(const AudioPlayPaths& paths) {
    try {
        Bytes bytes = readFile(paths.state);
        return std::string(bytes.begin(), bytes.end());
    } catch (const Failure&) {
        return "";
    }
}

static bool syntheticPlaybackEnabled() {
#ifdef ARKSZEPT_TEST_HOOKS
    const char* value = std::getenv("ARKSZEPT_TEST_PLAYBACK");
    return value && std::string(value) == "clock";
#else
    return false;
#endif
}

static void audioPlay(const Arguments& args) {
    std::string session = required(args, "--session");
    std::string input = required(args, "--input");
    std::string dir = args.options.count("--dir") ? required(args, "--dir") :
        std::filesystem::absolute(std::filesystem::path(input).parent_path()).string();
    AudioPlayPaths paths = audioPlayPaths(session, dir);
    StartLock lock(paths.lock);
    std::string old = readPlaybackState(paths);
    if (!old.empty() && stateString(old, "status") == "playing" &&
        processAlive(stateNumber(old, "pid"))) {
        throw Failure("BUSY", "sesja odtwarzania jest juz aktywna", 7);
    }
    removeFileNoThrow(paths.stop);
    std::string sessionResult = resultPath.empty() ? paths.result : resultPath;
    Playback playback;
    playback.samples = decodeAudio(input, 8000).samples;
    ma_device device;
    bool initialized = false;
    bool synthetic = syntheticPlaybackEnabled();
    try {
        if (!synthetic) {
            ma_device_config config = ma_device_config_init(ma_device_type_playback);
            config.playback.format = ma_format_s16;
            config.playback.channels = 1;
            config.sampleRate = 8000;
            config.dataCallback = playbackDataCallback;
            config.pUserData = &playback;
            ma_result status = ma_device_init(nullptr, &config, &device);
            require(status == MA_SUCCESS, "wyjscie audio niedostepne", "DEVICE", 4);
            initialized = true;
            status = ma_device_start(&device);
            if (status != MA_SUCCESS) {
                ma_device_uninit(&device);
                throw Failure("DEVICE", "nie mozna uruchomic odtwarzania", 4);
            }
        }
        writePlaybackState(paths, "playing", playback.samples.size(), 0, input, sessionResult);
        std::string reason;
        while (true) {
            if (std::filesystem::exists(paths.stop)) {
                Bytes bytes = readFile(paths.stop);
                reason.assign(bytes.begin(), bytes.end());
                while (!reason.empty() && (reason.back() == '\n' || reason.back() == '\r')) reason.pop_back();
                if (reason.empty()) reason = "stop";
                break;
            }
            size_t position;
            {
                std::lock_guard<std::mutex> lockGuard(playback.mutex);
                position = playback.position;
            }
            if (position >= playback.samples.size()) { reason = "completed"; break; }
            writePlaybackState(paths, "playing", playback.samples.size(), position,
                               input, sessionResult);
            if (synthetic) {
                std::this_thread::sleep_for(std::chrono::milliseconds(5));
                std::lock_guard<std::mutex> lockGuard(playback.mutex);
                playback.position = std::min(playback.samples.size(), playback.position + 40);
            } else {
                std::this_thread::sleep_for(std::chrono::milliseconds(10));
            }
        }
        if (initialized) ma_device_uninit(&device);
        initialized = false;
        writePlaybackState(paths, "stopped", playback.samples.size(), playback.position,
                           input, sessionResult, reason);
        success("audio.play", playbackData(paths, readPlaybackState(paths)));
    } catch (const Failure& error) {
        if (initialized) ma_device_uninit(&device);
        writePlaybackState(paths, "failed", playback.samples.size(), playback.position,
                           input, sessionResult, "", &error);
        throw;
    }
}

static void audioStop(const Arguments& args) {
    AudioPlayPaths paths = audioPlayPaths(required(args, "--session"), required(args, "--dir"));
    std::string reason = required(args, "--reason");
    require(!reason.empty() && reason.size() <= 64, "nieprawidlowy powod stop", "ARGUMENT", 2);
    std::string state = readPlaybackState(paths);
    require(!state.empty(), "sesja odtwarzania nie istnieje", "INVALID_DATA", 6);
    std::string status = stateString(state, "status");
    if (status == "failed") throwStateFailure(state);
    if (status != "stopped") {
        require(status == "playing", "nieznany stan odtwarzania", "INTERNAL", 8);
        require(processAlive(stateNumber(state, "pid")),
                "proces odtwarzania zniknal bez wyniku", "INTERNAL", 8);
        writeTextFile(paths.stop, reason + "\n");
        int64_t deadline = monotonicMs() + 5000;
        while (monotonicMs() < deadline) {
            state = readPlaybackState(paths);
            status = stateString(state, "status");
            if (status == "stopped") break;
            if (status == "failed") throwStateFailure(state);
            require(processAlive(stateNumber(state, "pid")),
                    "proces odtwarzania zniknal bez wyniku", "INTERNAL", 8);
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        require(status == "stopped", "timeout zatrzymywania odtwarzania", "TIMEOUT", 5);
    }
    success("audio.stop", playbackData(paths, state));
}
