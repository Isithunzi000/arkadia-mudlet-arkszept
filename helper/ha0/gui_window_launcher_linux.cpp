// gui_window_launcher_linux.cpp — samodzielny proces okna WebKitGTK na Linux.
// Nie linkuje bibliotek kodekowych helpera (avif/yuv/webp): dzieki temu systemowy
// WebKitGTK laduje wlasne systemowe zaleznosci bez kolizji SONAME z paczka.
#include <dlfcn.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {

std::string jsonEscape(const std::string& value) {
    std::string out;
    for (char c : value) {
        unsigned char uc = static_cast<unsigned char>(c);
        if (c == '"' || c == '\\') { out += '\\'; out += c; }
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (uc < 0x20) {
            char buf[7];
            std::snprintf(buf, sizeof(buf), "\\u%04x", uc);
            out += buf;
        } else out += c;
    }
    return out;
}

int failUnsupported(const std::string& message) {
    const std::string json = "{\"ok\":false,\"protocol\":1,\"error\":{\"code\":\"UNSUPPORTED\",\"message\":\""
        + jsonEscape(message) + "\",\"retryable\":false}}\n";
    std::fwrite(json.data(), 1, json.size(), stdout);
    std::fflush(stdout);
    std::fprintf(stderr, "%s\n", message.c_str());
    std::fflush(stderr);
    return 3;
}

} // namespace

int main(int argc, char** argv) {
    char selfPath[4096];
    ssize_t n = ::readlink("/proc/self/exe", selfPath, sizeof(selfPath) - 1);
    if (n <= 0) return failUnsupported("nie mozna odczytac sciezki procesu okna");
    selfPath[n] = '\0';
    std::string exe(selfPath);
    std::string soPath = exe.substr(0, exe.find_last_of('/'))
        + "/lib/libarkszept_webview.so";
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--webview-lib") == 0) {
            soPath = argv[i + 1];
            break;
        }
    }
    void* handle = ::dlopen(soPath.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        const char* why = ::dlerror();
        return failUnsupported(std::string("nie mozna zaladowac biblioteki okna WebKitGTK: ")
            + (why ? why : "blad dlopen"));
    }
    void* sym = ::dlsym(handle, "arkszept_webview_main");
    if (!sym) return failUnsupported("biblioteka okna bez symbolu arkszept_webview_main");
    int (*entry)(int, char**) = nullptr;
    std::memcpy(&entry, &sym, sizeof(entry));
    int rc = entry(argc, argv);
    std::fflush(nullptr);
    std::_Exit(rc);
}
