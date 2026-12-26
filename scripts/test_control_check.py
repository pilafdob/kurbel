"""Offline regression tests for the live driver's journal checks. No macOS input."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from scripts import control_check as driver


class RecordedAgent:
    def __init__(self, name, window, log, wrong_clip=False):
        self.name, self.window, self.log = name, window, log
        self.wrong_clip = wrong_clip

    def record(self, **row):
        with self.log.open("a") as out:
            print(json.dumps(row), file=out)

    def call(self, method, **args):
        if method == "screen_apps":
            return json.dumps([{"windows": [{"window": self.window, "size": [560, 498]}]}])
        if method == "screen_look":
            return 'e3 button "Add Marker" 65,194 110x28'
        if method == "screen_click":
            if args.get("ref") == "e3":
                self.record(event="button", count=1)
            elif args.get("reject") != "Another agent changed":
                raise AssertionError(args)
            return ""
        if method != "screen_drag" or args["window"] != self.window:
            raise AssertionError(args)
        x, y = args["from"]
        track = {60: 0, 148: 2}[y]
        clip = "wrong" if self.wrong_clip else self.name + str(1 + track * 3)
        self.record(event="clip moved", clip=clip, track=track, x=x-55+args["by"][0], moves=20)
        return "sent"


class JournalTests(unittest.TestCase):
    def replay(self, wrong=False):
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(StringIO()):
            logs = [Path(tmp) / name for name in "AB"]
            driver.exercise(RecordedAgent("A", 1, logs[0], wrong),
                            RecordedAgent("B", 2, logs[1]), [1, 2], logs)

    def test_expected_moves(self):
        self.replay()

    def test_crossed_clips_fail(self):
        with self.assertRaisesRegex(RuntimeError, "wrong"):
            self.replay(True)

    def test_imports_do_not_start_apps(self):
        import runpy
        with patch("subprocess.Popen", side_effect=AssertionError), patch("tempfile.mkdtemp", side_effect=AssertionError):
            for name in ("control_check", "studio_check", "live_check"):
                runpy.run_path(str(Path(__file__).with_name(name + ".py")))
