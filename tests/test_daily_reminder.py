import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from tools.daily_reminder import event, send_once

SCRIPT = Path(__file__).resolve().parents[1] / "tools/daily_reminder.py"


class DailyTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.state = self.root / "state"
        self.adapter = self.root / "adapter"
        self.adapter.write_text('#!/bin/sh\ncat >> "$0.out"\n')
        self.adapter.chmod(0o700)
        self.out = self.root / "adapter.out"
        self.command = [sys.executable, str(SCRIPT), "--state-dir", str(self.state)]

    def test_default_only_prints(self):
        payload = json.loads(subprocess.check_output(self.command))
        self.assertEqual(payload, event(payload["date"]))
        self.assertFalse(self.state.exists())
        self.assertFalse(self.out.exists())

    def test_concurrent_runs_deliver_once(self):
        cmd = self.command + ["--adapter", str(self.adapter)]
        processes = [subprocess.Popen(cmd) for _ in range(3)]
        self.assertEqual([p.wait(timeout=10) for p in processes], [0, 0, 0])
        self.assertEqual(json.loads(self.out.read_bytes())["kind"], "daily")

    def test_failed_delivery_can_retry_and_next_day_can_send(self):
        first = event("2026-12-31")
        with self.assertRaises(subprocess.CalledProcessError):
            send_once(first, Path("/usr/bin/false"), self.state)
        self.assertFalse((self.state / "last-id").exists())
        send_once(first, self.adapter, self.state)
        send_once(first, self.adapter, self.state)
        second = event("2027-01-01")
        send_once(second, self.adapter, self.state)
        self.assertEqual([json.loads(s) for s in self.out.read_bytes().splitlines()], [first, second])
