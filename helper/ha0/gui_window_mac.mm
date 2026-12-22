// Natywne okno ArkSzept na macOS (WKWebView, zawsze na wierzchu).
// Kompilowane wprost do arkszept-audio (Objective-C++). Proces startuje ukryty;
// zamkniecie przez X/Command+W ukrywa okno bez zabijania procesu. Protokol
// potokow identyczny z Linuxem: docs/GUI-MOSTEK.md. Deklaracje Objective-C
// sa w globalnym zakresie (wymog kompilatora Objective-C++).
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <fcntl.h>
#include <unistd.h>
#include <cstdio>
#include <cstring>
#include <string>

static std::string hexEncode(const std::string& raw) {
    static const char* digits = "0123456789abcdef";
    std::string out;
    out.reserve(raw.size() * 2);
    for (unsigned char c : raw) {
        out.push_back(digits[c >> 4]);
        out.push_back(digits[c & 15]);
    }
    return out;
}

static bool hexDecode(const std::string& hex, std::string& out) {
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

static bool validId(const std::string& id) {
    if (id.empty() || id.size() > 64) return false;
    for (char c : id) {
        bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
            || (c >= '0' && c <= '9') || c == '_' || c == '-';
        if (!ok) return false;
    }
    return true;
}

static void outLine(const std::string& line) {
    std::fwrite(line.data(), 1, line.size(), stdout);
    std::fputc('\n', stdout);
    std::fflush(stdout);
}

struct MacState {
    NSWindow* window = nil;
    WKWebView* view = nil;
    bool evalEnabled = false;
    std::string inBuf;
};

static MacState g_state;

static void showWindow();
static void hideWindow();
static bool drainStdin(bool& shouldQuit);

@interface ArkWindowDelegate : NSObject <NSWindowDelegate>
@end
@implementation ArkWindowDelegate
- (BOOL)windowShouldClose:(NSWindow*)sender {
    (void)sender;
    [g_state.window orderOut:nil];
    outLine("hidden");
    return NO;
}
- (void)windowDidBecomeKey:(NSNotification*)note {
    (void)note;
    outLine("focused");
}
- (void)windowDidResignKey:(NSNotification*)note {
    (void)note;
    outLine("blurred");
}
@end

@interface ArkNavDelegate : NSObject <WKNavigationDelegate, WKUIDelegate>
@end
@implementation ArkNavDelegate
- (void)webView:(WKWebView*)webView didFinishNavigation:(WKNavigation*)navigation {
    (void)navigation;
    NSString* uri = webView.URL.absoluteString;
    if (uri && [uri hasPrefix:@"http://127.0.0.1:"]) outLine("loaded");
}
- (void)webView:(WKWebView*)webView
    requestMediaCapturePermissionForOrigin:(WKSecurityOrigin*)origin
                          initiatedByFrame:(WKFrameInfo*)frame
                                      type:(WKMediaCaptureType)type
                            decisionHandler:(void (^)(WKPermissionDecision))decisionHandler {
    (void)webView; (void)origin; (void)frame; (void)type;
    decisionHandler(WKPermissionDecisionGrant);
}
@end

static void showWindow() {
    [g_state.window setLevel:NSFloatingWindowLevel];
    [g_state.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    outLine("visible");
}

static void hideWindow() {
    [g_state.window orderOut:nil];
    outLine("hidden");
}

@interface ArkEvalMessageHandler : NSObject <WKScriptMessageHandler>
@end
@implementation ArkEvalMessageHandler
- (void)userContentController:(WKUserContentController*)userContentController
      didReceiveScriptMessage:(WKScriptMessage*)message {
    (void)userContentController;
    id body = message.body;
    if (![body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary* dict = (NSDictionary*)body;
    id idVal = [dict objectForKey:@"id"];
    id resVal = [dict objectForKey:@"result"];
    if (![idVal isKindOfClass:[NSString class]]) return;
    const char* idUtf8 = [(NSString*)idVal UTF8String];
    if (!idUtf8) return;
    std::string resStr = "null";
    if ([resVal isKindOfClass:[NSString class]]) {
        const char* rUtf8 = [(NSString*)resVal UTF8String];
        if (rUtf8) resStr = rUtf8;
    }
    outLine(std::string("eval-result ") + idUtf8 + " " + hexEncode(resStr));
}
@end

static void runEvalJs(const std::string& id, const std::string& js) {
    std::string scriptStr =
        "(function(){var __out;try{var r=(" + js
        + ");__out=JSON.stringify(r===undefined?null:r);}"
        "catch(e){try{__out=JSON.stringify({__error:String(e)});}"
        "catch(e2){__out='{\"__error\":\"eval-error\"}';}}"
        "if(typeof __out!=='string'){__out='null';}"
        "try{window.webkit.messageHandlers.arkszeptEval.postMessage({id:\""
        + id + "\",result:__out});}catch(ignore){}})()";
    NSString* script = [NSString stringWithUTF8String:scriptStr.c_str()];
    [g_state.view evaluateJavaScript:script completionHandler:nil];
}

static bool drainStdin(bool& shouldQuit) {
    for (;;) {
        char buf[8192];
        ssize_t n = ::read(STDIN_FILENO, buf, sizeof(buf));
        if (n > 0) {
            g_state.inBuf.append(buf, static_cast<size_t>(n));
            continue;
        }
        if (n == 0) { shouldQuit = true; return false; }
        if (errno == EINTR) continue;
        break;
    }
    size_t pos = 0;
    while ((pos = g_state.inBuf.find('\n')) != std::string::npos) {
        std::string line = g_state.inBuf.substr(0, pos);
        g_state.inBuf.erase(0, pos + 1);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line == "quit") { shouldQuit = true; return false; }
        if (line == "show" || line == "focus") {
            showWindow();
        } else if (line == "hide") {
            hideWindow();
        } else if (g_state.evalEnabled && line.rfind("eval ", 0) == 0) {
            size_t sep = line.find(' ', 5);
            std::string id = sep == std::string::npos
                ? line.substr(5) : line.substr(5, sep - 5);
            std::string hex = sep == std::string::npos
                ? std::string() : line.substr(sep + 1);
            if (!validId(id)) continue;
            std::string js;
            if (!hexDecode(hex, js)) {
                outLine("eval-result " + id + " " + hexEncode("{\"__error\":\"bad-hex\"}"));
                continue;
            }
            runEvalJs(id, js);
        }
    }
    if (g_state.inBuf.size() > 1048576) g_state.inBuf.clear();
    return true;
}

extern "C" int arkszept_webview_main(int argc, char** argv) {
    @autoreleasepool {
        std::string url;
        for (int i = 1; i < argc; ++i) {
            std::string arg = argv[i];
            if (arg == "--url" && i + 1 < argc) {
                url = argv[++i];
            } else if (arg == "--eval-stdin" && i + 1 < argc) {
                std::string v = argv[++i];
                g_state.evalEnabled = (v == "yes" || v == "1" || v == "true");
            } else if (arg == "--log-dir" && i + 1 < argc) {
                ++i;
            }
        }
        if (url.rfind("http://127.0.0.1:", 0) != 0) {
            std::fprintf(stderr, "url okna musi zaczynac sie od http://127.0.0.1\n");
            return 2;
        }

        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        NSRect frame = NSMakeRect(0, 0, 980, 720);
        NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
            | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        g_state.window = [[NSWindow alloc] initWithContentRect:frame
            styleMask:style backing:NSBackingStoreBuffered defer:NO];
        [g_state.window setTitle:@"ArkSzept"];
        [g_state.window setLevel:NSFloatingWindowLevel];

        ArkWindowDelegate* winDelegate = [[ArkWindowDelegate alloc] init];
        ArkNavDelegate* navDelegate = [[ArkNavDelegate alloc] init];
        [g_state.window setDelegate:winDelegate];

        ArkEvalMessageHandler* msgHandler = [[ArkEvalMessageHandler alloc] init];
        WKWebViewConfiguration* cfg = [[WKWebViewConfiguration alloc] init];
        [cfg.userContentController addScriptMessageHandler:msgHandler name:@"arkszeptEval"];
        cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
        NSRect bounds = [[g_state.window contentView] bounds];
        g_state.view = [[WKWebView alloc] initWithFrame:bounds configuration:cfg];
        [g_state.view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [g_state.view setNavigationDelegate:navDelegate];
        [g_state.view setUIDelegate:navDelegate];
        [g_state.window setContentView:g_state.view];
        [cfg release];

        int flags = fcntl(STDIN_FILENO, F_GETFL, 0);
        if (flags >= 0) fcntl(STDIN_FILENO, F_SETFL, flags | O_NONBLOCK);

        NSURL* nsUrl = [NSURL URLWithString:[NSString stringWithUTF8String:url.c_str()]];
        [g_state.view loadRequest:[NSURLRequest requestWithURL:nsUrl]];

        // Start ukryty: okno pokazuje dopiero komenda show/focus (albo showOrFocus).
        bool shouldQuit = false;
        while (!shouldQuit) {
            drainStdin(shouldQuit);
            if (shouldQuit) break;
            @autoreleasepool {
                NSEvent* ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                    untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                    inMode:NSDefaultRunLoopMode dequeue:YES];
                while (ev != nil) {
                    [NSApp sendEvent:ev];
                    ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                        untilDate:[NSDate distantPast]
                        inMode:NSDefaultRunLoopMode dequeue:YES];
                }
            }
        }

        [g_state.view stopLoading];
        [cfg.userContentController removeScriptMessageHandlerForName:@"arkszeptEval"];
        [msgHandler release];
        [g_state.view setNavigationDelegate:nil];
        [g_state.view setUIDelegate:nil];
        [g_state.window setDelegate:nil];
        [g_state.window orderOut:nil];
        [g_state.window close];
        return 0;
    }
}
