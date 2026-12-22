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


if __name__ == "__main__":
    unittest.main()
