"""Runs the tool against pretend earbuds. python -m unittest test_bose_buds"""
import socket
import tempfile
import threading
import unittest
from pathlib import Path

import bose_buds as b


class Fake:
    """Answers like the documented protocol, one byte at a time, with stray updates mixed in."""

    def __init__(self, state, stubborn=False):
        self.state, self.stubborn, self.writes = state, stubborn, []

    def link(self):
        ours, theirs = socket.socketpair()
        threading.Thread(target=self.serve, args=(theirs,), daemon=True).start()
        return b.Link(ours)

    def serve(self, s):
        while head := s.recv(4):
            data = s.recv(head[3]) if head[3] else b""
            address = (head[0], head[1])
            out = bytes([2, 2, 3, 1, 50])  # unasked battery update
            if address not in self.state:
                out += bytes([*address, 4, 1, 4])
            else:
                if head[2] == b.SETGET:
                    self.writes.append((address, data))
                    if not self.stubborn:
                        old = self.state[address][0]
                        new = bytes([old[0] & 0xFE | data[0], data[1]]) if address == b.IN_EAR else data
                        self.state[address] = [new]
                for v in self.state[address]:
                    out += bytes([*address, 3, len(v)]) + v
            for byte in out:
                s.sendall(bytes([byte]))


class Tests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        b.BACKUP = Path(folder.name) / "backup.json"

    def fake(self, **k):
        return Fake({b.TOUCH: [b"\1"], b.AUTO_PAUSE: [b"\1"], b.IN_EAR: [b"\x0f\x07"],
                     (1, 9): [bytes.fromhex("030913000b4002"), bytes.fromhex("040911000b4002")]}, **k)

    def test_read_never_writes_and_gets_both_shortcuts(self):
        f = self.fake()
        self.assertEqual(b.main(["read"], f.link), 0)
        self.assertEqual(f.writes, [])
        self.assertEqual(len(f.link().ask((1, 9))), 2)

    def test_touch_off_then_restore(self):
        f = self.fake()
        self.assertEqual(b.main(["touch", "off"], f.link), 0)
        self.assertEqual(f.state[b.TOUCH], [b"\0"])
        self.assertEqual(b.main(["pause", "off"], f.link), 0)
        self.assertEqual(f.state[b.IN_EAR], [b"\x0f\x06"])  # the other in-ear actions stay on
        self.assertEqual(b.main(["restore"], f.link), 0)
        self.assertEqual(f.state, self.fake().state)

    def test_missing_switch_writes_nothing(self):
        f = Fake({})
        self.assertEqual(b.main(["touch", "off"], f.link), 1)
        self.assertEqual(f.writes, [])

    def test_ignored_write_is_reported(self):
        self.assertEqual(b.main(["touch", "off"], self.fake(stubborn=True).link), 1)


if __name__ == "__main__":
    unittest.main()
