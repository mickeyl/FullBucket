import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import monitor


def item(number="1.0.0", key="x_1_0_0_mac"):
    return {"id": "x", "packages": [monitor.MODERN, {"version": number, "key": key}]}


class MonitorTests(unittest.TestCase):
    def test_comparison(self):
        old = [item()]
        self.assertEqual(list(monitor.changes(old, old)), [])
        new = [item("1.0.1", "x_1_0_1_mac")]
        self.assertEqual(len(list(monitor.changes(old, new))), 1)
        self.assertIsNone(list(monitor.changes([], new))[0][-1])
        for bad in [[], [item("0.9.9")], [item("1.0.1")], [item(key="different_mac")]]:
            with self.assertRaises(ValueError):
                list(monitor.changes(old, bad))

    def test_notifications(self):
        with tempfile.TemporaryDirectory() as work, patch.object(monitor, "STATE", Path(work)), \
                patch.object(monitor, "mail") as send, patch.object(monitor, "scan") as scan:
            scan.side_effect = ["new", "new", ValueError("checksum"), ValueError("checksum"), ""]
            for expected in [1, 1, 2, 2, 3]:
                monitor.run()
                self.assertEqual(send.call_count, expected)
            self.assertIn("checksum", send.call_args_list[1].args[1])

    def test_failed_delivery_retries(self):
        with tempfile.TemporaryDirectory() as work, patch.object(monitor, "STATE", Path(work)), \
                patch.object(monitor, "mail", side_effect=[OSError(), None]) as send, \
                patch.object(monitor, "scan", return_value="new"):
            with self.assertRaises(OSError):
                monitor.run()
            monitor.run()
            self.assertEqual(send.call_count, 2)
