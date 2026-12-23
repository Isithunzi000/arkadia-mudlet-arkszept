"""Kontrakt natywnego E2E okna webview; wykonanie wymaga prawdziwego Mudleta 5.1.1."""
import ast
import configparser
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
NATIVE = ROOT / "tests" / "native"


class NativeE2EContractTest(unittest.TestCase):
    def test_native_files_exist_and_geyser_modes_removed(self):
        for name in ("run_native.py", "runner.lua", "fake_arkadia.py"):
            self.assertTrue((NATIVE / name).is_file(), f"brak tests/native/{name}")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for obsolete in ("--ui-smoke", "--ui-conversation", "--ui-ptt", "--record-fault"):
            self.assertNotIn(obsolete, orchestrator)

    def test_runner_installs_mpackage_and_checks_console_and_alias(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        for marker in (
            "installPackage(packagePath)", "sysInstallPackage", "sysLoadEvent",
            "sysConnectionEvent", "gmcp", "local function pollReady()",
            "tempTimer(0.1, pollReady)", "pollReady()\n    tick()",
            "expandAlias(argument)", "getLines", "deleteLine",
            "elseif action == \"close\" then", 'action == "wait_deleted"',
            'action == "expect_console_lacks"', 'action == "alias"',
        ):
            self.assertIn(marker, runner)
        close = runner[runner.index('elseif action == "close" then'):]
        self.assertLess(close.index("_G.__cov_flush()"), close.index("closeMudlet()"))
        self.assertNotIn("wiring", runner)
        self.assertNotIn("ios_preview", runner)

    def test_fake_server_and_runner_use_real_char_info_gmcp(self):
        fake = (NATIVE / "fake_arkadia.py").read_text(encoding="utf-8")
        self.assertIn("Char.Info {", fake)
        self.assertNotIn("Char.Name {", fake)
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        self.assertIn("charMod.Info.name", runner)
        self.assertIn("READY gmcp.Char.Info=", runner)

    def test_native_workflow_uses_pinned_mudlet_and_local_gate(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("Mudlet-5.1.1-linux-x64.AppImage.tar", workflow)
        self.assertIn("SHA256SUMS.txt", workflow)
        self.assertIn("sha256sum -c", workflow)
        self.assertIn("xvfb-run", workflow)
        self.assertIn("libopengl0", workflow)
        self.assertIn("libegl1", workflow)
        self.assertIn("libgl1", workflow)
        self.assertIn("libwebkit2gtk-4.1", workflow)
        self.assertIn("xdotool", workflow)
        self.assertIn("tests/test_native_e2e.py", workflow)
        self.assertIn("ARKSZEPT_MUDLET_BINARY", workflow)
        self.assertIn("scripts/build_xml.py", workflow)
        self.assertIn("scripts/validate_xml.py", workflow)
        self.assertIn("rm -rf helper-artifacts/linux-x86_64", workflow)
        self.assertIn("helper/ha0/fetch_deps.py", workflow)
        self.assertIn("cmake --build", workflow)
        self.assertIn("scripts/bundle_helper.py", workflow)
        self.assertIn("helper-artifacts/linux-x86_64", workflow)
        self.assertIn('arkszept-audio" probe', workflow)
        # .mpackage budowane PO spakowaniu swiezego helpera, zawiera lib/libarkszept_webview.so.
        self.assertIn("scripts/build_mpackage.py", workflow)
        self.assertLess(workflow.index("python3 scripts/bundle_helper.py"),
                        workflow.index("python3 scripts/build_mpackage.py"))
        self.assertIn("-DARKSZEPT_TEST_HOOKS=OFF", workflow)
        self.assertNotIn("-DARKSZEPT_TEST_HOOKS=ON", workflow)
        self.assertIn("git config --global core.autocrlf false", workflow)
        self.assertLess(workflow.index("git config --global core.autocrlf false"),
                        workflow.index("actions/checkout@"))
        for obsolete in ("--ui-smoke", "--ui-conversation", "--ui-ptt", "--record-fault"):
            self.assertNotIn(obsolete, workflow)

    def test_native_workflow_triggers_also_on_gui_sources(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        self.assertIn('- "gui/**"', workflow)

    def test_restart_marker_has_one_shared_path(self):
        runner = (NATIVE / "runner.lua").read_text(encoding="utf-8")
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn('self.control / "expect-restart"', orchestrator)
        self.assertIn('root .. "/expect-restart"', runner)
        self.assertNotIn('control .. "/expect-restart"', runner)

    def test_orchestrator_covers_window_ptt_crypto_and_restart(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        for marker in (
            '"/window/eval"', "def run_window_lifecycle", "def run_ptt_chain",
            "def run_pair_and_crypto", "def run_restart_persistence",
            "send_wm_delete_message", "WM_DELETE_WINDOW", '"keydown", "F5"', '"keyup", "F5"',
            "setVoiceBind", "setVoicePtt", "123ABD", "K9SecretPlainAlpha",
            "K9PostRestartBeta", "ARKSZEPT_WINDOW_EVAL",
        ):
            self.assertIn(marker, orchestrator)

    def test_native_prepare_profiles_disables_mudlet_auto_download(self):
        from tests.native.run_native import NativeRun

        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary) / "home"
            settings = home / ".config" / "mudlet" / "Mudlet.ini"
            settings.parent.mkdir(parents=True)
            settings.write_text("[General]\ninterfaceLanguage=en_GB\n", "ascii")
            runner = object.__new__(NativeRun)
            runner.home = home
            runner.control = Path(temporary) / "control"
            runner.profiles = ("F9A-Alice",)
            runner.package_name = "arkadia_mudlet_arkszept.mpackage"

            runner.prepare_profiles(36349)
            runner.prepare_profiles(36349)

            parser = configparser.ConfigParser()
            with settings.open("r", encoding="utf-8") as source:
                parser.read_file(source)
            self.assertFalse(parser["DBLSQD"].getboolean("autoDownload"))
            self.assertEqual(parser["General"]["interfaceLanguage"], "en_GB")
            self.assertEqual(parser.sections().count("DBLSQD"), 1)
            self.assertIn("interfaceLanguage", settings.read_text("utf-8"))

    def test_start_mudlet_exports_window_eval_and_shares_display(self):
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        with tempfile.TemporaryDirectory() as temporary:
            work = Path(temporary)
            control = work / "control"
            control.mkdir()
            for role in ("Alice", "Bob"):
                (control / f"{role}.ready").write_text("ready\n")
            runner.mudlet = Path("/fake/mudlet")
            runner.home = work / "home"
            runner.control = control
            runner.work = work
            runner.profiles = ("F9A-Alice", "F9A-Bob")
            runner.phase = "initial"
            runner.direct_display = True
            runner.processes = {}
            proc = Mock()
            proc.poll.return_value = None
            with patch("tests.native.run_native.subprocess.Popen", return_value=proc) as popen:
                runner.start_mudlet()
            self.assertEqual(popen.call_count, 2)
            for call_obj in popen.call_args_list:
                args = call_obj.args[0]
                self.assertEqual(Path(args[0]), Path("/fake/mudlet"))
                self.assertNotIn("xvfb-run", args)
                env = call_obj.kwargs["env"]
                self.assertEqual(env["ARKSZEPT_WINDOW_EVAL"], "1")
                self.assertEqual(env["HOME"], str(work / "home"))

    def test_find_helper_pid_matches_token_argument_exactly(self):
        from tests.native.run_native import NativeRun

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for pid, argv in (
                (111, ["arkszept-audio", "gui", "serve", "--token", "tok-abc"]),
                (222, ["arkszept-audio", "gui", "window", "--token", "tok-abc"]),
                (333, ["arkszept-audio", "gui", "serve", "--token", "tok-abc-extra"]),
            ):
                d = root / str(pid)
                d.mkdir()
                (d / "cmdline").write_bytes(b"\0".join(a.encode() for a in argv) + b"\0")
            runner = object.__new__(NativeRun)
            self.assertEqual(runner.find_helper_pid("tok-abc", root), 111)
            self.assertIsNone(runner.find_helper_pid("missing", root))

    def test_prepare_profiles_places_profiles_in_platform_config_root(self):
        from tests.native.run_native import NativeRun, IS_MACOS

        with tempfile.TemporaryDirectory() as temporary:
            base = Path(temporary)
            runner = object.__new__(NativeRun)
            runner.home = base / "home"
            runner.control = base / "control"
            runner.control.mkdir()
            runner.profiles = ("F9A-Alice",)
            runner.package_name = "arkadia_mudlet_arkszept.mpackage"

            runner.prepare_profiles(40123)
            legacy_cfg = runner.home / ".config" / "mudlet"
            self.assertTrue((legacy_cfg / "Mudlet.ini").is_file())
            if IS_MACOS:
                target_root = runner.home / "mudlet-data"
                marker = legacy_cfg / "portable.txt"
                self.assertTrue(marker.is_file())
            else:
                target_root = legacy_cfg
                self.assertFalse((legacy_cfg / "portable.txt").exists(),
                                 "bez portable.txt na Linux i Windows")
            self.assertTrue((target_root / "profiles" / "F9A-Alice" / "current"
                             / "2026-10-27#00-00-00.xml").is_file())

    def test_write_command_file_atomically_replaces_existing_command(self):
        from tests.native.run_native import write_command_file

        with tempfile.TemporaryDirectory() as temporary:
            target = Path(temporary) / "Alice.command"
            target.write_text("old-1 close\n", "utf-8")
            write_command_file(target, "new-2 alias /arkszept\n")
            self.assertEqual(target.read_text("utf-8"), "new-2 alias /arkszept\n")
            self.assertFalse(Path(str(target) + ".tmp").exists())

    def test_native_workflow_has_real_windows_and_macos_legs(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        for marker in ("windows-latest", "macos-15", "macos-15-intel",
                       "Mudlet-5.1.1-windows-64-installer.exe", "Mudlet-5.1.1-arm64.dmg",
                       "Natywne E2E okna webview na Windows i macOS"):
            self.assertIn(marker, workflow)
        self.assertNotIn("-DARKSZEPT_TEST_HOOKS=ON", workflow)
        self.assertIn("git config --global core.autocrlf false", workflow)
        self.assertLess(workflow.index("git config --global core.autocrlf false"),
                        workflow.index("actions/checkout@"))

    def test_native_workflow_linux_kroki_ograniczone_i_swiezy_helper_windows(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        blocks = workflow.split("\n      - name: ")[1:]
        self.assertTrue(blocks)
        xvfb_blocks = [b for b in blocks if "xvfb-run" in b]
        self.assertTrue(xvfb_blocks)
        for block in xvfb_blocks:
            self.assertIn("if: runner.os == 'Linux'", block.split("\n", 6)[0] + "\n" + "\n".join(block.splitlines()[:8]),
                          "krok xvfb-run musi byc tylko na Linux: " + block.splitlines()[0])
        win_build_idx = workflow.find("rm -rf helper-artifacts/windows-x86_64")
        self.assertGreater(win_build_idx, 0, "brak czystej podmiany helper-artifacts/windows-x86_64")
        self.assertIn("vcpkg install", workflow)
        self.assertIn("x64-mingw-dynamic", workflow)
        nonlinux_pkg_idx = workflow.index("      - name: Paczki ze zrodel (mpackage z pomocnikiem dla platformy)")
        self.assertLess(win_build_idx, nonlinux_pkg_idx,
                        "helper Windows ze zrodel musi powstac przed budowa mpackage")

    def test_mac_f5_uzywa_stalego_zrodla_hid_dla_down_i_up(self):
        from unittest.mock import Mock, patch
        import tests.native.run_native as rn
        cg = Mock()
        cf = Mock()
        cg.CGEventSourceCreate.return_value = 0x1234
        cg.CGEventCreateKeyboardEvent.return_value = 0x5678
        old = getattr(rn, "_MAC_F5_SOURCE", None)
        rn._MAC_F5_SOURCE = None
        try:
            with patch.object(rn, "_mac_quartz", return_value=(cg, cf)):
                rn.mac_key_f5(True)
                rn.mac_key_f5(False)
            cg.CGEventSourceCreate.assert_called_once_with(1)
            calls = cg.CGEventCreateKeyboardEvent.call_args_list
            self.assertEqual(len(calls), 2)
            self.assertEqual(calls[0].args[0], 0x1234)
            self.assertEqual(calls[1].args[0], 0x1234)
            self.assertEqual(cg.CGEventPost.call_count, 2)
        finally:
            rn._MAC_F5_SOURCE = old

    def test_window_process_windows_pomija_potomka_bez_okna(self):
        from unittest.mock import patch
        from tests.native.run_native import NativeRun
        runner = object.__new__(NativeRun)
        runner.bridge_info = lambda role: {"token": "tok-test"}
        with patch("tests.native.run_native.IS_WINDOWS", True), \
             patch.object(runner, "find_helper_pid", return_value=100), \
             patch("tests.native.run_native.child_pids", return_value=[111, 222]), \
             patch("tests.native.run_native.pid_running", return_value=True), \
             patch("tests.native.run_native.win_top_windows",
                   side_effect=lambda pid, vis: [555] if pid == 222 else []):
            self.assertEqual(runner.window_process("Alice", timeout=2), (100, 222))

    def test_ptt_hold_covers_multiple_poll_ticks_and_reports_log(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn("time.sleep(1.2)", orchestrator)
        self.assertNotIn("time.sleep(0.45)", orchestrator)
        self.assertIn("__pttLog=", orchestrator)

    def test_linux_apt_step_ma_timeouty_i_ponowienia_z_nowym_polaczeniem(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        blocks = workflow.split("\n      - name: ")[1:]
        apt_blocks = [b for b in blocks if "apt_guard update" in b]
        self.assertEqual(len(apt_blocks), 1)
        blk = apt_blocks[0]
        self.assertIn("Acquire::http::Timeout=20", blk)
        self.assertIn("Acquire::Retries=", blk)
        self.assertIn("timeout -k 10", blk)
        self.assertIn("timeout-minutes: 12", blk.splitlines()[0] + "\n" + "\n".join(blk.splitlines()[1:8]))

    def test_native_close_accepts_clean_exit_before_done_file(self):
        from unittest.mock import Mock, patch
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.roles = ["Bob"]
        process = Mock()
        process.pid = 4243
        process.poll.return_value = 0
        process.returncode = 0
        process.wait.return_value = 0
        runner.command = Mock(side_effect=RuntimeError("Mudlet Bob zakonczyl sie podczas close, RC=0"))
        runner.processes = {"Bob": process}
        with patch("tests.native.run_native.terminate_process_tree") as term:
            runner.close()
        self.assertEqual(runner.processes, {})
        term.assert_not_called()

        runner2 = object.__new__(NativeRun)
        runner2.roles = ["Bob"]
        p2 = Mock()
        p2.pid = 4244
        p2.poll.return_value = None
        runner2.command = Mock(side_effect=RuntimeError("inny blad okna"))
        runner2.processes = {"Bob": p2}
        with self.assertRaises(RuntimeError):
            runner2.close()

    def test_windows_download_mudlet_ma_retry_ssl_i_stop_po_bledzie_curl(self):
        workflow = (ROOT / ".github" / "workflows" / "native-e2e.yml").read_text(encoding="utf-8")
        blocks = workflow.split("\n      - name: ")[1:]
        win_blocks = [b for b in blocks if "Mudlet-5.1.1-windows-64-installer.exe" in b or "$asset = \"${{ matrix.mudlet_asset }}\"" in b and "7z.exe" in b]
        self.assertEqual(len(win_blocks), 1)
        blk = win_blocks[0]
        self.assertIn("--ssl-no-revoke", blk)
        self.assertIn("--retry-all-errors", blk)
        self.assertIn("$PSNativeCommandUseErrorActionPreference = $true", blk)

    def test_native_runner_uses_real_panel_composer_dom(self):
        import ast as _ast
        source = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        tree = _ast.parse(source)
        cls = next((n for n in tree.body if isinstance(n, _ast.ClassDef) and n.name == "NativeRun"), None)
        self.assertIsNotNone(cls, "klasa NativeRun istnieje")
        methods = {n.name: n for n in cls.body if isinstance(n, _ast.FunctionDef)}
        self.assertIn("run_panel_dom_flow", methods,
                      "runner natywny musi miec metode DOM panelu run_panel_dom_flow")

        run_method = methods.get("run")
        self.assertIsNotNone(run_method)
        calls_run = [n for n in _ast.walk(run_method)
                     if isinstance(n, _ast.Call) and isinstance(n.func, _ast.Attribute)
                     and n.func.attr == "run_panel_dom_flow"]
        self.assertTrue(calls_run, "run() wywoluje self.run_panel_dom_flow()")

        fn = methods["run_panel_dom_flow"]
        js_strings = [n.value for n in _ast.walk(fn)
                      if isinstance(n, _ast.Constant) and isinstance(n.value, str)]
        blob = "\n".join(js_strings)
        for direct in (".sendText(", "logic.sendText", "logic.pair(", "logic.accept(", "logic.wipe("):
            self.assertNotIn(direct, blob, "krok DOM nie moze omijac UI przez " + direct)
        for marker in (".crow", ".bearer-chip", ".menu-item", ".composer textarea", ".send-btn",
                       ".gear-btn", ".bind-label"):
            self.assertIn(marker, blob, "scenariusz DOM uzywa selektora panelu " + marker)
        self.assertGreaterEqual(blob.count(".click()"), 4, "realne klikniecia DOM kontrolek panelu")
        self.assertIn("dispatchEvent", blob)
        self.assertIn("input", blob)
        self.assertIn("KeyboardEvent", blob)
        self.assertIn("Escape", blob)
        self.assertIn("Telepatia", blob)
        self.assertIn("DomPanelPlainOmega", blob)

    def test_native_scenario_covers_dziennik_sentlog(self):
        orchestrator = (NATIVE / "run_native.py").read_text(encoding="utf-8")
        self.assertIn("def run_dziennik_sentlog(self)", orchestrator)
        self.assertIn("self.run_dziennik_sentlog()", orchestrator)
        for marker in ("sentLogEntries", ".log-chip", ".log-overlay", "String.fromCharCode(347,263)"):
            self.assertIn(marker, orchestrator)

    def test_decode_eval_handles_json_and_plain_strings(self):
        from tests.native.run_native import NativeRun
        self.assertEqual(NativeRun._decode_eval('{"a":1}'), {"a": 1})
        self.assertEqual(NativeRun._decode_eval('"LiveBoria"'), "LiveBoria")
        self.assertEqual(NativeRun._decode_eval("LiveBoria"), "LiveBoria")
        self.assertEqual(NativeRun._decode_eval("true"), True)
        self.assertIsNone(NativeRun._decode_eval(None))

    def test_native_close_accepts_only_own_sigterm_after_acknowledged_close(self):
        import signal
        from unittest.mock import Mock, patch
        from tests.native.run_native import NativeRun

        runner = object.__new__(NativeRun)
        runner.roles = ["Alice"]
        runner.command = Mock(return_value="initial-018 OK close")
        process = Mock()
        process.pid = 4242
        process.wait.side_effect = [subprocess.TimeoutExpired("mudlet", 90), None]
        process.returncode = -signal.SIGTERM
        runner.processes = {"Alice": process}

        with patch("tests.native.run_native.terminate_process_tree") as term:
            runner.close()

        term.assert_called_once_with(process)
        self.assertEqual(runner.processes, {})
        runner.command.assert_called_once_with("Alice", "close", 30)

        unexpected = Mock()
        unexpected.wait.return_value = None
        unexpected.returncode = -signal.SIGTERM
        runner.processes = {"Alice": unexpected}
        runner.command.reset_mock()
        with patch("tests.native.run_native.terminate_process_tree") as unexpected_kill:
            with self.assertRaisesRegex(RuntimeError, "Mudlet Alice close RC=-15"):
                runner.close()
        unexpected_kill.assert_not_called()

    def test_eval_sync_raises_on_js_error_without_retrying(self):
        from tests.native.run_native import JsEvalError, NativeRun
        runner = object.__new__(NativeRun)
        runner.eval_seq = 0
        calls = []
        def fake_http(role, method, path, body=None, timeout=15):
            calls.append((method, body))
            if len(calls) == 1:
                return {"ok": True, "status": "submitted"}
            return {"ok": True, "status": "done", "result": '{"__error":"SyntaxError: Unexpected token"}'}
        runner.http_json = fake_http
        with self.assertRaises(JsEvalError):
            runner.eval_sync("Alice", "bad js", timeout=5)
        self.assertEqual(len(calls), 2, "blad JS zglaszany od razu bez petli retry")

    @unittest.skipUnless(os.environ.get("ARKSZEPT_MUDLET_BINARY"),
                         "wymaga sciezki do prawdziwego Mudleta 5.1.1")
    def test_native_mudlet_5_1_1(self):
        env = os.environ.copy()
        env["ARKSZEPT_NATIVE_E2E"] = "1"
        env["ARKSZEPT_WINDOW_EVAL"] = "1"
        result = subprocess.run(
            [sys.executable, str(NATIVE / "run_native.py"),
             "--mudlet", os.environ["ARKSZEPT_MUDLET_BINARY"],
             "--work-dir", str(Path(os.environ.get("RUNNER_TEMP", tempfile.gettempdir())) / "arkszept-native-webview")],
            cwd=ROOT, env=env, timeout=1200,
        )
        self.assertEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
