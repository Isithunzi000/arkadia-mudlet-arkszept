// Natywny schowek binarny. Tekst nigdy nie jest awaryjnie traktowany jako media.
#ifdef _WIN32
#include <shellapi.h>
#endif

static Bytes encodePngMemory(const Image& image) {
    png_image png{};
    png.version = PNG_IMAGE_VERSION;
    png.width = image.width;
    png.height = image.height;
    png.format = PNG_FORMAT_RGBA;
    png_alloc_size_t size = 0;
    require(png_image_write_to_memory(&png, nullptr, &size, 0,
                                      image.rgba.data(), 0, nullptr) && size > 0,
            "nie mozna zakodowac PNG", "INTERNAL", 8);
    Bytes output(size);
    require(png_image_write_to_memory(&png, output.data(), &size, 0,
                                      image.rgba.data(), 0, nullptr),
            "nie mozna zakodowac PNG", "INTERNAL", 8);
    output.resize(size);
    return output;
}

static Image decodeDib(const uint8_t* data, size_t size) {
    require(size >= 40, "DIB jest za krotki");
    auto u16 = [&](size_t at) { return static_cast<uint16_t>(data[at] | (data[at+1] << 8)); };
    auto u32 = [&](size_t at) {
        return static_cast<uint32_t>(data[at]) | (static_cast<uint32_t>(data[at+1]) << 8) |
               (static_cast<uint32_t>(data[at+2]) << 16) | (static_cast<uint32_t>(data[at+3]) << 24);
    };
    uint32_t header = u32(0);
    require(header >= 40 && size >= header, "nieobslugiwany naglowek DIB", "UNSUPPORTED", 3);
    int32_t width = static_cast<int32_t>(u32(4));
    int32_t signedHeight = static_cast<int32_t>(u32(8));
    uint16_t bits = u16(14);
    uint32_t compression = u32(16);
    require(width > 0 && signedHeight != 0 && (bits == 24 || bits == 32) &&
            (compression == 0 || compression == 3),
            "nieobslugiwany bitmapowy schowek", "UNSUPPORTED", 3);
    int32_t height = signedHeight < 0 ? -signedHeight : signedHeight;
    require(width <= 16384 && height <= 16384, "bitmapa przekracza limit", "INVALID_DATA", 6);
    size_t stride = ((static_cast<size_t>(width) * bits + 31) / 32) * 4;
    size_t offset = header;
    if (compression == 3 && header == 40) offset += 12;
    require(offset <= size && stride * static_cast<size_t>(height) <= size - offset,
            "niepelne dane bitmapy");
    Image image;
    image.width = static_cast<uint32_t>(width);
    image.height = static_cast<uint32_t>(height);
    image.rgba.resize(static_cast<size_t>(width) * height * 4);
    for (int32_t y = 0; y < height; ++y) {
        int32_t sourceY = signedHeight > 0 ? height - 1 - y : y;
        const uint8_t* row = data + offset + stride * sourceY;
        for (int32_t x = 0; x < width; ++x) {
            const uint8_t* pixel = row + x * (bits / 8);
            size_t out = (static_cast<size_t>(y) * width + x) * 4;
            image.rgba[out] = pixel[2];
            image.rgba[out+1] = pixel[1];
            image.rgba[out+2] = pixel[0];
            image.rgba[out+3] = 255;
        }
    }
    return image;
}

static Bytes decodeBmpClipboard(const Bytes& bytes) {
    require(bytes.size() >= 54 && bytes[0] == 'B' && bytes[1] == 'M', "nieprawidlowy BMP");
    uint32_t offset = static_cast<uint32_t>(bytes[10]) |
        (static_cast<uint32_t>(bytes[11]) << 8) |
        (static_cast<uint32_t>(bytes[12]) << 16) |
        (static_cast<uint32_t>(bytes[13]) << 24);
    require(offset >= 54 && offset < bytes.size(), "nieprawidlowe przesuniecie BMP");
    return encodePngMemory(decodeDib(bytes.data() + 14, bytes.size() - 14));
}

static bool mediaExtension(const std::string& path, const std::string& kind) {
    std::string extension = lowerAscii(std::filesystem::path(path).extension().string());
    static const std::vector<std::string> audio = {".wav", ".mp3", ".flac", ".ogg", ".webm"};
    static const std::vector<std::string> image = {".png", ".webp", ".avif", ".bmp"};
    const auto& allowed = kind == "audio" ? audio : image;
    return std::find(allowed.begin(), allowed.end(), extension) != allowed.end();
}

static Bytes clipboardFile(const std::string& uri, const std::string& kind) {
    require(uri.rfind("file://", 0) == 0, "referencja schowka nie jest plikiem", "UNSUPPORTED", 3);
    std::string path = uri.substr(7);
#ifdef _WIN32
    if (path.size() > 3 && path[0] == '/' && path[2] == ':') path.erase(path.begin());
#else
    size_t hostEnd = path.find('/');
    require(hostEnd != std::string::npos, "nieprawidlowa referencja pliku", "UNSUPPORTED", 3);
    path = path.substr(hostEnd);
#endif
    std::string decoded;
    for (size_t i = 0; i < path.size(); ++i) {
        if (path[i] == '%' && i + 2 < path.size()) {
            auto hex = [](char c) -> int {
                if (c >= '0' && c <= '9') return c - '0';
                if (c >= 'a' && c <= 'f') return c - 'a' + 10;
                if (c >= 'A' && c <= 'F') return c - 'A' + 10;
                return -1;
            };
            int high = hex(path[i+1]), low = hex(path[i+2]);
            require(high >= 0 && low >= 0, "nieprawidlowe kodowanie URI", "INVALID_DATA", 6);
            decoded += static_cast<char>((high << 4) | low);
            i += 2;
        } else decoded += path[i];
    }
    require(mediaExtension(decoded, kind), "plik schowka ma nieobslugiwany format", "UNSUPPORTED", 3);
    Bytes bytes = readFile(decoded);
    if (kind == "image" && lowerAscii(std::filesystem::path(decoded).extension().string()) == ".bmp") {
        return decodeBmpClipboard(bytes);
    }
    return bytes;
}

#ifdef __APPLE__
std::vector<uint8_t> arkszeptClipboardMacOS(const std::string& kind);
#endif

static Bytes nativeClipboard(const std::string& kind);

#ifdef __linux__
struct XClipboard {
    Display* display = nullptr;
    Window window = 0;
    Atom clipboard = 0;
    Atom property = 0;
    XClipboard() {
        display = XOpenDisplay(nullptr);
        require(display, "schowek X11 jest niedostepny", "UNSUPPORTED", 3);
        clipboard = XInternAtom(display, "CLIPBOARD", False);
        property = XInternAtom(display, "ARKSZEPT_CLIPBOARD", False);
        window = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0);
        require(window, "nie mozna utworzyc okna schowka", "INTERNAL", 8);
    }
    ~XClipboard() {
        if (window) XDestroyWindow(display, window);
        if (display) XCloseDisplay(display);
    }
};

static Bytes xClipboardConvert(XClipboard& x, Atom target) {
    XDeleteProperty(x.display, x.window, x.property);
    XConvertSelection(x.display, x.clipboard, target, x.property, x.window, CurrentTime);
    XFlush(x.display);
    int64_t deadline = platformMonotonicMs() + 2000;
    while (platformMonotonicMs() < deadline) {
        while (XPending(x.display)) {
            XEvent event;
            XNextEvent(x.display, &event);
            if (event.type != SelectionNotify || event.xselection.requestor != x.window) continue;
            require(event.xselection.property == x.property,
                    "brak danych w schowku", "UNSUPPORTED", 3);
            Atom type = 0;
            int format = 0;
            unsigned long count = 0, remaining = 0;
            unsigned char* value = nullptr;
            int status = XGetWindowProperty(x.display, x.window, x.property, 0, 16 * 1024 * 1024,
                                            True, AnyPropertyType, &type, &format, &count,
                                            &remaining, &value);
            require(status == Success && remaining == 0 && (format == 8 || format == 32),
                    "nieobslugiwana odpowiedz schowka", "UNSUPPORTED", 3);
            size_t bytes = count * (format == 32 ? sizeof(long) : 1);
            Bytes output(value, value + bytes);
            if (value) XFree(value);
            return output;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    }
    throw Failure("TIMEOUT", "timeout odpowiedzi schowka", 5);
}

static Bytes linuxClipboard(const std::string& kind) {
    XClipboard x;
    require(XGetSelectionOwner(x.display, x.clipboard) != None,
            "schowek jest pusty", "UNSUPPORTED", 3);
    Bytes rawTargets = xClipboardConvert(x, XInternAtom(x.display, "TARGETS", False));
    require(rawTargets.size() % sizeof(Atom) == 0, "nieprawidlowe TARGETS schowka");
    std::vector<Atom> targets(rawTargets.size() / sizeof(Atom));
    std::memcpy(targets.data(), rawTargets.data(), rawTargets.size());
    std::vector<std::string> names = kind == "image" ?
        std::vector<std::string>{"image/png", "image/webp", "image/avif", "image/bmp"} :
        std::vector<std::string>{"audio/wav", "audio/x-wav", "audio/mpeg", "audio/flac",
                                 "audio/ogg", "audio/webm", "application/ogg"};
    for (const std::string& name : names) {
        Atom wanted = XInternAtom(x.display, name.c_str(), False);
        if (std::find(targets.begin(), targets.end(), wanted) != targets.end()) {
            Bytes bytes = xClipboardConvert(x, wanted);
            require(!bytes.empty(), "puste dane schowka");
            return name == "image/bmp" ? decodeBmpClipboard(bytes) : bytes;
        }
    }
    Atom uriList = XInternAtom(x.display, "text/uri-list", False);
    if (std::find(targets.begin(), targets.end(), uriList) != targets.end()) {
        Bytes bytes = xClipboardConvert(x, uriList);
        std::string text(bytes.begin(), bytes.end());
        size_t end = text.find_first_of("\r\n");
        if (end != std::string::npos) text.resize(end);
        return clipboardFile(text, kind);
    }
    throw Failure("UNSUPPORTED", "schowek nie ma zadanego formatu binarnego", 3);
}
#endif

#ifdef _WIN32
static Bytes windowsGlobal(HGLOBAL global) {
    SIZE_T size = GlobalSize(global);
    void* raw = GlobalLock(global);
    require(raw && size, "nie mozna odczytac schowka", "DEVICE", 4);
    Bytes output(static_cast<uint8_t*>(raw), static_cast<uint8_t*>(raw) + size);
    GlobalUnlock(global);
    return output;
}

static Bytes windowsClipboard(const std::string& kind) {
    require(OpenClipboard(nullptr), "schowek jest zajety", "BUSY", 7);
    try {
        Bytes output;
        if (kind == "audio" && IsClipboardFormatAvailable(CF_WAVE)) {
            output = windowsGlobal(GetClipboardData(CF_WAVE));
        } else if (kind == "image" &&
                   (IsClipboardFormatAvailable(CF_DIBV5) || IsClipboardFormatAvailable(CF_DIB))) {
            UINT format = IsClipboardFormatAvailable(CF_DIBV5) ? CF_DIBV5 : CF_DIB;
            Bytes dib = windowsGlobal(GetClipboardData(format));
            output = encodePngMemory(decodeDib(dib.data(), dib.size()));
        } else if (IsClipboardFormatAvailable(CF_HDROP)) {
            HDROP drop = static_cast<HDROP>(GetClipboardData(CF_HDROP));
            require(drop, "brak referencji pliku schowka", "UNSUPPORTED", 3);
            UINT count = DragQueryFileA(drop, 0, nullptr, 0);
            require(count, "pusta referencja pliku schowka", "UNSUPPORTED", 3);
            std::string path(count + 1, 0);
            DragQueryFileA(drop, 0, path.data(), count + 1);
            path.resize(count);
            require(mediaExtension(path, kind), "plik schowka ma nieobslugiwany format", "UNSUPPORTED", 3);
            output = readFile(path);
            if (kind == "image" && lowerAscii(std::filesystem::path(path).extension().string()) == ".bmp") {
                output = decodeBmpClipboard(output);
            }
        } else {
            CloseClipboard();
            throw Failure("UNSUPPORTED", "schowek nie ma zadanego formatu binarnego", 3);
        }
        CloseClipboard();
        return output;
    } catch (...) {
        CloseClipboard();
        throw;
    }
}
#endif

static Bytes nativeClipboard(const std::string& kind) {
#ifdef ARKSZEPT_TEST_HOOKS
    const char* variable = kind == "audio" ? "ARKSZEPT_TEST_CLIPBOARD_AUDIO" :
                                             "ARKSZEPT_TEST_CLIPBOARD_IMAGE";
    const char* path = std::getenv(variable);
    if (path && *path) return readFile(path);
#endif
#ifdef __linux__
    return linuxClipboard(kind);
#elif defined(_WIN32)
    return windowsClipboard(kind);
#elif defined(__APPLE__)
    Bytes output = arkszeptClipboardMacOS(kind);
    require(!output.empty(), "schowek nie ma zadanego formatu binarnego", "UNSUPPORTED", 3);
    return output;
#else
    throw Failure("UNSUPPORTED", "schowek nie jest wspierany", 3);
#endif
}

static bool clipboardAvailable() {
#if defined(_WIN32) || defined(__APPLE__)
    return true;
#elif defined(__linux__)
    Display* display = XOpenDisplay(nullptr);
    if (!display) return false;
    XCloseDisplay(display);
    return true;
#else
    return false;
#endif
}

static void clipboardCommand(const Arguments& args) {
    require(args.positional.size() == 2 && args.positional[1] == "read",
            "clipboard read", "ARGUMENT", 2);
    std::string kind = required(args, "--kind");
    require(kind == "audio" || kind == "image",
            "schowek tekstowy nie jest zrodlem binariow", "UNSUPPORTED", 3);
    std::string output = required(args, "--output");
    Bytes bytes = nativeClipboard(kind);
    require(!bytes.empty(), "puste dane schowka");
    writeFile(output, bytes);
    success("clipboard.read", outputData(output));
}
