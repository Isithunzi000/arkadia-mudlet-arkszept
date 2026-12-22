// ArkSzept HA0: natywny spike multimedialny, bez integracji z pluginem.
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

extern "C" {
#include "codec2.h"
#include <opus.h>
#include <webp/decode.h>
#include <webp/encode.h>
#include <avif/avif.h>
#include <png.h>
#include <jpeglib.h>
}

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cctype>
#include <cmath>
// MinGW zgodny ze scislym C++17 nie deklaruje M_PI (Linux maskuje to przez
// _GNU_SOURCE) — guard przenosny, bez zmiany wartosci ani precyzji.
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
#include <setjmp.h>

#ifdef _WIN32
// winsock2 przed windows.h: winsock.h dolaczony przez windows.h uniewaznilby
// deklaracje winsock2 uzywane przez gui_server.h.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#else
#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#endif

using Bytes = std::vector<uint8_t>;
using Packets = std::vector<Bytes>;

struct Failure : std::runtime_error {
    std::string code;
    int status;
    Failure(std::string c, const std::string& message, int s = 6)
        : std::runtime_error(message), code(std::move(c)), status(s) {}
};

static void require(bool condition, const std::string& message,
                    const std::string& code = "INVALID_DATA", int status = 6) {
    if (!condition) throw Failure(code, message, status);
}

static Bytes readFile(const std::string& path) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    require(in.good(), "nie mozna otworzyc wejscia", "IO", 6);
    auto size = in.tellg();
    require(size >= 0, "nie mozna ustalic rozmiaru wejscia", "IO", 6);
    Bytes data(static_cast<size_t>(size));
    in.seekg(0);
    if (!data.empty()) in.read(reinterpret_cast<char*>(data.data()), size);
    require(in.good() || in.eof(), "nie mozna odczytac wejscia", "IO", 6);
    return data;
}

static std::atomic<uint64_t> temporaryCounter{0};

static uint64_t processId() {
#ifdef _WIN32
    return static_cast<uint64_t>(GetCurrentProcessId());
#else
    return static_cast<uint64_t>(getpid());
#endif
}

static std::string temporaryPath(const std::string& path) {
    auto tick = std::chrono::steady_clock::now().time_since_epoch().count();
    return path + ".tmp-" + std::to_string(processId()) + "-" +
           std::to_string(tick) + "-" + std::to_string(++temporaryCounter);
}

static void removeFileNoThrow(const std::string& path) {
    std::error_code error;
    std::filesystem::remove(path, error);
}

static void commitTemporary(const std::string& temporary, const std::string& path) {
#ifdef _WIN32
    if (!MoveFileExA(temporary.c_str(), path.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        removeFileNoThrow(temporary);
        throw Failure("IO", "nie mozna atomowo opublikowac wyjscia", 6);
    }
#else
    if (std::rename(temporary.c_str(), path.c_str()) != 0) {
        removeFileNoThrow(temporary);
        throw Failure("IO", "nie mozna atomowo opublikowac wyjscia", 6);
    }
#endif
}

static void writeFile(const std::string& path, const Bytes& data) {
    require(!path.empty(), "pusta sciezka wyjscia", "ARGUMENT", 2);
    std::string temporary = temporaryPath(path);
    try {
        std::ofstream out(temporary, std::ios::binary | std::ios::trunc);
        require(out.good(), "nie mozna otworzyc wyjscia", "IO", 6);
        if (!data.empty()) {
            out.write(reinterpret_cast<const char*>(data.data()),
                      static_cast<std::streamsize>(data.size()));
        }
        out.flush();
        require(out.good(), "nie mozna zapisac wyjscia", "IO", 6);
        out.close();
        require(out.good(), "nie mozna zamknac wyjscia", "IO", 6);
#ifndef _WIN32
        chmod(temporary.c_str(), 0600);
#endif
        commitTemporary(temporary, path);
    } catch (...) {
        removeFileNoThrow(temporary);
        throw;
    }
}

static void writeFile(const std::string& path, const uint8_t* data, size_t size) {
    writeFile(path, Bytes(data, data + size));
}

static void writeTextFile(const std::string& path, const std::string& text) {
    writeFile(path, reinterpret_cast<const uint8_t*>(text.data()), text.size());
}

static std::string jsonEscape(const std::string& value) {
    std::string out;
    for (unsigned char c : value) {
        if (c == '\\' || c == '"') { out += '\\'; out += c; }
        else if (c >= 0x20 && c < 0x7f) out += c;
    }
    return out;
}

static std::string resultPath;

static void emitResult(const std::string& json, bool strict = false) {
    if (!resultPath.empty()) {
        try {
            writeTextFile(resultPath, json);
        } catch (const std::exception& error) {
            if (strict) throw Failure("IO", "nie mozna zapisac pliku wyniku", 6);
            std::cerr << "nie mozna zapisac pliku wyniku: " << error.what() << "\n";
        }
    }
    std::cout << json;
}

static void success(const std::string& operation, const std::string& data = "{}") {
    emitResult("{\"ok\":true,\"protocol\":1,\"operation\":\"" +
               jsonEscape(operation) + "\",\"data\":" + data + "}\n", true);
}

static void failureResult(const Failure& error) {
    bool retryable = error.code == "BUSY" || error.code == "TIMEOUT" ||
                     error.code == "DEVICE";
    emitResult("{\"ok\":false,\"protocol\":1,\"error\":{\"code\":\"" +
               jsonEscape(error.code) + "\",\"message\":\"" +
               jsonEscape(error.what()) + "\",\"retryable\":" +
               (retryable ? "true" : "false") + "}}\n");
}

struct Pcm {
    uint32_t rate = 0;
    std::vector<int16_t> samples;
};

static Pcm decodeAudioNative(const std::string& path) {
    ma_decoder_config config = ma_decoder_config_init(ma_format_s16, 1, 0);
    ma_decoder decoder;
    ma_result result = ma_decoder_init_file(path.c_str(), &config, &decoder);
    require(result == MA_SUCCESS, "nie mozna zdekodowac audio", "INVALID_DATA", 6);
    Pcm pcm;
    int16_t buffer[4096];
    for (;;) {
        ma_uint64 frames = 0;
        result = ma_decoder_read_pcm_frames(&decoder, buffer, 4096, &frames);
        pcm.samples.insert(pcm.samples.end(), buffer, buffer + frames);
        if (result == MA_AT_END) break;
        require(result == MA_SUCCESS, "blad odczytu audio", "INVALID_DATA", 6);
    }
    require(!pcm.samples.empty(), "puste audio");
    ma_format format = ma_format_s16;
    ma_uint32 channels = 1;
    ma_uint32 rate = 0;
    result = ma_decoder_get_data_format(&decoder, &format, &channels, &rate, nullptr, 0);
    ma_decoder_uninit(&decoder);
    require(result == MA_SUCCESS && rate > 0, "nie mozna odczytac probkowania", "INVALID_DATA", 6);
    pcm.rate = rate;
    return pcm;
}

static void writeWav(const std::string& path, uint32_t rate,
                     const std::vector<int16_t>& samples) {
    std::string temporary = temporaryPath(path);
    try {
        ma_encoder_config config = ma_encoder_config_init(
            ma_encoding_format_wav, ma_format_s16, 1, rate);
        ma_encoder encoder;
        ma_result result = ma_encoder_init_file(temporary.c_str(), &config, &encoder);
        require(result == MA_SUCCESS, "nie mozna utworzyc WAV", "IO", 6);
        ma_uint64 written = 0;
        if (!samples.empty()) {
            result = ma_encoder_write_pcm_frames(&encoder, samples.data(),
                                                 samples.size(), &written);
        }
        ma_encoder_uninit(&encoder);
        require(result == MA_SUCCESS && written == samples.size(),
                "nie mozna zapisac WAV", "IO", 6);
#ifndef _WIN32
        chmod(temporary.c_str(), 0600);
#endif
        commitTemporary(temporary, path);
    } catch (...) {
        removeFileNoThrow(temporary);
        throw;
    }
}

static void synthesize(const std::string& path, double seconds, uint32_t rate) {
    require(seconds > 0 && seconds <= 30 && rate == 8000,
            "synthesize: wymagane 0 < seconds <= 30 i 8 kHz", "ARGUMENT", 2);
    std::vector<int16_t> samples(static_cast<size_t>(seconds * rate + 0.5));
    for (size_t i = 0; i < samples.size(); ++i) {
        double value = 9000.0 * std::sin(2.0 * 3.14159265358979323846 * 440.0 * i / rate)
                     + 5000.0 * std::sin(2.0 * 3.14159265358979323846 * 880.0 * i / rate);
        samples[i] = static_cast<int16_t>(std::llround(value));
    }
    writeWav(path, rate, samples);
}

struct Capture {
    std::mutex mutex;
    std::vector<int16_t> samples;
    size_t limit;
};

static void captureCallback(ma_device* device, void*, const void* input,
                            ma_uint32 frames) {
    auto* capture = static_cast<Capture*>(device->pUserData);
    std::lock_guard<std::mutex> lock(capture->mutex);
    size_t remaining = capture->limit > capture->samples.size()
        ? capture->limit - capture->samples.size() : 0;
    size_t count = std::min<size_t>(frames, remaining);
    const auto* pcm = static_cast<const int16_t*>(input);
    capture->samples.insert(capture->samples.end(), pcm, pcm + count);
}

static void capture(const std::string& path, double seconds) {
    require(seconds > 0 && seconds <= 30, "capture: nieprawidlowy czas", "ARGUMENT", 2);
    Capture state{{}, {}, static_cast<size_t>(seconds * 8000)};
    ma_device_config config = ma_device_config_init(ma_device_type_capture);
    config.capture.format = ma_format_s16;
    config.capture.channels = 1;
    config.sampleRate = 8000;
    config.dataCallback = captureCallback;
    config.pUserData = &state;
    ma_device device;
    ma_result result = ma_device_init(nullptr, &config, &device);
    require(result == MA_SUCCESS, "mikrofon niedostepny", "DEVICE", 4);
    result = ma_device_start(&device);
    if (result != MA_SUCCESS) {
        ma_device_uninit(&device);
        throw Failure("DEVICE", "nie mozna uruchomic mikrofonu", 4);
    }
    while (ma_device_is_started(&device)) {
        {
            std::lock_guard<std::mutex> lock(state.mutex);
            if (state.samples.size() >= state.limit) break;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    ma_device_uninit(&device);
    require(state.samples.size() == state.limit, "capture: niepelne dane", "DEVICE", 4);
    writeWav(path, 8000, state.samples);
}

static int codec2Mode(const std::string& codec) {
    if (codec == "c2-3200") return CODEC2_MODE_3200;
    if (codec == "c2-2400") return CODEC2_MODE_2400;
    if (codec == "c2-1300") return CODEC2_MODE_1300;
    throw Failure("UNSUPPORTED", "nieobslugiwany codec2", 3);
}

static Bytes codec2Encode(const std::string& codec, const Pcm& pcm) {
    require(pcm.rate == 8000, "codec2 wymaga PCM 8 kHz");
    CODEC2* state = codec2_create(codec2Mode(codec));
    require(state != nullptr, "codec2_create nie powiodl sie", "INTERNAL", 8);
    int spf = codec2_samples_per_frame(state);
    int bpf = codec2_bytes_per_frame(state);
    size_t frames = pcm.samples.size() / spf;
    require(frames > 0, "audio krotsze niz ramka codec2");
    Bytes output(frames * bpf);
    for (size_t frame = 0; frame < frames; ++frame) {
        codec2_encode(state, output.data() + frame * bpf,
                      const_cast<int16_t*>(pcm.samples.data() + frame * spf));
    }
    codec2_destroy(state);
    return output;
}

static Pcm codec2Decode(const std::string& codec, const Bytes& input) {
    CODEC2* state = codec2_create(codec2Mode(codec));
    require(state != nullptr, "codec2_create nie powiodl sie", "INTERNAL", 8);
    int spf = codec2_samples_per_frame(state);
    int bpf = codec2_bytes_per_frame(state);
    require(!input.empty() && input.size() % bpf == 0,
            "niepelna ramka codec2");
    Pcm pcm;
    pcm.rate = 8000;
    pcm.samples.resize(input.size() / bpf * spf);
    for (size_t off = 0, frame = 0; off < input.size(); off += bpf, ++frame) {
        codec2_decode_ber(state, pcm.samples.data() + frame * spf,
                          const_cast<uint8_t*>(input.data() + off), 0.0f);
    }
    codec2_destroy(state);
    return pcm;
}

static Packets opusEncode(const Pcm& pcm, int bitrateBps, bool vbr) {
    require(pcm.rate == 48000, "Opus wymaga PCM 48 kHz");
    int error = OPUS_OK;
    OpusEncoder* encoder = opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &error);
    require(encoder && error == OPUS_OK, "opus_encoder_create nie powiodl sie", "INTERNAL", 8);
    require(opus_encoder_ctl(encoder, OPUS_SET_BITRATE(bitrateBps)) == OPUS_OK &&
            opus_encoder_ctl(encoder, OPUS_SET_VBR(vbr ? 1 : 0)) == OPUS_OK,
            "konfiguracja Opus nie powiodla sie", "INTERNAL", 8);
    size_t frames = pcm.samples.size() / 960;
    require(frames > 0, "audio krotsze niz 20 ms");
    Packets packets;
    for (size_t frame = 0; frame < frames; ++frame) {
        Bytes packet(4000);
        int size = opus_encode(encoder, pcm.samples.data() + frame * 960, 960,
                               packet.data(), packet.size());
        if (size <= 0) {
            opus_encoder_destroy(encoder);
            throw Failure("INTERNAL", "opus_encode nie powiodl sie", 8);
        }
        packet.resize(size);
        packets.push_back(std::move(packet));
    }
    opus_encoder_destroy(encoder);
    return packets;
}

static Pcm opusDecode(const Packets& packets) {
    require(!packets.empty(), "brak pakietow Opus");
    int error = OPUS_OK;
    OpusDecoder* decoder = opus_decoder_create(48000, 1, &error);
    require(decoder && error == OPUS_OK, "opus_decoder_create nie powiodl sie", "INTERNAL", 8);
    Pcm pcm;
    pcm.rate = 48000;
    for (const Bytes& packet : packets) {
        require(!packet.empty() && packet.size() <= 0x7fffffff, "nieprawidlowy pakiet Opus");
        opus_int32 decoded[5760];
        int count = opus_decode24(decoder, packet.data(), static_cast<opus_int32>(packet.size()),
                                  decoded, 5760, 0);
        if (count <= 0) {
            opus_decoder_destroy(decoder);
            throw Failure("INVALID_DATA", "uszkodzony pakiet Opus", 6);
        }
        for (int i = 0; i < count; ++i) {
            opus_int32 value = decoded[i];
            value = std::max<opus_int32>(-0x007fff00, std::min<opus_int32>(0x007fff00, value));
            pcm.samples.push_back(static_cast<int16_t>((value + 128) >> 8));
        }
    }
    opus_decoder_destroy(decoder);
    return pcm;
}

static Bytes packDiet(const Packets& packets) {
    require(!packets.empty() && packets.size() <= 0xffff, "diet: liczba pakietow poza zakresem");
    size_t total = 2 + packets.size() * 2;
    for (const Bytes& packet : packets) {
        require(!packet.empty() && packet.size() <= 0xffff, "diet: rozmiar pakietu poza zakresem");
        total += packet.size();
    }
    Bytes output;
    output.reserve(total);
    output.push_back(packets.size() & 0xff);
    output.push_back((packets.size() >> 8) & 0xff);
    for (const Bytes& packet : packets) {
        output.push_back(packet.size() & 0xff);
        output.push_back((packet.size() >> 8) & 0xff);
        output.insert(output.end(), packet.begin(), packet.end());
    }
    return output;
}

static Packets unpackDiet(const Bytes& input) {
    require(input.size() >= 5, "diet: za krotkie dane");
    size_t count = input[0] | (static_cast<size_t>(input[1]) << 8);
    require(count > 0, "diet: pusta lista");
    Packets packets;
    size_t off = 2;
    for (size_t i = 0; i < count; ++i) {
        require(off + 2 <= input.size(), "diet: obciety rozmiar");
        size_t size = input[off] | (static_cast<size_t>(input[off + 1]) << 8);
        off += 2;
        require(size > 0 && off + size <= input.size(), "diet: obciety pakiet");
        packets.emplace_back(input.begin() + off, input.begin() + off + size);
        off += size;
    }
    require(off == input.size(), "diet: dodatkowe bajty");
    return packets;
}

static void append(Bytes& out, const Bytes& part) {
    out.insert(out.end(), part.begin(), part.end());
}

static void writeId(Bytes& out, uint32_t id) {
    Bytes bytes;
    while (id > 0) {
        bytes.insert(bytes.begin(), id & 0xff);
        id >>= 8;
    }
    append(out, bytes);
}

static void writeVint(Bytes& out, uint64_t value) {
    require(value > 0, "writeVint: rozmiar musi byc > 0", "INTERNAL", 8);
    int width = 8;
    for (int w = 1; w <= 7; ++w) {
        if (value < ((uint64_t(1) << (7 * w)) - 1)) { width = w; break; }
    }
    uint64_t marked = (uint64_t(1) << (7 * width)) + value;
    for (int i = width - 1; i >= 0; --i) {
        out.push_back((marked >> (8 * i)) & 0xff);
    }
}

static Bytes element(uint32_t id, const Bytes& payload) {
    Bytes out;
    writeId(out, id);
    writeVint(out, payload.size());
    append(out, payload);
    return out;
}

static Bytes uintElement(uint32_t id, uint64_t value, size_t width = 0) {
    Bytes bytes;
    while (value > 0) {
        bytes.insert(bytes.begin(), value & 0xff);
        value >>= 8;
    }
    while (bytes.size() < width) bytes.insert(bytes.begin(), 0);
    return element(id, bytes);
}

static Bytes stringElement(uint32_t id, const std::string& value) {
    return element(id, Bytes(value.begin(), value.end()));
}

static Bytes floatElement(uint32_t id, double value) {
    uint64_t bits;
    static_assert(sizeof(bits) == sizeof(value), "float64 wymagany");
    std::memcpy(&bits, &value, sizeof(bits));
    Bytes bytes(8);
    for (int i = 0; i < 8; ++i) bytes[i] = (bits >> (56 - 8 * i)) & 0xff;
    return element(id, bytes);
}

static Bytes opusHead() {
    return Bytes{'O','p','u','s','H','e','a','d',1,1,0x38,0x01,
                 0x80,0xbb,0x00,0x00,0,0,0};
}

static Bytes muxWebM(const Packets& packets) {
    require(!packets.empty(), "WebM: brak pakietow");
    require(packets.size() * 20 <= 32767, "WebM: strumien ponad 32767 ms");
    Bytes headPayload;
    append(headPayload, uintElement(0x4286, 1));
    append(headPayload, uintElement(0x42f7, 1));
    append(headPayload, uintElement(0x42f2, 4));
    append(headPayload, uintElement(0x42f3, 8));
    append(headPayload, stringElement(0x4282, "webm"));
    append(headPayload, uintElement(0x4287, 4));
    append(headPayload, uintElement(0x4285, 2));
    Bytes output = element(0x1a45dfa3, headPayload);

    Bytes infoPayload;
    append(infoPayload, uintElement(0x2ad7b1, 1000000));
    append(infoPayload, stringElement(0x4d80, "arkszept-vos"));
    append(infoPayload, stringElement(0x5741, "arkszept-vos"));
    append(infoPayload, floatElement(0x4489, packets.size() * 20.0));
    Bytes info = element(0x1549a966, infoPayload);

    Bytes audioPayload;
    append(audioPayload, floatElement(0xb5, 48000.0));
    append(audioPayload, uintElement(0x9f, 1));
    Bytes audio = element(0xe1, audioPayload);
    Bytes trackPayload;
    append(trackPayload, uintElement(0xd7, 1));
    append(trackPayload, uintElement(0x73c5, 1));
    append(trackPayload, uintElement(0x83, 2));
    append(trackPayload, uintElement(0xb9, 1));
    append(trackPayload, uintElement(0x88, 1));
    append(trackPayload, stringElement(0x86, "A_OPUS"));
    append(trackPayload, uintElement(0x56aa, 6500000));
    append(trackPayload, uintElement(0x56bb, 80000000));
    append(trackPayload, element(0x63a2, opusHead()));
    append(trackPayload, audio);
    Bytes tracks = element(0x1654ae6b, element(0xae, trackPayload));

    Bytes clusterPayload = uintElement(0xe7, 0, 1);
    for (size_t i = 0; i < packets.size(); ++i) {
        Bytes block{0x81, static_cast<uint8_t>((i * 20 >> 8) & 0xff),
                    static_cast<uint8_t>((i * 20) & 0xff), 0x80};
        append(block, packets[i]);
        append(clusterPayload, element(0xa3, block));
    }
    Bytes cluster = element(0x1f43b675, clusterPayload);
    Bytes segmentPayload;
    append(segmentPayload, info);
    append(segmentPayload, tracks);
    append(segmentPayload, cluster);
    append(output, element(0x18538067, segmentPayload));
    return output;
}

struct Field { uint32_t id; size_t start; size_t end; };
struct ReadValue { uint64_t value; size_t width; };

static ReadValue readId(const Bytes& data, size_t off) {
    require(off < data.size(), "WebM: obciete ID");
    uint8_t first = data[off];
    int width = first & 0x80 ? 1 : first & 0x40 ? 2 : first & 0x20 ? 3 :
                first & 0x10 ? 4 : 0;
    require(width > 0 && off + width <= data.size(), "WebM: nieprawidlowe ID");
    uint32_t id = 0;
    for (int i = 0; i < width; ++i) id = id * 256 + data[off + i];
    return {id, static_cast<size_t>(width)};
}

static ReadValue readSize(const Bytes& data, size_t off) {
    require(off < data.size(), "WebM: obciety rozmiar");
    uint8_t first = data[off];
    int width = 1;
    uint8_t mask = 0x80;
    while (width <= 8 && !(first & mask)) { ++width; mask >>= 1; }
    require(width <= 8 && off + width <= data.size(), "WebM: nieprawidlowy vint");
    uint64_t value = first & (mask - 1);
    for (int i = 1; i < width; ++i) value = value * 256 + data[off + i];
    return {value, static_cast<size_t>(width)};
}

static void children(const Bytes& data, size_t start, size_t end,
                     const std::function<void(const Field&)>& visit) {
    require(start <= end && end <= data.size(), "WebM: zakres poza danymi");
    size_t off = start;
    while (off < end) {
        ReadValue id = readId(data, off);
        ReadValue size = readSize(data, off + id.width);
        size_t dataStart = off + id.width + size.width;
        size_t dataEnd = dataStart + size.value;
        require(dataStart <= dataEnd && dataEnd <= end, "WebM: element poza zakresem");
        visit({static_cast<uint32_t>(id.value), dataStart, dataEnd});
        off = dataEnd;
    }
}

static Packets demuxWebM(const Bytes& data) {
    size_t segmentStart = 0, segmentEnd = 0;
    bool segmentFound = false;
    children(data, 0, data.size(), [&](const Field& field) {
        if (field.id == 0x18538067 && !segmentFound) {
            segmentStart = field.start;
            segmentEnd = field.end;
            segmentFound = true;
        }
    });
    require(segmentFound, "WebM: brak Segment");
    int trackNumber = -1;
    children(data, segmentStart, segmentEnd, [&](const Field& tracks) {
        if (tracks.id != 0x1654ae6b) return;
        children(data, tracks.start, tracks.end, [&](const Field& track) {
            if (track.id != 0xae) return;
            std::string codec;
            int number = -1;
            children(data, track.start, track.end, [&](const Field& field) {
                if (field.id == 0x86) {
                    codec.assign(data.begin() + field.start, data.begin() + field.end);
                } else if (field.id == 0xd7 && field.end > field.start) {
                    number = data[field.end - 1];
                }
            });
            if (codec == "A_OPUS") trackNumber = number;
        });
    });
    require(trackNumber >= 0, "WebM: brak toru A_OPUS");
    Packets packets;
    children(data, segmentStart, segmentEnd, [&](const Field& cluster) {
        if (cluster.id != 0x1f43b675) return;
        children(data, cluster.start, cluster.end, [&](const Field& block) {
            if (block.id != 0xa3) return;
            ReadValue track = readSize(data, block.start);
            size_t header = block.start + track.width;
            require(header + 3 <= block.end, "WebM: obciety SimpleBlock");
            if (static_cast<int>(track.value) != trackNumber) return;
            require((data[header + 2] & 0x06) == 0, "WebM: lace'owanie nieobslugiwane");
            require(header + 3 < block.end, "WebM: pusty pakiet");
            packets.emplace_back(data.begin() + header + 3, data.begin() + block.end);
        });
    });
    require(!packets.empty(), "WebM: brak pakietow A_OPUS");
    return packets;
}

struct Image {
    uint32_t width = 0;
    uint32_t height = 0;
    Bytes rgba;
};

static Image readPng(const std::string& path) {
    png_image image{};
    image.version = PNG_IMAGE_VERSION;
    require(png_image_begin_read_from_file(&image, path.c_str()) != 0,
            "nie mozna odczytac PNG", "INVALID_DATA", 6);
    image.format = PNG_FORMAT_RGBA;
    Image output{image.width, image.height, Bytes(PNG_IMAGE_SIZE(image))};
    require(png_image_finish_read(&image, nullptr, output.rgba.data(), 0, nullptr) != 0,
            "nie mozna zdekodowac PNG", "INVALID_DATA", 6);
    png_image_free(&image);
    return output;
}

static void writePng(const std::string& path, const Image& image) {
    png_image output{};
    output.version = PNG_IMAGE_VERSION;
    output.width = image.width;
    output.height = image.height;
    output.format = PNG_FORMAT_RGBA;
    require(image.rgba.size() == PNG_IMAGE_SIZE(output), "PNG: nieprawidlowy bufor", "INTERNAL", 8);
    std::string temporary = temporaryPath(path);
    try {
        require(png_image_write_to_file(&output, temporary.c_str(), 0,
                                        image.rgba.data(), 0, nullptr) != 0,
                "nie mozna zapisac PNG", "IO", 6);
        png_image_free(&output);
#ifndef _WIN32
        chmod(temporary.c_str(), 0600);
#endif
        commitTemporary(temporary, path);
    } catch (...) {
        png_image_free(&output);
        removeFileNoThrow(temporary);
        throw;
    }
}

static Image decodeWebP(const Bytes& data) {
    int width = 0, height = 0;
    uint8_t* rgba = WebPDecodeRGBA(data.data(), data.size(), &width, &height);
    require(rgba && width > 0 && height > 0, "nie mozna zdekodowac WebP");
    Image image{static_cast<uint32_t>(width), static_cast<uint32_t>(height),
                Bytes(rgba, rgba + static_cast<size_t>(width) * height * 4)};
    WebPFree(rgba);
    return image;
}

static Bytes encodeWebP(const Image& image, float quality) {
    uint8_t* output = nullptr;
    size_t size = WebPEncodeRGBA(image.rgba.data(), image.width, image.height,
                                 image.width * 4, quality, &output);
    require(size > 0 && output, "WebPEncodeRGBA nie powiodlo sie", "INTERNAL", 8);
    Bytes encoded(output, output + size);
    WebPFree(output);
    return encoded;
}

struct JpegError {
    jpeg_error_mgr base;
    jmp_buf jump;
    char message[JMSG_LENGTH_MAX];
};

static void jpegErrorExit(j_common_ptr info) {
    auto* error = reinterpret_cast<JpegError*>(info->err);
    (*info->err->format_message)(info, error->message);
    longjmp(error->jump, 1);
}

static Image decodeJpeg(const Bytes& data) {
    jpeg_decompress_struct info{};
    JpegError error{};
    info.err = jpeg_std_error(&error.base);
    error.base.error_exit = jpegErrorExit;
    uint8_t* volatile rgba = nullptr;
    uint8_t* volatile row = nullptr;
    if (setjmp(error.jump)) {
        jpeg_destroy_decompress(&info);
        free(rgba);
        free(row);
        throw Failure("INVALID_DATA",
                      std::string("nie mozna zdekodowac JPEG: ") + error.message, 6);
    }
    jpeg_create_decompress(&info);
    jpeg_mem_src(&info, const_cast<unsigned char*>(data.data()),
                 static_cast<unsigned long>(data.size()));
    jpeg_read_header(&info, TRUE);
    info.out_color_space = JCS_RGB;
    jpeg_start_decompress(&info);
    require(info.output_components == 3, "JPEG musi dac RGB");
    const size_t width = info.output_width;
    const size_t height = info.output_height;
    rgba = static_cast<uint8_t*>(std::malloc(width * height * 4));
    row = static_cast<uint8_t*>(std::malloc(width * 3));
    require(rgba && row, "brak pamieci dla JPEG", "INTERNAL", 8);
    while (info.output_scanline < info.output_height) {
        JSAMPROW rows[1] = {row};
        jpeg_read_scanlines(&info, rows, 1);
        const size_t y = info.output_scanline - 1;
        for (size_t x = 0; x < width; ++x) {
            const size_t source = x * 3;
            const size_t target = (y * width + x) * 4;
            rgba[target] = row[source];
            rgba[target + 1] = row[source + 1];
            rgba[target + 2] = row[source + 2];
            rgba[target + 3] = 255;
        }
    }
    jpeg_finish_decompress(&info);
    jpeg_destroy_decompress(&info);
    std::free(row);
    row = nullptr;
    try {
        Image image{static_cast<uint32_t>(width), static_cast<uint32_t>(height),
                    Bytes(rgba, rgba + width * height * 4)};
        std::free(rgba);
        return image;
    } catch (...) {
        std::free(rgba);
        throw;
    }
}

static Image decodeAvif(const Bytes& data) {
    avifDecoder* decoder = avifDecoderCreate();
    require(decoder != nullptr, "avifDecoderCreate nie powiodlo sie", "INTERNAL", 8);
    decoder->codecChoice = AVIF_CODEC_CHOICE_DAV1D;
    decoder->maxThreads = 1;
    avifResult result = avifDecoderSetIOMemory(decoder, data.data(), data.size());
    if (result == AVIF_RESULT_OK) result = avifDecoderParse(decoder);
    require(result == AVIF_RESULT_OK, "nie mozna sparsowac AVIF");
    require(decoder->imageCount == 1, "animowany AVIF jest zabroniony", "UNSUPPORTED", 3);
    result = avifDecoderNextImage(decoder);
    if (result != AVIF_RESULT_OK) {
        avifDecoderDestroy(decoder);
        throw Failure("INVALID_DATA", "nie mozna zdekodowac AVIF", 6);
    }
    Image image{decoder->image->width, decoder->image->height,
                Bytes(static_cast<size_t>(decoder->image->width) * decoder->image->height * 4)};
    avifRGBImage rgb;
    avifRGBImageSetDefaults(&rgb, decoder->image);
    rgb.format = AVIF_RGB_FORMAT_RGBA;
    rgb.pixels = image.rgba.data();
    rgb.rowBytes = image.width * 4;
    result = avifImageYUVToRGB(decoder->image, &rgb);
    avifDecoderDestroy(decoder);
    require(result == AVIF_RESULT_OK, "konwersja AVIF RGBA nie powiodla sie");
    return image;
}

static Bytes encodeAvif(const Image& image, int quality) {
    avifImage* encoded = avifImageCreate(image.width, image.height, 8, AVIF_PIXEL_FORMAT_YUV420);
    require(encoded != nullptr, "avifImageCreate nie powiodlo sie", "INTERNAL", 8);
    avifRGBImage rgb;
    avifRGBImageSetDefaults(&rgb, encoded);
    rgb.format = AVIF_RGB_FORMAT_RGBA;
    rgb.pixels = const_cast<uint8_t*>(image.rgba.data());
    rgb.rowBytes = image.width * 4;
    avifResult result = avifImageRGBToYUV(encoded, &rgb);
    if (result != AVIF_RESULT_OK) {
        avifImageDestroy(encoded);
        throw Failure("INVALID_DATA", "konwersja RGBA AVIF nie powiodla sie", 6);
    }
    avifEncoder* encoder = avifEncoderCreate();
    require(encoder != nullptr, "avifEncoderCreate nie powiodlo sie", "INTERNAL", 8);
    encoder->codecChoice = AVIF_CODEC_CHOICE_AOM;
    int quantizer = 63 - static_cast<int>(std::lround(quality * 63.0 / 100.0));
    encoder->minQuantizer = quantizer;
    encoder->maxQuantizer = quantizer;
    encoder->minQuantizerAlpha = quantizer;
    encoder->maxQuantizerAlpha = quantizer;
    encoder->speed = 6;
    encoder->maxThreads = 1;
    result = avifEncoderAddImage(encoder, encoded, 1, AVIF_ADD_IMAGE_FLAG_SINGLE);
    avifRWData raw = AVIF_DATA_EMPTY;
    if (result == AVIF_RESULT_OK) result = avifEncoderFinish(encoder, &raw);
    if (result != AVIF_RESULT_OK) {
        avifRWDataFree(&raw);
        avifEncoderDestroy(encoder);
        avifImageDestroy(encoded);
        throw Failure("INTERNAL", "kodowanie AVIF nie powiodlo sie", 8);
    }
    Bytes output(raw.data, raw.data + raw.size);
    avifRWDataFree(&raw);
    avifEncoderDestroy(encoder);
    avifImageDestroy(encoded);
    return output;
}

static Image decodeImage(const std::string& path) {
    Bytes data = readFile(path);
    require(data.size() >= 12, "obraz za krotki");
    static const uint8_t pngMagic[] = {0x89,'P','N','G',0x0d,0x0a,0x1a,0x0a};
    if (std::equal(std::begin(pngMagic), std::end(pngMagic), data.begin())) return readPng(path);
    if (std::equal(data.begin(), data.begin() + 4, reinterpret_cast<const uint8_t*>("RIFF")) &&
        std::equal(data.begin() + 8, data.begin() + 12, reinterpret_cast<const uint8_t*>("WEBP"))) {
        return decodeWebP(data);
    }
    if (std::equal(data.begin() + 4, data.begin() + 8, reinterpret_cast<const uint8_t*>("ftyp"))) {
        return decodeAvif(data);
    }
    if (data.size() >= 3 && data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff) {
        return decodeJpeg(data);
    }
    throw Failure("UNSUPPORTED", "nieobslugiwany format obrazu", 3);
}

static void normalizeImage(Image& image, bool gray, uint32_t maxDim) {
    require(maxDim > 0, "max-dim musi byc dodatni", "ARGUMENT", 2);
    if (gray) {
        for (size_t i = 0; i < image.rgba.size(); i += 4) {
            uint8_t y = static_cast<uint8_t>((54 * image.rgba[i] +
                        183 * image.rgba[i + 1] + 19 * image.rgba[i + 2]) >> 8);
            image.rgba[i] = image.rgba[i + 1] = image.rgba[i + 2] = y;
        }
    }
    uint32_t largest = std::max(image.width, image.height);
    if (largest <= maxDim) return;
    uint32_t width = std::max(1u, static_cast<uint32_t>(
        static_cast<uint64_t>(image.width) * maxDim / largest));
    uint32_t height = std::max(1u, static_cast<uint32_t>(
        static_cast<uint64_t>(image.height) * maxDim / largest));
    Bytes resized(static_cast<size_t>(width) * height * 4);
    for (uint32_t y = 0; y < height; ++y) {
        for (uint32_t x = 0; x < width; ++x) {
            uint32_t sx = static_cast<uint64_t>(x) * image.width / width;
            uint32_t sy = static_cast<uint64_t>(y) * image.height / height;
            size_t src = (static_cast<size_t>(sy) * image.width + sx) * 4;
            size_t dst = (static_cast<size_t>(y) * width + x) * 4;
            std::copy_n(image.rgba.begin() + src, 4, resized.begin() + dst);
        }
    }
    image.width = width;
    image.height = height;
    image.rgba = std::move(resized);
}

struct Arguments {
    std::vector<std::string> positional;
    std::map<std::string, std::string> options;
};

static Arguments parseArguments(int argc, char** argv) {
    Arguments parsed;
    for (int i = 1; i < argc; ++i) {
        std::string value = argv[i];
        if (value.rfind("--", 0) == 0) {
            require(!parsed.options.count(value), "powtorzona opcja " + value,
                    "ARGUMENT", 2);
            if (value == "--ptt" || value == "--watch-focus") {
                parsed.options[value] = "true";
            } else {
                require(i + 1 < argc, "brak wartosci opcji " + value, "ARGUMENT", 2);
                std::string optionValue = argv[++i];
                require(optionValue.rfind("--", 0) != 0,
                        "brak wartosci opcji " + value, "ARGUMENT", 2);
                parsed.options[value] = optionValue;
            }
        } else {
            parsed.positional.push_back(value);
        }
    }
    return parsed;
}

static std::string required(const Arguments& args, const std::string& name) {
    auto found = args.options.find(name);
    require(found != args.options.end() && !found->second.empty(),
            "brak opcji " + name, "ARGUMENT", 2);
    return found->second;
}

static double number(const Arguments& args, const std::string& name) {
    std::string value = required(args, name);
    size_t used = 0;
    double result;
    try { result = std::stod(value, &used); }
    catch (...) { throw Failure("ARGUMENT", "nieprawidlowa liczba " + name, 2); }
    require(used == value.size() && std::isfinite(result),
            "nieprawidlowa liczba " + name, "ARGUMENT", 2);
    return result;
}

// Deklaracja wprzodu: production_playback.h uzywa decodeAudio (definicja nizej,
// po sekcji resamplingu FIR).
static Pcm decodeAudio(const std::string& path, uint32_t rate);

#include "platform_adapters.h"
#include "production_record.h"
#include "production_playback.h"
#include "gui_server.h"

static bool clipboardAvailable();

static void probe() {
#if defined(_WIN32)
    std::string os = "windows";
#elif defined(__APPLE__)
    std::string os = "macos";
#else
    std::string os = "linux";
#endif
#if defined(__x86_64__) || defined(_M_X64)
    std::string arch = "x86_64";
#elif defined(__aarch64__) || defined(_M_ARM64)
    std::string arch = "arm64";
#else
    std::string arch = "unknown";
#endif
    bool input = platformInputAvailable();
    auto boolean = [](bool value) { return value ? "true" : "false"; };
    std::string data = std::string("{\"os\":\"") + os + "\",\"arch\":\"" + arch +
        "\",\"helper\":\"f3\",\"dependencies\":{\"codec2\":\"" + ARKSZEPT_CODEC2_VERSION +
        "\",\"miniaudio\":\"0.11.23\",\"opus\":\"" + opus_get_version_string() +
        "\",\"libavif\":\"" + avifVersion() + "\"}," +
        "\"capabilities\":{\"captureApi\":true,\"codec2\":true,\"opus\":true,"
        "\"webm\":true,\"diet\":true,\"webp\":true,\"avif\":true,"
        "\"audioDecode\":true,\"playback\":true,\"clipboard\":" + boolean(clipboardAvailable()) +
        ",\"ptt\":" + boolean(input) + ",\"focus\":" + boolean(input) + "}}";
    success("probe", data);
}

// ---------------------------------------------------------------------------
// Resampling FIR windowed-sinc 1:1 z norma (dg 4.0.25 vos.js resampleTo8k /
// resampleTo48k, fala 2). Rdzen: windowed-sinc low-pass + Blackman, suma
// znormalizowana do 1 (jednostkowe DC). Konwersja int16 -> float = /32768
// (tak jak miniaudio/AudioWorklet normy), wyjscie round(clamp * 32767).
// ---------------------------------------------------------------------------
static const int FIR_M = 16;
static const double FIR_CUTOFF_HZ = 3600.0;

static const std::vector<double>& firKernelFor(uint32_t fromRate,
                                               double cutoffHz,
                                               int halfM) {
    static std::mutex mutex;
    static std::map<std::string, std::vector<double>> cache;
    std::string key = std::to_string(fromRate) + ":" + std::to_string(cutoffHz) +
                      ":" + std::to_string(halfM);
    std::lock_guard<std::mutex> lock(mutex);
    auto found = cache.find(key);
    if (found != cache.end()) return found->second;
    double normCut = cutoffHz / static_cast<double>(fromRate);
    std::vector<double> kernel(2 * halfM + 1);
    double sum = 0.0;
    for (int i = 0; i <= 2 * halfM; ++i) {
        int t = i - halfM;
        double win = 0.42 + 0.5 * std::cos(M_PI * t / halfM) +
                     0.08 * std::cos(2.0 * M_PI * t / halfM);
        double s = t == 0 ? 2.0 * normCut
                          : std::sin(2.0 * M_PI * normCut * t) / (M_PI * t);
        kernel[i] = s * win;
        sum += kernel[i];
    }
    for (int i = 0; i <= 2 * halfM; ++i) kernel[i] /= sum;
    return cache.emplace(key, std::move(kernel)).first->second;
}

// Konwolucja z frakcyjnym przesunieciem fazowym (lerp miedzy k[t-1] a k[t],
// deterministyczny blad fazy << 1 probki wejscia) — identyczna petla jak
// w normie. Probki brzegowe klonowane (clamp), jak w vos.js.
static int16_t firSample(const std::vector<double>& kernel, int halfM,
                         const int16_t* samples, size_t length,
                         uint64_t positionTimesNum, uint64_t positionDen) {
    uint64_t posScaled = positionTimesNum / positionDen;
    double frac = static_cast<double>(positionTimesNum % positionDen) /
                  static_cast<double>(positionDen);
    size_t base = static_cast<size_t>(posScaled);
    double acc = 0.0;
    for (int t = 0; t <= 2 * halfM; ++t) {
        const double k0 = kernel[t - 1 < 0 ? 0 : t - 1];
        const double k1 = kernel[t];
        double w = k0 * frac + k1 * (1.0 - frac);
        int64_t idx = static_cast<int64_t>(base) + t - halfM;
        double sample = idx < 0 ? samples[0]
                        : idx >= static_cast<int64_t>(length) ? samples[length - 1]
                        : static_cast<double>(samples[idx]);
        acc += w * sample;
    }
    acc /= 32768.0;
    if (acc > 1.0) acc = 1.0;
    if (acc < -1.0) acc = -1.0;
    return static_cast<int16_t>(std::lround(acc * 32767.0));
}

static Pcm resamplePcm(const Pcm& source, uint32_t targetRate) {
    require(source.rate > 0 && !source.samples.empty(), "puste audio");
    if (source.rate == targetRate) return source;
    Pcm output;
    output.rate = targetRate;
    const size_t length = source.samples.size();
    if (targetRate == 8000 && source.rate <= 8000) {
        // up-sampling liniowy (brak obrazow do tloczenia) — 1:1 z norma
        double ratio = static_cast<double>(source.rate) / 8000.0;
        size_t frames = static_cast<size_t>(length / ratio);
        require(frames > 0, "audio krotsze niz ramka wyjscia");
        output.samples.resize(frames);
        for (size_t i = 0; i < frames; ++i) {
            double position = static_cast<double>(i) * ratio;
            size_t left = std::min(static_cast<size_t>(position), length - 1);
            size_t right = std::min(left + 1, length - 1);
            double fraction = position - left;
            double v = (source.samples[left] * (1.0 - fraction) +
                        source.samples[right] * fraction) / 32768.0;
            output.samples[i] = static_cast<int16_t>(std::lround(v * 32767.0));
        }
        return output;
    }
    // windowed-sinc: do 8 kHz cutoff 3,6 kHz / FIR_M; do 48 kHz cutoff
    // 90% Nyquista strony wejscia, przy upsamplingu FIR_M skalowane w gore.
    double cutoff;
    int halfM;
    if (targetRate == 8000) {
        require(source.rate > 8000, "nieobsługiwany kierunek resamplingu");
        cutoff = FIR_CUTOFF_HZ;
        halfM = FIR_M;
    } else if (targetRate == 48000) {
        double lowSide = std::min<uint32_t>(source.rate, 48000);
        cutoff = (lowSide / 2.0) * 0.9;
        halfM = source.rate < 48000
                    ? std::min(128, std::max(FIR_M,
                          static_cast<int>(std::ceil(
                              static_cast<double>(FIR_M) * 48000 / source.rate))))
                    : FIR_M;
    } else {
        throw Failure("UNSUPPORTED", "nieobslugiwane probkowanie wyjscia", 3);
    }
    const std::vector<double>& kernel = firKernelFor(source.rate, cutoff, halfM);
    size_t frames = static_cast<size_t>(
        static_cast<uint64_t>(length) * targetRate / source.rate);
    require(frames > 0, "audio krotsze niz ramka wyjscia");
    output.samples.resize(frames);
    for (size_t i = 0; i < frames; ++i) {
        output.samples[i] = firSample(kernel, halfM, source.samples.data(),
                                      length,
                                      static_cast<uint64_t>(i) * source.rate,
                                      targetRate);
    }
    return output;
}

static Pcm decodeAudio(const std::string& path, uint32_t rate) {
    return resamplePcm(decodeAudioNative(path), rate);
}

static void sourceAudioInfo(const std::string& path, uint32_t& rate, uint32_t& channels) {
    ma_decoder_config config = ma_decoder_config_init(ma_format_s16, 0, 0);
    ma_decoder decoder;
    ma_result status = ma_decoder_init_file(path.c_str(), &config, &decoder);
    require(status == MA_SUCCESS, "nie mozna zdekodowac audio", "INVALID_DATA", 6);
    ma_format format;
    ma_uint32 sourceChannels = 0;
    ma_uint32 sourceRate = 0;
    status = ma_decoder_get_data_format(&decoder, &format, &sourceChannels, &sourceRate, nullptr, 0);
    ma_decoder_uninit(&decoder);
    require(status == MA_SUCCESS && sourceChannels > 0 && sourceRate > 0,
            "nie mozna odczytac formatu audio", "INVALID_DATA", 6);
    rate = sourceRate;
    channels = sourceChannels;
}

static std::string outputData(const std::string& output, const std::string& prefix = "") {
    std::string data = prefix;
    if (!data.empty()) data += ",";
    return "{" + data + "\"output\":\"" + jsonEscape(output) +
           "\",\"outputSha256\":\"" + sha256(readFile(output)) + "\"}";
}

#include "platform_clipboard.h"

static void audioCommand(const Arguments& args) {
    require(args.positional.size() == 2, "audio encode|decode|play|stop", "ARGUMENT", 2);
    std::string action = args.positional[1];
    if (action == "play") { audioPlay(args); return; }
    if (action == "stop") { audioStop(args); return; }
    std::string input = required(args, "--input");
    std::string output = required(args, "--output");
#ifdef ARKSZEPT_TEST_HOOKS
    if (action == "resample") {
        uint32_t rate = static_cast<uint32_t>(number(args, "--sample-rate"));
        require(rate == 8000 || rate == 48000,
                "resample testowy: --sample-rate 8000|48000", "ARGUMENT", 2);
        writeWav(output, rate,
                 resamplePcm(decodeAudioNative(input), rate).samples);
        success("audio resample", outputData(output));
        return;
    }
#endif
    if (action == "encode") {
        std::string codec = required(args, "--codec");
        if (codec.rfind("c2-", 0) == 0) {
            writeFile(output, codec2Encode(codec, decodeAudio(input, 8000)));
        } else if (codec == "opus") {
            std::string container = required(args, "--container");
            // fala 2 (dieta): CBR z bitrate tieru z planu diety; domyslnie
            // 6000 VBR (stara sciezka, N >= 4 / brak diety).
            int bitrateBps = 6000;
            bool vbr = true;
            if (args.options.count("--bitrate")) {
                bitrateBps = static_cast<int>(number(args, "--bitrate"));
                require(bitrateBps >= 500 && bitrateBps <= 512000,
                        "bitrate Opus poza zakresem", "ARGUMENT", 2);
                vbr = false; // jawny bitrate = tor diety CBR (jak w normie)
            }
            if (args.options.count("--vbr")) vbr = number(args, "--vbr") != 0;
            Packets packets = opusEncode(decodeAudio(input, 48000), bitrateBps, vbr);
            if (container == "diet") writeFile(output, packDiet(packets));
            else if (container == "webm") writeFile(output, muxWebM(packets));
            else throw Failure("UNSUPPORTED", "nieobslugiwany kontener Opus", 3);
        } else {
            throw Failure("UNSUPPORTED", "nieobslugiwany kodek", 3);
        }
        success("audio encode", outputData(output));
        return;
    }
    if (action == "decode") {
        if (!args.options.count("--codec")) {
            uint32_t rate = static_cast<uint32_t>(number(args, "--sample-rate"));
            uint32_t channels = static_cast<uint32_t>(number(args, "--channels"));
            require(rate == 8000 && channels == 1,
                    "produkcyjny decode wymaga mono 8 kHz", "ARGUMENT", 2);
            Bytes signature = readFile(input);
            require(!signature.empty(), "puste audio");
            bool webm = signature.size() >= 4 && signature[0] == 0x1a &&
                        signature[1] == 0x45 && signature[2] == 0xdf && signature[3] == 0xa3;
            Pcm pcm;
            uint32_t sourceRate = 48000;
            uint32_t sourceChannels = 1;
            if (webm) {
                pcm = resamplePcm(opusDecode(demuxWebM(signature)), rate);
            } else {
                sourceAudioInfo(input, sourceRate, sourceChannels);
                pcm = decodeAudio(input, rate);
            }
            writeWav(output, pcm.rate, pcm.samples);
            uint64_t duration = static_cast<uint64_t>(pcm.samples.size()) * 1000 / pcm.rate;
            std::string prefix = "\"sourceSampleRate\":" + std::to_string(sourceRate) +
                ",\"sourceChannels\":" + std::to_string(sourceChannels) +
                ",\"sampleRate\":" + std::to_string(rate) +
                ",\"channels\":1,\"sourceDurationMs\":" + std::to_string(duration) +
                ",\"outputDurationMs\":" + std::to_string(duration);
            success("audio decode", outputData(output, prefix));
            return;
        }
        std::string codec = required(args, "--codec");
        if (codec.rfind("c2-", 0) == 0) {
            Pcm pcm = codec2Decode(codec, readFile(input));
            writeWav(output, pcm.rate, pcm.samples);
        } else if (codec == "opus") {
            std::string container = required(args, "--container");
            Bytes data = readFile(input);
            Packets packets;
            if (container == "diet") packets = unpackDiet(data);
            else if (container == "webm") packets = demuxWebM(data);
            else throw Failure("UNSUPPORTED", "nieobslugiwany kontener Opus", 3);
            Pcm pcm = opusDecode(packets);
            writeWav(output, pcm.rate, pcm.samples);
        } else {
            throw Failure("UNSUPPORTED", "nieobslugiwany kodek", 3);
        }
        success("audio decode", outputData(output));
        return;
    }
    throw Failure("ARGUMENT", "nieznana operacja audio", 2);
}

static void imageCommand(const Arguments& args) {
    require(args.positional.size() == 2, "image encode|decode", "ARGUMENT", 2);
    std::string action = args.positional[1];
    std::string input = required(args, "--input");
    std::string output = required(args, "--output");
    if (action == "decode") {
        Image image = decodeImage(input);
        writePng(output, image);
        success("image decode", outputData(output,
                "\"width\":" + std::to_string(image.width) +
                ",\"height\":" + std::to_string(image.height)));
        return;
    }
    if (action == "encode") {
        Image image = decodeImage(input);
        std::string format = required(args, "--format");
        std::string grayValue = required(args, "--gray");
        require(grayValue == "true" || grayValue == "false",
                "gray musi byc true albo false", "ARGUMENT", 2);
        bool gray = grayValue == "true";
        double rawMaxDim = number(args, "--max-dim");
        require(rawMaxDim >= 1 && rawMaxDim <= 16384 && std::floor(rawMaxDim) == rawMaxDim,
                "max-dim musi byc liczba calkowita 1..16384", "ARGUMENT", 2);
        uint32_t maxDim = static_cast<uint32_t>(rawMaxDim);
        double quality = number(args, "--quality");
        require(quality >= 0 && quality <= 100, "quality poza zakresem", "ARGUMENT", 2);
        normalizeImage(image, gray, maxDim);
        if (format == "webp") writeFile(output, encodeWebP(image, quality));
        else if (format == "avif") writeFile(output, encodeAvif(image, quality));
        else throw Failure("UNSUPPORTED", "nieobslugiwany format obrazu", 3);
        success("image encode", outputData(output,
                "\"width\":" + std::to_string(image.width) +
                ",\"height\":" + std::to_string(image.height)));
        return;
    }
    throw Failure("ARGUMENT", "nieznana operacja image", 2);
}

int main(int argc, char** argv) {
#ifdef _WIN32
    char module[32768];
    DWORD length = GetModuleFileNameA(nullptr, module, sizeof(module));
    executablePath = length ? std::string(module, length) : std::filesystem::absolute(argv[0]).string();
#else
    char module[4096];
    ssize_t length = readlink("/proc/self/exe", module, sizeof(module) - 1);
    if (length > 0) executablePath.assign(module, static_cast<size_t>(length));
    else executablePath = std::filesystem::absolute(argv[0]).string();
#endif
    try {
        Arguments args = parseArguments(argc, argv);
        auto result = args.options.find("--result");
        if (result != args.options.end()) resultPath = result->second;
        require(!args.positional.empty(), "brak operacji", "ARGUMENT", 2);
        const std::string& command = args.positional[0];
        if (command == "probe") probe();
        else if (command == "record") recordCommand(args);
        else if (command == "synthesize") {
            synthesize(required(args, "--output"), number(args, "--seconds"),
                       static_cast<uint32_t>(number(args, "--sample-rate")));
            success("synthesize");
        } else if (command == "capture") {
            capture(required(args, "--output"), number(args, "--seconds"));
            success("capture");
        } else if (command == "audio") audioCommand(args);
        else if (command == "image") imageCommand(args);
        else if (command == "clipboard") clipboardCommand(args);
        else if (command == "gui") guiCommand(args, argc, argv);
        else throw Failure("UNSUPPORTED", "nieznana operacja", 3);
        return 0;
    } catch (const Failure& error) {
        failureResult(error);
        return error.status;
    } catch (const std::exception& error) {
        Failure internal("INTERNAL", error.what(), 8);
        failureResult(internal);
        return 8;
    }
}
