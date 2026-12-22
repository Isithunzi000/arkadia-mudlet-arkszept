// gui_ptt.h — monitor fizycznego klawisza PTT dla mostka GUI (tryb gui serve).
// Odpytuje stan klawisza z modyfikatorami (Linux X11, Windows GetAsyncKeyState,
// macOS CGEventSourceKeyState — bez odczytu fokusu przez Accessibility).
// Do strony wysyla koperty type="key" wylacznie gdy okno NIE ma fokusu, oraz
// zawsze domyka wyslane "down" ramka "up" (takze po zmianie fokusu w trakcie
// trzymania lub wylaczeniu PTT). Sygnal pojedynczy na zbocze — bez powtorzen.

#ifndef ARKSZEPT_GUI_PTT_H
#define ARKSZEPT_GUI_PTT_H

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <functional>
#include <map>
#include <string>
#include <vector>

#ifdef __linux__
#include <X11/Xlib.h>
#include <X11/keysym.h>
#elif defined(_WIN32)
#include <windows.h>
#elif defined(__APPLE__)
#include <ApplicationServices/ApplicationServices.h>
#endif

namespace gui {

inline std::string pttEscapeJson(const std::string& value) {
    std::string out;
    for (char c : value) {
        if (c == '"' || c == '\\') { out += '\\'; out += c; }
        else out += c;
    }
    return out;
}

inline std::string browserKeyForCode(const std::string& code) {
    if (code.size() == 4 && code.rfind("Key", 0) == 0) {
        std::string k(1, code[3]);
        if (k[0] >= 'A' && k[0] <= 'Z') k[0] = static_cast<char>(k[0] - 'A' + 'a');
        return k;
    }
    if (code.size() == 6 && code.rfind("Digit", 0) == 0) return code.substr(5, 1);
    if (code == "Space") return " ";
    if (code == "Enter") return "Enter";
    if (code == "Tab") return "Tab";
    if (code == "Escape") return "Escape";
    return code;
}

struct GuiPttBinding {
    std::string code;
    bool ctrl = false;
    bool alt = false;
    bool shift = false;
    bool meta = false;

    bool operator==(const GuiPttBinding& o) const {
        return code == o.code && ctrl == o.ctrl && alt == o.alt
            && shift == o.shift && meta == o.meta;
    }
    bool operator!=(const GuiPttBinding& o) const { return !(*this == o); }
};

class PttMonitor {
public:
    PttMonitor() = default;
    ~PttMonitor() {
#ifdef __linux__
        if (display_) XCloseDisplay(display_);
#endif
    }
    PttMonitor(const PttMonitor&) = delete;
    PttMonitor& operator=(const PttMonitor&) = delete;

    void configure(bool enabled, const GuiPttBinding& bind) {
        if (emittedPress_ && (!enabled || bind != bind_)) {
            pendingRelease_ = true;
        }
        enabled_ = enabled;
        bind_ = bind;
        if (!enabled_) wasPressed_ = false;
    }

    bool active() const { return enabled_ || pendingRelease_; }

#ifdef ARKSZEPT_TEST_HOOKS
    void setTestKeys(const std::vector<std::string>& keys) {
        testOverride_ = true;
        testKeys_ = keys;
    }
#endif

    void tick(bool windowFocused,
              const std::function<void(const std::string&)>& emit) {
        if (pendingRelease_) {
            pendingRelease_ = false;
            if (emittedPress_) {
                emitPhase("up", emit);
                emittedPress_ = false;
            }
            if (!enabled_) { wasPressed_ = false; return; }
        }
        Snapshot s = readSnapshot();
        bool down = s.main
            && (!bind_.ctrl || s.ctrl)
            && (!bind_.alt || s.alt)
            && (!bind_.shift || s.shift)
            && (!bind_.meta || s.meta);
        if (!enabled_) {
            if (emittedPress_) {
                emitPhase("up", emit);
                emittedPress_ = false;
            }
            wasPressed_ = false;
            return;
        }
        if (down && !wasPressed_) {
            wasPressed_ = true;
            if (!windowFocused) {
                emitPhase("down", emit);
                emittedPress_ = true;
            }
        } else if (!down && wasPressed_) {
            wasPressed_ = false;
            if (emittedPress_) {
                emitPhase("up", emit);
                emittedPress_ = false;
            }
        }
    }

private:
    GuiPttBinding bind_;
    bool enabled_ = false;
    bool wasPressed_ = false;
    bool emittedPress_ = false;
    bool pendingRelease_ = false;

#ifdef ARKSZEPT_TEST_HOOKS
    bool testOverride_ = false;
    std::vector<std::string> testKeys_;
#endif
#ifdef __linux__
    Display* display_ = nullptr;
    int64_t nextDisplayTryMs_ = 0;
#endif

    void emitPhase(const std::string& phase,
                   const std::function<void(const std::string&)>& emit) const {
        auto boolean = [](bool v) -> const char* { return v ? "true" : "false"; };
        std::string json = std::string("{\"v\":1,\"type\":\"key\",\"payload\":{")
            + "\"phase\":\"" + phase + "\","
            + "\"code\":\"" + pttEscapeJson(bind_.code) + "\","
            + "\"key\":\"" + pttEscapeJson(browserKeyForCode(bind_.code)) + "\","
            + "\"ctrlKey\":" + boolean(bind_.ctrl) + ","
            + "\"altKey\":" + boolean(bind_.alt) + ","
            + "\"shiftKey\":" + boolean(bind_.shift) + ","
            + "\"metaKey\":" + boolean(bind_.meta) + "}}";
        emit(json);
    }

    struct Snapshot { bool main, ctrl, alt, shift, meta; };

#ifdef __linux__
    static bool keysymDown(Display* d, const char* name, const char* altName,
                           char keys[32]) {
        KeyCode a = XKeysymToKeycode(d, XStringToKeysym(name));
        KeyCode b = altName ? XKeysymToKeycode(d, XStringToKeysym(altName)) : 0;
        return (a && (keys[a / 8] & (1 << (a % 8))))
            || (b && (keys[b / 8] & (1 << (b % 8))));
    }

    bool linuxMainDown(char keys[32]) {
        std::string name = bind_.code;
        if (name.size() == 4 && name.rfind("Key", 0) == 0) {
            name = browserKeyForCode(bind_.code);
        } else if (name.size() == 6 && name.rfind("Digit", 0) == 0) {
            name = name.substr(5, 1);
        } else if (name == "Enter") {
            name = "Return";
        } else if (name == "Escape") {
            name = "Escape";
        } else if (name == "Space") {
            name = "space";
        } else if (name == "Tab") {
            name = "Tab";
        }
        KeySym sym = XStringToKeysym(name.c_str());
        if (sym == NoSymbol) return false;
        KeyCode kc = XKeysymToKeycode(display_, sym);
        return kc && (keys[kc / 8] & (1 << (kc % 8)));
    }
#endif

#ifdef _WIN32
    static int vkForCode(const std::string& code) {
        if (code.size() == 4 && code.rfind("Key", 0) == 0) {
            char c = code[3];
            if (c >= 'a' && c <= 'z') c = static_cast<char>(c - 'a' + 'A');
            return static_cast<int>(c);
        }
        if (code.size() == 6 && code.rfind("Digit", 0) == 0) {
            return static_cast<int>(code[5]);
        }
        if (code == "Space") return VK_SPACE;
        if (code == "Enter") return VK_RETURN;
        if (code == "Tab") return VK_TAB;
        if (code == "Escape") return VK_ESCAPE;
        if (code.size() >= 2 && code.size() <= 3 && code[0] == 'F') {
            int n = std::atoi(code.c_str() + 1);
            if (n >= 1 && n <= 24) return VK_F1 + n - 1;
        }
        return 0;
    }
#endif

#ifdef __APPLE__
    static int macKeycodeFor(const std::string& code) {
        static const std::map<std::string, int> map_ = {
            {"KeyA",0},{"KeyS",1},{"KeyD",2},{"KeyF",3},{"KeyH",4},{"KeyG",5},
            {"KeyZ",6},{"KeyX",7},{"KeyC",8},{"KeyV",9},{"KeyB",11},{"KeyQ",12},
            {"KeyW",13},{"KeyE",14},{"KeyR",15},{"KeyY",16},{"KeyT",17},
            {"Digit1",18},{"Digit2",19},{"Digit3",20},{"Digit4",21},
            {"Digit6",22},{"Digit5",23},{"Digit9",25},{"Digit7",26},
            {"Digit8",28},{"Digit0",29},{"KeyO",31},{"KeyU",32},{"KeyI",34},
            {"KeyP",35},{"KeyL",37},{"KeyJ",38},{"KeyK",40},{"KeyN",45},
            {"KeyM",46},{"Space",49},{"Enter",36},{"Tab",48},{"Escape",53},
            {"F1",122},{"F2",120},{"F3",99},{"F4",118},{"F5",96},{"F6",97},
            {"F7",98},{"F8",100},{"F9",101},{"F10",109},{"F11",103},{"F12",111}};
        auto it = map_.find(code);
        return it == map_.end() ? -1 : it->second;
    }
#endif

    Snapshot readSnapshot() {
#ifdef ARKSZEPT_TEST_HOOKS
        if (testOverride_) {
            auto has = [this](const std::string& k) {
                return std::find(testKeys_.begin(), testKeys_.end(), k)
                    != testKeys_.end();
            };
            Snapshot s;
            s.main = has(bind_.code);
            s.ctrl = has("ControlLeft") || has("ControlRight");
            s.alt = has("AltLeft") || has("AltRight");
            s.shift = has("ShiftLeft") || has("ShiftRight");
            s.meta = has("MetaLeft") || has("MetaRight");
            return s;
        }
#endif
#ifdef __linux__
        if (!display_) {
            int64_t now = std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now().time_since_epoch()).count();
            if (now < nextDisplayTryMs_) return Snapshot{false, false, false, false, false};
            display_ = XOpenDisplay(nullptr);
            nextDisplayTryMs_ = now + 5000;
            if (!display_) return Snapshot{false, false, false, false, false};
        }
        char keys[32] = {};
        XQueryKeymap(display_, keys);
        Snapshot s;
        s.main = linuxMainDown(keys);
        s.ctrl = keysymDown(display_, "Control_L", "Control_R", keys);
        s.alt = keysymDown(display_, "Alt_L", "Alt_R", keys);
        s.shift = keysymDown(display_, "Shift_L", "Shift_R", keys);
        s.meta = keysymDown(display_, "Super_L", "Super_R", keys);
        return s;
#elif defined(_WIN32)
        auto down = [](int vk) {
            return vk != 0 && (GetAsyncKeyState(vk) & 0x8000) != 0;
        };
        return Snapshot{down(vkForCode(bind_.code)), down(VK_CONTROL),
            down(VK_MENU), down(VK_SHIFT),
            down(VK_LWIN) || down(VK_RWIN)};
#elif defined(__APPLE__)
        auto down = [](int keycode) {
            return keycode >= 0 && CGEventSourceKeyState(
                kCGEventSourceStateHIDSystemState, keycode);
        };
        return Snapshot{down(macKeycodeFor(bind_.code)),
            down(59) || down(62), down(58) || down(61),
            down(56) || down(60), down(55) || down(54)};
#else
        return Snapshot{false, false, false, false, false};
#endif
    }
};

} // namespace gui

#endif // ARKSZEPT_GUI_PTT_H
