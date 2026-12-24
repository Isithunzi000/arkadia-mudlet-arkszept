// gui_window_linux.cpp — natywne okno GUI na Linux: WebKitGTK + GTK3.
// Budowane jako osobny plik lib/libarkszept_webview.so, ladowany przez
// dlopen z trybu `gui window` glownej binarki (glowna binarka nie ma
// zaleznosci DT_NEEDED na WebKitGTK — dziala bez niej dla probe/audio).
// Okno startuje ukryte; komunikacja z rodzicem po stdin/stdout.

#include <webkit2/webkit2.h>
#include <jsc/jsc.h>

#include <cerrno>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <fcntl.h>
#include <unistd.h>

namespace {

struct EvalTask {
    std::string id;
};

struct WinState {
    GtkWidget* window = nullptr;
    WebKitWebView* view = nullptr;
    bool evalEnabled = false;
    std::string inBuf;
};

WinState g_state;

void writeStdout(const std::string& text) {
    size_t off = 0;
    while (off < text.size()) {
        ssize_t n = ::write(STDOUT_FILENO, text.data() + off,
                            text.size() - off);
        if (n <= 0) return;
        off += static_cast<size_t>(n);
    }
}

void outLine(const std::string& line) { writeStdout(line + "\n"); }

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

int hexVal(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

bool hexDecode(const std::string& hex, std::string& out) {
    if (hex.empty() || (hex.size() % 2) != 0) return false;
    out.clear();
    out.reserve(hex.size() / 2);
    for (size_t i = 0; i < hex.size(); i += 2) {
        int hi = hexVal(hex[i]);
        int lo = hexVal(hex[i + 1]);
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

void applyDefaultWindowSize() {
    int width = 1000;
    int height = 650;
    GdkDisplay* display = gdk_display_get_default();
    GdkMonitor* monitor = nullptr;
    if (display != nullptr) {
        monitor = gdk_display_get_primary_monitor(display);
        if (monitor == nullptr) {
            monitor = gdk_display_get_monitor(display, 0);
        }
    }
    if (monitor != nullptr) {
        GdkRectangle workarea;
        gdk_monitor_get_workarea(monitor, &workarea);
        const int mw = static_cast<int>(workarea.width * 0.85);
        const int mh = static_cast<int>(workarea.height * 0.85);
        width = mw < 1000 ? mw : 1000;
        height = mh < 650 ? mh : 650;
    }
    if (width < 320) width = 320;
    if (height < 240) height = 240;
    gtk_window_set_default_size(GTK_WINDOW(g_state.window), width, height);
}

void showWindow(GtkWidget* win) {
    gtk_widget_show_all(win);
    gtk_window_set_keep_above(GTK_WINDOW(win), TRUE);
    gtk_window_present(GTK_WINDOW(win));
    if (gtk_widget_get_realized(win) && gtk_widget_get_window(win) != nullptr) {
        gdk_window_raise(gtk_widget_get_window(win));
    }
    if (g_state.view != nullptr) {
        gtk_widget_grab_focus(GTK_WIDGET(g_state.view));
    }
    outLine("visible");
    outLine("focused");
}

void hideWindow(GtkWidget* win) {
    gtk_widget_hide(win);
    outLine("hidden");
}

void onEvalFinished(WebKitWebView* view, GAsyncResult* result,
                    gpointer user) {
    auto* task = static_cast<EvalTask*>(user);
    GError* error = nullptr;
    WebKitJavascriptResult* jr = webkit_web_view_run_javascript_finish(
        view, result, &error);
    std::string jsonText;
    if (!jr) {
        if (error) {
            jsonText = "{\"__error\":\"native-eval-error\"}";
            g_error_free(error);
        } else {
            jsonText = "{\"__error\":\"eval-failed\"}";
        }
    } else {
        JSCValue* value = webkit_javascript_result_get_js_value(jr);
        gchar* str = value ? jsc_value_to_string(value) : nullptr;
        jsonText = str ? str : "{\"__error\":\"no-result\"}";
        if (str) g_free(str);
        webkit_javascript_result_unref(jr);
    }
    outLine("eval-result " + task->id + " " + hexEncode(jsonText));
    delete task;
}

void onEvalDone(GObject* source, GAsyncResult* result, gpointer user) {
    onEvalFinished(WEBKIT_WEB_VIEW(source), result, user);
}

void runEvalJs(const std::string& id, const std::string& js) {
    std::string wrapped =
        "(function(){try{var r=(" + js
        + ");return JSON.stringify(r===undefined?null:r);}"
        "catch(e){return JSON.stringify({__error:String(e)});}})()";
    webkit_web_view_run_javascript(g_state.view, wrapped.c_str(), nullptr,
                                  onEvalDone, new EvalTask{id});
}

gboolean onStdinWithEval(gpointer user) {
    auto* st = static_cast<WinState*>(user);
    char buf[8192];
    for (;;) {
        ssize_t n = ::read(STDIN_FILENO, buf, sizeof(buf));
        if (n > 0) {
            st->inBuf.append(buf, static_cast<size_t>(n));
            continue;
        }
        if (n == 0) {
            gtk_main_quit();
            return G_SOURCE_REMOVE;
        }
        if (errno == EINTR) continue;
        break;
    }
    size_t pos = 0;
    while ((pos = st->inBuf.find('\n')) != std::string::npos) {
        std::string line = st->inBuf.substr(0, pos);
        st->inBuf.erase(0, pos + 1);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line == "quit") {
            gtk_main_quit();
            return G_SOURCE_REMOVE;
        }
        if (line == "show" || line == "focus") {
            showWindow(st->window);
        } else if (line == "hide") {
            hideWindow(st->window);
        } else if (st->evalEnabled && line.rfind("eval ", 0) == 0) {
            size_t sep = line.find(' ', 5);
            std::string id = sep == std::string::npos
                ? line.substr(5) : line.substr(5, sep - 5);
            std::string hex = sep == std::string::npos
                ? std::string() : line.substr(sep + 1);
            if (!validId(id)) continue;
            std::string js;
            if (!hexDecode(hex, js)) {
                outLine("eval-result " + id + " "
                        + hexEncode("{\"__error\":\"bad-hex\"}"));
                continue;
            }
            runEvalJs(id, js);
        }
    }
    if (st->inBuf.size() > 1048576) st->inBuf.clear();
    return G_SOURCE_CONTINUE;
}

void onLoadChanged(WebKitWebView* view, WebKitLoadEvent event, gpointer) {
    if (event != WEBKIT_LOAD_FINISHED) return;
    const char* uri = webkit_web_view_get_uri(view);
    if (uri && std::string(uri).rfind("http://127.0.0.1:", 0) == 0) {
        outLine("loaded");
    }
}

gboolean onPermissionRequest(WebKitWebView*, WebKitPermissionRequest* req,
                             gpointer) {
    if (WEBKIT_IS_USER_MEDIA_PERMISSION_REQUEST(req)) {
        webkit_permission_request_allow(req);
        return TRUE;
    }
    return FALSE;
}

gboolean onDeleteEvent(GtkWidget* widget, GdkEvent*, gpointer) {
    gtk_widget_hide(widget);
    outLine("hidden");
    return TRUE;
}

gboolean onFocusIn(GtkWidget*, GdkEventFocus*, gpointer) {
    if (g_state.window != nullptr) {
        gtk_window_set_keep_above(GTK_WINDOW(g_state.window), TRUE);
    }
    outLine("focused");
    return FALSE;
}

gboolean onFocusOut(GtkWidget*, GdkEventFocus*, gpointer) {
    outLine("blurred");
    return FALSE;
}

} // namespace

extern "C" int arkszept_webview_main(int argc, char** argv) {
    std::string url;
    bool evalEnabled = false;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--url" && i + 1 < argc) {
            url = argv[++i];
        } else if (arg == "--eval-stdin" && i + 1 < argc) {
            std::string v = argv[++i];
            evalEnabled = (v == "yes" || v == "1" || v == "true");
        } else if (arg == "--log-dir" && i + 1 < argc) {
            ++i;
        }
    }
    if (url.rfind("http://127.0.0.1:", 0) != 0) {
        std::fprintf(stderr, "url okna musi zaczynac sie od http://127.0.0.1\n");
        return 2;
    }

    int gtkArgc = 1;
    char progName[] = "arkszept-gui";
    char* gtkArgvStorage[] = {progName, nullptr};
    char** gtkArgv = gtkArgvStorage;
    // Na natywnym Wayland gtk_window_set_keep_above jest puste w GDK Wayland.
    // Na backendzie X11 (XWayland) okno wysyla EWMH _NET_WM_STATE_ABOVE, ktory
    // kompozytor mapuje na warstwe ponad zwyklymi oknami. Gdy XWayland nie jest
    // dostepny, przywracamy domyslna liste backendow i probujemy ponownie.
    gdk_set_allowed_backends("x11");
    if (!gtk_init_check(&gtkArgc, &gtkArgv)) {
        gdk_set_allowed_backends(NULL);
        if (!gtk_init_check(&gtkArgc, &gtkArgv)) {
            std::fprintf(stderr, "brak serwera grafiki dla okna\n");
            return 3;
        }
    }

    int flags = fcntl(STDIN_FILENO, F_GETFL, 0);
    if (flags >= 0) fcntl(STDIN_FILENO, F_SETFL, flags | O_NONBLOCK);

    g_state.evalEnabled = evalEnabled;
    g_state.window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(g_state.window), "ArkSzept");
    applyDefaultWindowSize();
    gtk_window_set_keep_above(GTK_WINDOW(g_state.window), TRUE);

    WebKitWebsitePolicies* autoplayPolicies = static_cast<WebKitWebsitePolicies*>(
        g_object_new(WEBKIT_TYPE_WEBSITE_POLICIES,
                     "autoplay", WEBKIT_AUTOPLAY_ALLOW, nullptr));
    g_state.view = WEBKIT_WEB_VIEW(
        g_object_new(WEBKIT_TYPE_WEB_VIEW,
                     "website-policies", autoplayPolicies, nullptr));
    g_object_unref(autoplayPolicies);
    gtk_container_add(GTK_CONTAINER(g_state.window),
                      GTK_WIDGET(g_state.view));

    g_signal_connect(g_state.view, "load-changed",
                     G_CALLBACK(onLoadChanged), nullptr);
    g_signal_connect(g_state.view, "permission-request",
                     G_CALLBACK(onPermissionRequest), nullptr);
    g_signal_connect(g_state.window, "delete-event",
                     G_CALLBACK(onDeleteEvent), nullptr);
    g_signal_connect(g_state.window, "focus-in-event",
                     G_CALLBACK(onFocusIn), nullptr);
    g_signal_connect(g_state.window, "focus-out-event",
                     G_CALLBACK(onFocusOut), nullptr);

    webkit_web_view_load_uri(g_state.view, url.c_str());
    g_timeout_add(50, onStdinWithEval, &g_state);
    gtk_main();

    gtk_widget_destroy(g_state.window);
    return 0;
}
