// Fizyczny PTT i fokus; zadne zdarzenie Lua nie jest jedynym sygnalem stop.
#ifdef __linux__
#include <X11/Xlib.h>
#include <X11/keysym.h>
#endif
#ifdef __APPLE__
#include <ApplicationServices/ApplicationServices.h>
#endif

static int64_t platformMonotonicMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct KeyBinding {
    std::string mainKey;
    bool control = false;
    bool shift = false;
    bool alt = false;
    bool meta = false;
};

static std::string lowerAscii(std::string value) {
    for (char& c : value) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return value;
}

static KeyBinding parseBinding(const std::string& raw) {
    require(!raw.empty() && raw.size() <= 128, "nieprawidlowy bind PTT", "ARGUMENT", 2);
    KeyBinding binding;
    size_t start = 0;
    while (start <= raw.size()) {
        size_t plus = raw.find('+', start);
        std::string token = lowerAscii(raw.substr(start, plus == std::string::npos ?
                                                  std::string::npos : plus - start));
        require(!token.empty(), "pusty skladnik binda", "ARGUMENT", 2);
        if (token == "ctrl" || token == "control") binding.control = true;
        else if (token == "shift") binding.shift = true;
        else if (token == "alt") binding.alt = true;
        else if (token == "meta" || token == "win" || token == "cmd" || token == "command") binding.meta = true;
        else {
            require(binding.mainKey.empty(), "bind musi miec jeden klawisz glowny", "ARGUMENT", 2);
            binding.mainKey = token;
        }
        if (plus == std::string::npos) break;
        start = plus + 1;
    }
    require(!binding.mainKey.empty(), "bind nie ma klawisza glownego", "ARGUMENT", 2);
    return binding;
}

#ifdef __linux__
static bool linuxModifier(Display* display, const char* left, const char* right,
                          char keys[32]) {
    KeyCode a = XKeysymToKeycode(display, XStringToKeysym(left));
    KeyCode b = XKeysymToKeycode(display, XStringToKeysym(right));
    return (a && (keys[a / 8] & (1 << (a % 8)))) ||
           (b && (keys[b / 8] & (1 << (b % 8))));
}

static bool linuxKeyDown(Display* display, const std::string& key, char keys[32]) {
    std::string name = key;
    if (key == "space") name = "space";
    else if (key == "enter") name = "Return";
    else if (key == "esc") name = "Escape";
    else if (key.size() > 1 && key[0] == 'f') name = "F" + key.substr(1);
    else if (key.size() == 1 && std::isalpha(static_cast<unsigned char>(key[0]))) name = key;
    KeySym symbol = XStringToKeysym(name.c_str());
    require(symbol != NoSymbol, "nieobslugiwany klawisz PTT: " + key, "ARGUMENT", 2);
    KeyCode code = XKeysymToKeycode(display, symbol);
    return code && (keys[code / 8] & (1 << (code % 8)));
}
#endif

#ifdef _WIN32
static int windowsKey(const std::string& key) {
    if (key.size() == 1 && (std::isalnum(static_cast<unsigned char>(key[0])))) {
        return std::toupper(static_cast<unsigned char>(key[0]));
    }
    if (key.size() >= 2 && key[0] == 'f') {
        int number = std::atoi(key.c_str() + 1);
        if (number >= 1 && number <= 24) return VK_F1 + number - 1;
    }
    if (key == "space") return VK_SPACE;
    if (key == "enter") return VK_RETURN;
    if (key == "tab") return VK_TAB;
    if (key == "esc") return VK_ESCAPE;
    throw Failure("ARGUMENT", "nieobslugiwany klawisz PTT: " + key, 2);
}
#endif

#ifdef __APPLE__
static int macKey(const std::string& key) {
    static const std::map<std::string, int> keys = {
        {"a",0},{"s",1},{"d",2},{"f",3},{"h",4},{"g",5},{"z",6},{"x",7},
        {"c",8},{"v",9},{"b",11},{"q",12},{"w",13},{"e",14},{"r",15},
        {"y",16},{"t",17},{"1",18},{"2",19},{"3",20},{"4",21},{"6",22},
        {"5",23},{"9",25},{"7",26},{"8",28},{"0",29},{"o",31},{"u",32},
        {"i",34},{"p",35},{"l",37},{"j",38},{"k",40},{"n",45},{"m",46},
        {"space",49},{"enter",36},{"tab",48},{"esc",53},
        {"f1",122},{"f2",120},{"f3",99},{"f4",118},{"f5",96},{"f6",97},
        {"f7",98},{"f8",100},{"f9",101},{"f10",109},{"f11",103},{"f12",111}};
    auto found = keys.find(key);
    require(found != keys.end(), "nieobslugiwany klawisz PTT: " + key, "ARGUMENT", 2);
    return found->second;
}
#endif

class PlatformMonitor {
    KeyBinding binding_;
    bool ptt_ = false;
    bool focus_ = false;
    int64_t started_ = platformMonotonicMs();
    std::string testMode_;
#ifdef __linux__
    Display* display_ = nullptr;
    Window window_ = 0;
#endif
#ifdef _WIN32
    HWND window_ = nullptr;
#endif
#ifdef __APPLE__
    pid_t application_ = 0;
#endif

    bool keyDown(const std::string& key) {
#ifdef __linux__
        char keys[32];
        XQueryKeymap(display_, keys);
        return linuxKeyDown(display_, key, keys);
#elif defined(_WIN32)
        return (GetAsyncKeyState(windowsKey(key)) & 0x8000) != 0;
#elif defined(__APPLE__)
        return CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, macKey(key));
#else
        return false;
#endif
    }

    bool modifierDown(const std::string& kind) {
#ifdef __linux__
        char keys[32];
        XQueryKeymap(display_, keys);
        if (kind == "control") return linuxModifier(display_, "Control_L", "Control_R", keys);
        if (kind == "shift") return linuxModifier(display_, "Shift_L", "Shift_R", keys);
        if (kind == "alt") return linuxModifier(display_, "Alt_L", "Alt_R", keys);
        return linuxModifier(display_, "Super_L", "Super_R", keys);
#elif defined(_WIN32)
        int key = kind == "control" ? VK_CONTROL : kind == "shift" ? VK_SHIFT :
                  kind == "alt" ? VK_MENU : VK_LWIN;
        bool down = (GetAsyncKeyState(key) & 0x8000) != 0;
        if (kind == "meta") down = down || (GetAsyncKeyState(VK_RWIN) & 0x8000);
        return down;
#elif defined(__APPLE__)
        int left = kind == "control" ? 59 : kind == "shift" ? 56 : kind == "alt" ? 58 : 55;
        int right = kind == "control" ? 62 : kind == "shift" ? 60 : kind == "alt" ? 61 : 54;
        return CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, left) ||
               CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, right);
#else
        return false;
#endif
    }

    bool focusLost() {
#ifdef __linux__
        Window current = 0;
        int revert = 0;
        XGetInputFocus(display_, &current, &revert);
        return current != window_;
#elif defined(_WIN32)
        return GetForegroundWindow() != window_;
#elif defined(__APPLE__)
        AXUIElementRef system = AXUIElementCreateSystemWide();
        AXUIElementRef application = nullptr;
        pid_t pid = 0;
        AXError status = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute,
                                                       reinterpret_cast<CFTypeRef*>(&application));
        if (application) {
            AXUIElementGetPid(application, &pid);
            CFRelease(application);
        }
        CFRelease(system);
        return status != kAXErrorSuccess || pid != application_;
#else
        return false;
#endif
    }

public:
    PlatformMonitor(const Arguments& args) {
        ptt_ = args.options.count("--ptt");
        focus_ = args.options.count("--watch-focus");
#ifdef ARKSZEPT_TEST_HOOKS
        const char* mode = std::getenv("ARKSZEPT_TEST_PLATFORM");
        testMode_ = mode ? mode : "";
#endif
        if (!testMode_.empty()) return;
        if (ptt_) binding_ = parseBinding(required(args, "--bind"));
#ifdef __linux__
        if (ptt_ || focus_) {
            display_ = XOpenDisplay(nullptr);
            require(display_, "serwer X11 jest niedostepny", "UNSUPPORTED", 3);
            if (focus_) {
                int revert = 0;
                XGetInputFocus(display_, &window_, &revert);
                require(window_ != None, "nie mozna ustalic fokusu", "DEVICE", 4);
            }
        }
#elif defined(_WIN32)
        if (focus_) {
            window_ = GetForegroundWindow();
            require(window_, "nie mozna ustalic fokusu", "DEVICE", 4);
        }
#elif defined(__APPLE__)
        if (focus_) {
            AXUIElementRef system = AXUIElementCreateSystemWide();
            AXUIElementRef application = nullptr;
            AXError status = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute,
                                                           reinterpret_cast<CFTypeRef*>(&application));
            if (application) {
                AXUIElementGetPid(application, &application_);
                CFRelease(application);
            }
            CFRelease(system);
            require(status == kAXErrorSuccess && application_ > 0,
                    "nie mozna ustalic fokusu", "DEVICE", 4);
        }
#else
        require(!ptt_ && !focus_, "PTT/focus nie sa wspierane", "UNSUPPORTED", 3);
#endif
    }

    ~PlatformMonitor() {
#ifdef __linux__
        if (display_) XCloseDisplay(display_);
#endif
    }

    std::string poll() {
#ifdef ARKSZEPT_TEST_HOOKS
        if (!testMode_.empty()) {
            int64_t elapsed = platformMonotonicMs() - started_;
            if (testMode_ == "release-after-120" && ptt_ && elapsed >= 120) return "ptt-release";
            if (testMode_ == "focus-after-120" && focus_ && elapsed >= 120) return "focus-lost";
            return "";
        }
#endif
        if (ptt_ && (!keyDown(binding_.mainKey) ||
                     (binding_.control && !modifierDown("control")) ||
                     (binding_.shift && !modifierDown("shift")) ||
                     (binding_.alt && !modifierDown("alt")) ||
                     (binding_.meta && !modifierDown("meta")))) return "ptt-release";
        if (focus_ && focusLost()) return "focus-lost";
        return "";
    }
};

static bool platformInputAvailable() {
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
