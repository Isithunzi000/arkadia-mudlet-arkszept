// Natywne okno ArkSzept na Windows (WebView2, WS_EX_TOPMOST).
// WebView2Loader.dll jest ladowany jawnie przez LoadLibrary/GetProcAddress —
// brak linkowania z import lib MSVC, zgodne z MinGW. Protokol potokow i cykl
// zycia (start ukryty, X/Alt+F4 ukrywa, quit/EOF konczy) jak na Linux/macOS.
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <ole2.h>
#include <unknwn.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include "WebView2.h"

namespace {

typedef HRESULT (STDAPICALLTYPE *CreateEnvFn)(
    PCWSTR browserExecutableFolder,
    PCWSTR userDataFolder,
    ICoreWebView2EnvironmentOptions* environmentOptions,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler* environmentCreatedHandler);

std::string wideToUtf8(const wchar_t* wide) {
    if (!wide) return std::string();
    int needed = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
    if (needed <= 1) return std::string();
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, out.data(), needed, nullptr, nullptr);
    out.resize(static_cast<size_t>(needed - 1));
    return out;
}

std::wstring utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return std::wstring();
    int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
    if (needed <= 1) return std::wstring();
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), needed);
    out.resize(static_cast<size_t>(needed - 1));
    return out;
}

std::string hresultHex(HRESULT hr) {
    char buf[16];
    std::snprintf(buf, sizeof(buf), "0x%08lx", static_cast<unsigned long>(hr));
    return std::string(buf);
}

std::string hexEncode(const std::string& raw) {
    static const char* digits = "0123456789abcdef";
    std::string out;
    out.reserve(raw.size() * 2);
    for (unsigned char c : raw) {
        out.push_back(digits[c >> 4]);
        out.push_back(digits[c & 15]);
    }
    return out;
}

bool hexDecode(const std::string& hex, std::string& out) {
    if ((hex.size() % 2) != 0) return false;
    auto val = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    };
    out.clear();
    for (size_t i = 0; i < hex.size(); i += 2) {
        int hi = val(hex[i]);
        int lo = val(hex[i + 1]);
        if (hi < 0 || lo < 0) return false;
        out.push_back(static_cast<char>((hi << 4) | lo));
    }
    return true;
}

bool validId(const std::string& id) {
    if (id.empty() || id.size() > 64) return false;
    for (char c : id) {
        bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
            || (c >= '0' && c <= '9') || c == '_' || c == '-';
        if (!ok) return false;
    }
    return true;
}

void outLine(const std::string& line) {
    std::fwrite(line.data(), 1, line.size(), stdout);
    std::fputc('\n', stdout);
    std::fflush(stdout);
}

std::string jsonError(const char* msg) {
    std::string out = "{\"__error\":\"";
    for (const char* p = msg ? msg : "eval-error"; *p; ++p) {
        if (*p == '"' || *p == '\\') out.push_back('\\');
        out.push_back(*p);
    }
    out += "\"}";
    return out;
}

std::string jsonErrorWithHresult(const char* msg, HRESULT hr) {
    std::string text = std::string(msg ? msg : "eval-error") + " hresult=" + hresultHex(hr);
    return jsonError(text.c_str());
}

std::string moduleDir() {
    wchar_t path[MAX_PATH];
    DWORD n = GetModuleFileNameW(nullptr, path, MAX_PATH);
    std::wstring full(path, n < MAX_PATH ? n : MAX_PATH);
    size_t slash = full.find_last_of(L"\\/");
    return wideToUtf8((slash == std::wstring::npos ? std::wstring(L".") : full.substr(0, slash)).c_str());
}

struct WinApp;
WinApp* g_app = nullptr;

struct WinApp {
    HWND hwnd = nullptr;
    bool evalEnabled = false;
    bool focused = false;
    bool quit = false;
    bool failed = false;
    std::wstring url;
    std::wstring dataDir;
    std::string inBuf;
    ICoreWebView2Environment* env = nullptr;
    ICoreWebView2Controller* controller = nullptr;
    ICoreWebView2* webview = nullptr;
    EventRegistrationToken navToken{};
    EventRegistrationToken permToken{};
};

void emitErrorAndExitLoop(const char* message) {
    std::fprintf(stderr, "%s\n", message);
    std::fflush(stderr);
    if (g_app) g_app->failed = true;
    if (g_app && g_app->hwnd) PostMessageW(g_app->hwnd, WM_CLOSE, 0, 0);
}

struct EnvHandler : public ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler {
    ULONG ref = 1;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (IsEqualIID(riid, IID_IUnknown)
                || IsEqualIID(riid, IID_ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)) {
            *ppv = static_cast<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
    ULONG STDMETHODCALLTYPE Release() override { return ref > 0 ? --ref : 0; }
    HRESULT STDMETHODCALLTYPE Invoke(HRESULT errorCode, ICoreWebView2Environment* result) override;
};

struct CtrlHandler : public ICoreWebView2CreateCoreWebView2ControllerCompletedHandler {
    ULONG ref = 1;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (IsEqualIID(riid, IID_IUnknown)
                || IsEqualIID(riid, IID_ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)) {
            *ppv = static_cast<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
    ULONG STDMETHODCALLTYPE Release() override { return ref > 0 ? --ref : 0; }
    HRESULT STDMETHODCALLTYPE Invoke(HRESULT errorCode, ICoreWebView2Controller* result) override;
};

struct NavHandler : public ICoreWebView2NavigationCompletedEventHandler {
    ULONG ref = 1;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (IsEqualIID(riid, IID_IUnknown)
                || IsEqualIID(riid, IID_ICoreWebView2NavigationCompletedEventHandler)) {
            *ppv = static_cast<ICoreWebView2NavigationCompletedEventHandler*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
    ULONG STDMETHODCALLTYPE Release() override { return ref > 0 ? --ref : 0; }
    HRESULT STDMETHODCALLTYPE Invoke(ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs* args) override {
        if (args) {
            BOOL ok = TRUE;
            if (SUCCEEDED(args->get_IsSuccess(&ok)) && !ok) {
                COREWEBVIEW2_WEB_ERROR_STATUS st = COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
                args->get_WebErrorStatus(&st);
                std::fprintf(stderr, "nawigacja okna nieudana status=%ld\n", static_cast<long>(st));
                std::fflush(stderr);
            }
        }
        if (!g_app || !g_app->webview || !sender) return S_OK;
        LPWSTR uri = nullptr;
        if (SUCCEEDED(sender->get_Source(&uri)) && uri) {
            std::wstring s(uri);
            if (s.rfind(L"http://127.0.0.1:", 0) == 0) outLine("loaded");
            CoTaskMemFree(uri);
        }
        return S_OK;
    }
};

struct PermHandler : public ICoreWebView2PermissionRequestedEventHandler {
    ULONG ref = 1;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (IsEqualIID(riid, IID_IUnknown)
                || IsEqualIID(riid, IID_ICoreWebView2PermissionRequestedEventHandler)) {
            *ppv = static_cast<ICoreWebView2PermissionRequestedEventHandler*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref; }
    ULONG STDMETHODCALLTYPE Release() override { return ref > 0 ? --ref : 0; }
    HRESULT STDMETHODCALLTYPE Invoke(ICoreWebView2* sender, ICoreWebView2PermissionRequestedEventArgs* args) override {
        (void)sender;
        if (args) args->put_State(COREWEBVIEW2_PERMISSION_STATE_ALLOW);
        return S_OK;
    }
};

struct EvalHandler : public ICoreWebView2ExecuteScriptCompletedHandler {
    std::string id;
    explicit EvalHandler(const std::string& ident) : id(ident) {}
    virtual ~EvalHandler() = default;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (IsEqualIID(riid, IID_IUnknown)
                || IsEqualIID(riid, IID_ICoreWebView2ExecuteScriptCompletedHandler)) {
            *ppv = static_cast<ICoreWebView2ExecuteScriptCompletedHandler*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = --ref_;
        if (r == 0) delete this;
        return r;
    }
    HRESULT STDMETHODCALLTYPE Invoke(HRESULT errorCode, LPCWSTR result) override {
        std::string jsonText = (FAILED(errorCode) || !result)
            ? jsonErrorWithHresult("native-eval-error", errorCode) : wideToUtf8(result);
        outLine("eval-result " + id + " " + hexEncode(jsonText));
        return S_OK;
    }
private:
    ULONG ref_ = 1;
};

EnvHandler g_envHandler;
CtrlHandler g_ctrlHandler;
NavHandler g_navHandler;
PermHandler g_permHandler;

void updateBounds() {
    if (!g_app || !g_app->controller || !g_app->hwnd) return;
    RECT rc{0, 0, 980, 720};
    GetClientRect(g_app->hwnd, &rc);
    g_app->controller->put_Bounds(rc);
}

HRESULT STDMETHODCALLTYPE CtrlHandler::Invoke(HRESULT errorCode, ICoreWebView2Controller* result) {
    if (FAILED(errorCode) || !result) {
        emitErrorAndExitLoop("WebView2 controller nie jest dostepny");
        return S_OK;
    }
    g_app->controller = result;
    result->AddRef();
    if (FAILED(result->get_CoreWebView2(&g_app->webview)) || !g_app->webview) {
        emitErrorAndExitLoop("WebView2 core nie jest dostepny");
        return S_OK;
    }
    updateBounds();
    result->put_IsVisible(TRUE);
    g_app->webview->add_NavigationCompleted(&g_navHandler, &g_app->navToken);
    g_app->webview->add_PermissionRequested(&g_permHandler, &g_app->permToken);
    HRESULT navHr = g_app->webview->Navigate(g_app->url.c_str());
    if (FAILED(navHr)) {
        std::fprintf(stderr, "Navigate nie powiodl sie: %s\n", hresultHex(navHr).c_str());
        std::fflush(stderr);
    }
    return S_OK;
}

HRESULT STDMETHODCALLTYPE EnvHandler::Invoke(HRESULT errorCode, ICoreWebView2Environment* result) {
    if (FAILED(errorCode) || !result) {
        emitErrorAndExitLoop("WebView2 Runtime niedostepny lub nie mozna utworzyc srodowiska");
        return S_OK;
    }
    g_app->env = result;
    result->AddRef();
    if (FAILED(result->CreateCoreWebView2Controller(g_app->hwnd, &g_ctrlHandler))) {
        emitErrorAndExitLoop("Nie mozna utworzyc kontrolera WebView2");
    }
    return S_OK;
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == WM_CLOSE) {
        if (g_app && g_app->failed) {
            ShowWindow(hwnd, SW_HIDE);
            DestroyWindow(hwnd);
            return 0;
        }
        ShowWindow(hwnd, SW_HIDE);
        if (g_app && g_app->controller) g_app->controller->put_IsVisible(FALSE);
        outLine("hidden");
        return 0;
    }
    if (msg == WM_SIZE) {
        updateBounds();
        return 0;
    }
    if (msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

void showWindow() {
    if (!g_app || !g_app->hwnd) return;
    ShowWindow(g_app->hwnd, IsIconic(g_app->hwnd) ? SW_RESTORE : SW_SHOW);
    SetWindowPos(g_app->hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
    SetForegroundWindow(g_app->hwnd);
    updateBounds();
    if (g_app->controller) g_app->controller->put_IsVisible(TRUE);
    outLine("visible");
}

void hideWindow() {
    if (!g_app || !g_app->hwnd) return;
    ShowWindow(g_app->hwnd, SW_HIDE);
    if (g_app->controller) g_app->controller->put_IsVisible(FALSE);
    outLine("hidden");
}

void runEvalJs(const std::string& id, const std::string& js) {
    std::string wrapped =
        "(function(){try{var r=(" + js
        + ");return r===undefined?null:r;}"
        "catch(e){return {__error:String(e)};}})()";
    std::wstring wscript = utf8ToWide(wrapped);
    EvalHandler* handler = new EvalHandler(id);
    HRESULT hr = g_app->webview->ExecuteScript(wscript.c_str(), handler);
    handler->Release();
    if (FAILED(hr)) {
        std::fprintf(stderr, "ExecuteScript odrzucony: %s\n", hresultHex(hr).c_str());
        std::fflush(stderr);
        outLine("eval-result " + id + " " + hexEncode(jsonErrorWithHresult("eval-submit-failed", hr)));
    }
}

void drainStdin() {
    HANDLE hIn = GetStdHandle(STD_INPUT_HANDLE);
    if (!hIn || hIn == INVALID_HANDLE_VALUE) { g_app->quit = true; return; }
    char buf[8192];
    for (;;) {
        DWORD avail = 0;
        if (!PeekNamedPipe(hIn, nullptr, 0, nullptr, &avail, nullptr)) {
            DWORD err = GetLastError();
            if (err == ERROR_BROKEN_PIPE || err == ERROR_HANDLE_EOF || err == ERROR_INVALID_HANDLE) {
                g_app->quit = true;
            }
            break;
        }
        if (avail == 0) break;
        DWORD got = 0;
        if (!ReadFile(hIn, buf, avail < sizeof(buf) ? avail : sizeof(buf), &got, nullptr) || got == 0) {
            g_app->quit = true;
            break;
        }
        g_app->inBuf.append(buf, got);
    }
    size_t pos = 0;
    while ((pos = g_app->inBuf.find('\n')) != std::string::npos) {
        std::string line = g_app->inBuf.substr(0, pos);
        g_app->inBuf.erase(0, pos + 1);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line == "quit") { g_app->quit = true; return; }
        if (line == "show" || line == "focus") {
            showWindow();
        } else if (line == "hide") {
            hideWindow();
        } else if (g_app->evalEnabled && g_app->webview && line.rfind("eval ", 0) == 0) {
            size_t sep = line.find(' ', 5);
            std::string id = sep == std::string::npos
                ? line.substr(5) : line.substr(5, sep - 5);
            std::string hex = sep == std::string::npos
                ? std::string() : line.substr(sep + 1);
            if (!validId(id)) continue;
            std::string js;
            if (!hexDecode(hex, js)) {
                outLine("eval-result " + id + " " + hexEncode(jsonError("bad-hex")));
                continue;
            }
            runEvalJs(id, js);
        }
    }
    if (g_app->inBuf.size() > 1048576) g_app->inBuf.clear();
}

} // namespace

extern "C" int arkszept_webview_main(int argc, char** argv) {
    std::string url;
    std::string logDir = ".";
    bool evalEnabled = false;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--url" && i + 1 < argc) {
            url = argv[++i];
        } else if (arg == "--eval-stdin" && i + 1 < argc) {
            std::string v = argv[++i];
            evalEnabled = (v == "yes" || v == "1" || v == "true");
        } else if (arg == "--log-dir" && i + 1 < argc) {
            logDir = argv[++i];
        }
    }
    if (url.rfind("http://127.0.0.1:", 0) != 0) {
        std::fprintf(stderr, "url okna musi zaczynac sie od http://127.0.0.1\n");
        return 2;
    }

    WinApp app;
    g_app = &app;
    app.evalEnabled = evalEnabled;
    app.url = utf8ToWide(url);
    app.dataDir = utf8ToWide(logDir + "\\webview2-data");

    HRESULT coHr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    bool coInit = SUCCEEDED(coHr);

    HMODULE loader = nullptr;
    std::string loaderPath = moduleDir() + "\\WebView2Loader.dll";
    loader = LoadLibraryA(loaderPath.c_str());
    if (!loader) loader = LoadLibraryA("WebView2Loader.dll");
    if (!loader) {
        std::fprintf(stderr, "brak biblioteki WebView2Loader.dll obok helpera\n");
        if (coInit) CoUninitialize();
        return 3;
    }
    CreateEnvFn createEnv = nullptr;
    FARPROC proc = GetProcAddress(loader, "CreateCoreWebView2EnvironmentWithOptions");
    std::memcpy(&createEnv, &proc, sizeof(createEnv));
    if (!createEnv) {
        std::fprintf(stderr, "WebView2Loader.dll bez CreateCoreWebView2EnvironmentWithOptions\n");
        FreeLibrary(loader);
        if (coInit) CoUninitialize();
        return 3;
    }

    HINSTANCE inst = GetModuleHandleW(nullptr);
    WNDCLASSW wc{};
    wc.lpfnWndProc = WndProc;
    wc.hInstance = inst;
    wc.lpszClassName = L"ArkSzeptWindow";
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    RegisterClassW(&wc);

    DWORD style = WS_OVERLAPPEDWINDOW;
    RECT wr{0, 0, 980, 720};
    AdjustWindowRectEx(&wr, style, FALSE, WS_EX_TOPMOST);
    app.hwnd = CreateWindowExW(WS_EX_TOPMOST, wc.lpszClassName, L"ArkSzept",
        style, CW_USEDEFAULT, CW_USEDEFAULT, wr.right - wr.left, wr.bottom - wr.top,
        nullptr, nullptr, inst, nullptr);
    if (!app.hwnd) {
        std::fprintf(stderr, "nie mozna utworzyc okna Win32\n");
        FreeLibrary(loader);
        if (coInit) CoUninitialize();
        return 3;
    }

    SetEnvironmentVariableW(L"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
        L"--autoplay-policy=no-user-gesture-required");
    HRESULT envHr = createEnv(nullptr, app.dataDir.c_str(), nullptr, &g_envHandler);
    if (FAILED(envHr)) {
        std::fprintf(stderr, "CreateCoreWebView2EnvironmentWithOptions blad: %lx\n",
                     static_cast<unsigned long>(envHr));
        DestroyWindow(app.hwnd);
        FreeLibrary(loader);
        if (coInit) CoUninitialize();
        return 3;
    }

    ULONGLONG lastStdin = 0;
    while (!app.quit) {
        DWORD res = MsgWaitForMultipleObjectsEx(0, nullptr, 50, QS_ALLINPUT,
                                                MWMO_INPUTAVAILABLE);
        (void)res;
        MSG msg;
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) app.quit = true;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        ULONGLONG now = GetTickCount64();
        if (now - lastStdin >= 40) {
            lastStdin = now;
            drainStdin();
            bool isFocused = (GetForegroundWindow() == app.hwnd);
            if (isFocused != app.focused) {
                app.focused = isFocused;
                outLine(isFocused ? "focused" : "blurred");
            }
        }
        if (app.failed) break;
    }

    if (app.controller) app.controller->Close();
    if (app.hwnd) DestroyWindow(app.hwnd);
    app.controller = nullptr;
    app.webview = nullptr;
    FreeLibrary(loader);
    if (coInit) CoUninitialize();
    return app.failed ? 3 : 0;
}
