#!/usr/bin/env python3
"""Straznicy zrodel i konfiguracji natywnych okien macOS i Windows (K4)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
HA0 = ROOT / "helper" / "ha0"


class TestWindowHostsSources(unittest.TestCase):
    def read(self, name):
        p = HA0 / name
        self.assertTrue(p.is_file(), "brak pliku: %s" % name)
        return p.read_text(encoding="utf-8")

    def test_macos_host_wkwebview_keep_above_hide_i_mikrofon(self):
        s = self.read("gui_window_mac.mm")
        self.assertIn("arkszept_webview_main", s)
        self.assertIn("WKWebView", s)
        self.assertIn("NSFloatingWindowLevel", s)
        self.assertIn("windowShouldClose", s)
        self.assertIn("orderOut", s)
        self.assertIn("evaluateJavaScript:", s)
        self.assertIn("requestMediaCapturePermissionForOrigin", s)
        self.assertIn("WKPermissionDecisionGrant", s)
        self.assertIn('rfind("http://127.0.0.1:", 0)', s)

    def test_macos_delegaty_objc_poza_przestrzenia_nazw_cpp(self):
        s = self.read("gui_window_mac.mm")
        self.assertNotIn("namespace {", s,
                         "ObjC @interface/@implementation musza byc w globalnym zakresie")

    def test_macos_info_plist_mikrofon_i_cmake_embed(self):
        plist = self.read("Info.plist")
        self.assertIn("NSMicrophoneUsageDescription", plist)
        self.assertIn("CFBundleIdentifier", plist)
        cm = self.read("CMakeLists.txt")
        self.assertIn("gui_window_mac.mm", cm)
        self.assertIn("WEBKIT_FRAMEWORK", cm)
        self.assertIn("sectcreate", cm)
        self.assertIn("Info.plist", cm)

    def test_windows_host_webview2_topmost_hide_permission_eval(self):
        s = self.read("gui_window_win.cpp")
        self.assertIn("arkszept_webview_main", s)
        self.assertIn("WebView2.h", s)
        self.assertIn("WS_EX_TOPMOST", s)
        self.assertIn("WM_CLOSE", s)
        self.assertIn("SW_HIDE", s)
        self.assertIn("PermissionRequested", s)
        self.assertIn("COREWEBVIEW2_PERMISSION_STATE_ALLOW", s)
        self.assertIn("ExecuteScript", s)
        self.assertIn("WebView2Loader.dll", s)
        self.assertIn("LoadLibrary", s)
        self.assertIn('rfind("http://127.0.0.1:", 0)', s)

    def test_mingw_eventtoken_shim_definiuje_typ_samodzielnie(self):
        s = self.read("win_compat/EventToken.h")
        self.assertIn("struct EventRegistrationToken", s)
        self.assertIn("__eventtoken_h__", s)
        self.assertNotIn("#include", s,
                         "shim nie moze includowac eventtoken.h (na NTFS includowalby sam siebie)")

    def test_macos_ocena_js_bez_blokow_przez_script_message_handler(self):
        s = self.read("gui_window_mac.mm")
        self.assertIn("WKScriptMessageHandler", s)
        self.assertIn("didReceiveScriptMessage", s)
        self.assertIn('addScriptMessageHandler:msgHandler name:@"arkszeptEval"', s)
        self.assertIn('removeScriptMessageHandlerForName:@"arkszeptEval"', s)
        self.assertIn("window.webkit.messageHandlers.arkszeptEval.postMessage", s)
        self.assertIn("completionHandler:nil", s)
        self.assertNotIn("void (^completion", s,
                         "wynik oceny JS wraca przez WKScriptMessageHandler, nie przez blok")
        self.assertNotIn("completionHandler:^(", s)

    def test_cmake_windows_target_i_loader_dll(self):
        cm = self.read("CMakeLists.txt")
        self.assertIn("gui_window_win.cpp", cm)
        self.assertIn("WEBVIEW2_INCLUDE_DIR", cm)
        self.assertIn("WebView2Loader.dll", cm)
        self.assertIn("WEBVIEW2_LOADER_DLL", cm)
        self.assertIn("ole32", cm)
        self.assertIn("win_compat", cm)

    def test_gui_command_mac_i_win_tryb_window(self):
        s = self.read("gui_server.h")
        self.assertIn("arkszept_webview_main", s)
        self.assertIn("__APPLE__", s)
        self.assertIn("_WIN32", s)

    def test_workflow_windows_pakuje_loader_webview2(self):
        yml = (ROOT / ".github" / "workflows" / "helper-build.yml").read_text(
            encoding="utf-8")
        self.assertIn("WebView2Loader.dll", yml)

    def test_dokumentacja_opisuje_tryb_okna_wszystkich_systemow(self):
        doc = (ROOT / "docs" / "GUI-MOSTEK.md").read_text(encoding="utf-8")
        self.assertIn("WKWebView", doc)
        self.assertIn("WebView2", doc)
        self.assertIn("WebView2Loader.dll", doc)

    def test_linux_window_launcher_isolated_from_helper_media_libs(self):
        cm = self.read("CMakeLists.txt")
        self.assertIn("add_executable(arkszept-webview-window gui_window_launcher_linux.cpp)", cm)
        self.assertIn("target_link_libraries(arkszept-webview-window PRIVATE dl)", cm)
        self.assertNotIn("arkszept-webview-window PRIVATE ${ARKSZEPT_MEDIA_LIBRARIES}", cm)
        launcher = self.read("gui_window_launcher_linux.cpp")
        self.assertIn('"/proc/self/exe"', launcher)
        self.assertIn("lib/libarkszept_webview.so", launcher)
        self.assertIn("arkszept_webview_main", launcher)
        self.assertIn("dlopen", launcher)

    def test_linux_gui_window_execs_launcher_and_chmods_drop_in(self):
        s = self.read("gui_server.h")
        self.assertIn('"arkszept-webview-window"', s)
        self.assertIn("::execv(launcher.c_str(), execArgv.data())", s)
        self.assertIn("::chmod(launcher.c_str(), 0755)", s)
        self.assertIn('require(std::filesystem::is_regular_file(launcher)', s)

    def test_window_startup_failure_bridged_to_ui_inbox(self):
        wm = self.read("gui_window_manager.h")
        self.assertIn("onError", wm)
        self.assertIn("errorReported_", wm)
        self.assertIn("reportStartupFailure", wm)
        self.assertIn("closingSinceMs_", wm)
        gs = self.read("gui_server.h")
        self.assertIn('type\\":\\"window-error', gs)
        self.assertIn("windows.onError", gs)

    def test_linux_window_default_geometry_dargoth_workarea(self):
        s = self.read("gui_window_linux.cpp")
        self.assertIn("gdk_monitor_get_workarea", s)
        self.assertIn("0.85", s)
        self.assertIn("1000", s)
        self.assertIn("650", s)
        self.assertIn("gtk_window_set_default_size(GTK_WINDOW(g_state.window),", s)

    def test_linux_window_show_window_raises_and_grabs_focus_and_keep_above(self):
        s = self.read("gui_window_linux.cpp")
        start = s.index("void showWindow(GtkWidget* win)")
        end = s.index("void hideWindow(", start)
        body = s[start:end]
        self.assertIn("gtk_window_set_keep_above", body)
        self.assertIn("gdk_window_raise", body)
        self.assertIn("gtk_widget_grab_focus", body)
        self.assertIn('outLine("visible")', body)
        self.assertIn('outLine("focused")', body)

    def test_linux_window_x11_backend_with_fallback_for_wayland_keep_above(self):
        s = self.read("gui_window_linux.cpp")
        self.assertIn('gdk_set_allowed_backends("x11")', s)
        self.assertIn('gdk_set_allowed_backends(NULL)', s)
        self.assertGreaterEqual(s.count("gtk_init_check("), 2)

    def test_windows_host_konwersje_utf_bez_przelewu_bufora(self):
        s = self.read("gui_window_win.cpp")
        self.assertIn("std::string out(static_cast<size_t>(needed), '\\0');", s)
        self.assertIn("std::wstring out(static_cast<size_t>(needed), L'\\0');", s)
        self.assertNotIn("std::string out(static_cast<size_t>(needed - 1)", s)
        self.assertNotIn("std::wstring out(static_cast<size_t>(needed - 1)", s)
        self.assertEqual(s.count("out.resize(static_cast<size_t>(needed - 1));"), 2)

    def test_windows_host_blad_eval_podaje_kod_hresult(self):
        s = self.read("gui_window_win.cpp")
        self.assertIn("std::string hresultHex(HRESULT hr)", s)
        self.assertIn('jsonErrorWithHresult("eval-submit-failed", hr)', s)
        self.assertIn('jsonErrorWithHresult("native-eval-error", errorCode)', s)

    def test_windows_host_com_utrzymuje_referencje_i_sprawdza_navigate(self):
        s = self.read("gui_window_win.cpp")
        self.assertIn("g_app->env = result;\n    result->AddRef();", s,
                      "env przekazane do wywolania zwrotnego musi dostac AddRef przed zachowaniem wskaznika")
        self.assertIn("g_app->controller = result;\n    result->AddRef();", s,
                      "controller musi dostac AddRef, inaczej zwalnia go po powrocie z Invoke i zamyka WebView")
        self.assertGreaterEqual(s.count("AddRef();"), 7,
                                "kazde QueryInterface zwracajace sukces musi wolac AddRef")
        self.assertIn("HRESULT navHr = g_app->webview->Navigate(g_app->url.c_str());", s)
        self.assertIn("Navigate nie powiodl sie", s)


    def test_linux_window_webaudio_autoplay_policy_allow(self):
        s = self.read("gui_window_linux.cpp")
        self.assertIn("WEBKIT_TYPE_WEBSITE_POLICIES", s)
        self.assertIn('"autoplay", WEBKIT_AUTOPLAY_ALLOW', s)
        self.assertIn('"website-policies"', s)
        self.assertIn("g_object_unref(autoplayPolicies)", s)

    def test_windows_host_webview2_autoplay_browser_arguments(self):
        s = self.read("gui_window_win.cpp")
        self.assertIn('"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"', s)
        self.assertIn("--autoplay-policy=no-user-gesture-required", s)
        self.assertIn("SetEnvironmentVariableW", s)
        set_idx = s.index("SetEnvironmentVariableW")
        call_idx = s.index("createEnv(nullptr")
        self.assertLess(set_idx, call_idx, "ustawienie env musi nastapic przed createEnv")


if __name__ == "__main__":
    unittest.main()
