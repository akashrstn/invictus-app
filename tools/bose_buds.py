"""Read and change settings on Bose QuietComfort Ultra Earbuds (1st gen) from Windows.

    python bose_buds.py read             read every known setting, change nothing
    python bose_buds.py touch off|on     every touch control on both earbuds
    python bose_buds.py pause off|on     auto play/pause when an earbud goes in or out
    python bose_buds.py restore          put touch and auto-pause back as first found

Needs Python 3.10+ and earbuds paired to this PC. If they were renamed, give the name:
    set BOSE_BUDS_NAME=All Stars
 No other packages, no internet.
Close the Bose app on the phone first: the earbuds may accept one controller at a time.

It only sends reads and the two switches above, which the earbuds store themselves.
It never touches firmware. Before the first change it saves what it found to
bose_buds_backup.json beside this file.

Protocol facts: github.com/depau/bosectl-android and github.com/Omega-Destroyer/PairFree
(docs only, tested there on other Bose models, not on this one).
"""
import json
import os
import socket
import sys
import time
from pathlib import Path

PRODUCT = "4072"  # QuietComfort Ultra Earbuds, 1st gen
CHANNELS = (2, 8, 9, 1, 14)  # the channel for this model is undocumented, so try the known ones
BACKUP = Path(__file__).with_name("bose_buds_backup.json")
GET, SETGET, STATUS, ERROR = 1, 2, 3, 4

IN_EAR, AUTO_PAUSE, TOUCH = (1, 16), (1, 24), (1, 34)
READS = {
    (0, 5): "Firmware", (1, 2): "Name", (2, 2): "Battery", (1, 3): "Voice prompts",
    (1, 4): "Standby timer", (1, 5): "Noise cancelling level", (1, 7): "Tone (EQ)",
    (1, 9): "Hold shortcuts", (1, 10): "Two devices at once", (1, 11): "Hear your own voice on calls",
    (1, 13): "Conversation mode", IN_EAR: "In-ear detection", (1, 20): "Turn off when still",
    AUTO_PAUSE: "Auto play/pause", (1, 27): "Auto answer", (1, 28): "Volume control method",
    (1, 29): "Transparency with one bud in", (1, 32): "Auto volume", TOUCH: "Touch controls",
    (1, 37): "LE Audio", (5, 7): "Audio delay", (5, 15): "Immersive audio",
    (31, 2): "Mode features", (31, 3): "Current mode", (31, 8): "Favourite modes",
    (31, 10): "Live noise settings",
}


class BudsError(Exception):
    pass


class Link:
    """One request at a time. Packets are: block, function, operator, length, payload."""

    def __init__(self, sock):
        self.sock, self.buf = sock, b""

    def _packet(self, deadline):
        while len(self.buf) < 4 or len(self.buf) < 4 + self.buf[3]:
            left = deadline - time.monotonic()
            if left <= 0:
                return None
            self.sock.settimeout(left)
            try:
                data = self.sock.recv(1024)
            except TimeoutError:
                return None
            if not data:
                raise BudsError("The earbuds closed the connection.")
            self.buf += data
        end = 4 + self.buf[3]
        packet, self.buf = self.buf[:end], self.buf[end:]
        return (packet[0], packet[1]), packet[2] & 0x0F, packet[4:]

    def ask(self, address, operator=GET, payload=b"", wait=2.0):
        """Every value the earbuds give for this setting; [] if they lack it or stay silent."""
        self.sock.sendall(bytes([*address, operator, len(payload)]) + payload)
        values, deadline = [], time.monotonic() + wait
        while (packet := self._packet(deadline)) is not None:
            got, op, data = packet
            if got != address:
                continue  # an unasked update about something else
            if op == ERROR:
                if operator == SETGET:
                    raise BudsError(f"The earbuds refused the change (error {data.hex()}).")
                return values
            if op == STATUS:
                values.append(data)
                deadline = time.monotonic() + 0.4  # shortcuts answer once per earbud
        return values


NAMES = tuple(n.lower() for n in ("Bose", os.environ.get("BOSE_BUDS_NAME", "")) if n)


def paired_bose():
    """(address, name) of paired Bluetooth devices with Bose in the name, from the registry."""
    import winreg
    found = []
    root = r"SYSTEM\CurrentControlSet\Services\BTHPORT\Parameters\Devices"
    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, root) as devices:
        for i in range(winreg.QueryInfoKey(devices)[0]):
            mac = winreg.EnumKey(devices, i)
            with winreg.OpenKey(devices, mac) as device:
                try:
                    raw = winreg.QueryValueEx(device, "Name")[0]
                except FileNotFoundError:
                    continue
            name = raw.rstrip(b"\0").decode("utf-8", "replace")
            if any(word in name.lower() for word in NAMES):
                found.append((":".join(mac[j:j + 2] for j in range(0, 12, 2)), name))
    return found


def connect():
    devices = paired_bose()
    if not devices:
        raise BudsError("No paired device has Bose or BOSE_BUDS_NAME in its name. Pair the earbuds in Windows Bluetooth settings, or set BOSE_BUDS_NAME to their name.")
    seen = []
    for mac, name in devices:
        for channel in CHANNELS:
            sock = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM)
            sock.settimeout(8)
            try:
                sock.connect((mac, channel))
                link = Link(sock)
                product = link.ask((0, 3))
            except (OSError, BudsError) as error:
                seen.append(f"{name}, channel {channel}: {error}")
                sock.close()
                continue
            if product and product[0][:2].hex() == PRODUCT:
                print(f"Connected to {name} on channel {channel}.")
                return link
            seen.append(f"{name}, channel {channel}: " + (f"product {product[0].hex()}" if product else "no answer"))
            sock.close()
    raise BudsError("Could not reach the earbuds' control channel.\n  " + "\n  ".join(seen))


def read_all(link):
    return {f"{a}.{b}": [v.hex() for v in link.ask((a, b))] for a, b in READS}


def one(link, address):
    values = link.ask(address)
    return values[0] if values else None


def write(link, address, payload):
    link.ask(address, SETGET, payload)
    return one(link, address)


def set_touch(link, on):
    if one(link, TOUCH) is None:
        raise BudsError("These earbuds do not have the touch switch on this firmware. Nothing was changed.")
    if write(link, TOUCH, bytes([on])) != bytes([on]):
        raise BudsError("The touch switch did not keep the new value.")


def set_pause(link, on):
    """Models use one of two settings for this, so change whichever the earbuds have."""
    changed = False
    if one(link, AUTO_PAUSE) is not None:
        if write(link, AUTO_PAUSE, bytes([on])) != bytes([on]):
            raise BudsError("Auto play/pause did not keep the new value.")
        changed = True
    in_ear = one(link, IN_EAR)
    # byte 0: bit 0 detection on, bit 1 can auto-pause. byte 1: bit 0 auto-pause is on.
    if in_ear and len(in_ear) >= 2 and in_ear[0] & 2:
        actions = (in_ear[1] & 0b110) | on
        after = write(link, IN_EAR, bytes([in_ear[0] & 1, actions]))
        if not after or len(after) < 2 or after[1] & 1 != on:
            raise BudsError("In-ear auto-pause did not keep the new value.")
        changed = True
    if not changed:
        raise BudsError("These earbuds do not have an auto-pause switch here. Nothing was changed.")


def backup(link):
    if not BACKUP.exists():
        BACKUP.write_text(json.dumps(read_all(link), indent=2))
        print(f"Saved the original settings to {BACKUP}")


def restore(link):
    if not BACKUP.exists():
        raise BudsError("There is no backup, so nothing has been changed by this tool.")
    saved = json.loads(BACKUP.read_text())
    for address in (TOUCH, AUTO_PAUSE, IN_EAR):
        values = saved.get(f"{address[0]}.{address[1]}")
        if not values:
            continue
        old = bytes.fromhex(values[0])
        payload = bytes([old[0] & 1, old[1] & 0b111]) if address == IN_EAR else old[:1]
        if write(link, address, payload) != old:
            raise BudsError(f"{READS[address]} did not go back to its original value.")


def show(values):
    for (a, b), label in READS.items():
        found = values[f"{a}.{b}"]
        text = " | ".join(found) or "no answer"
        if found and (a, b) in ((0, 5), (1, 2)):
            text = bytes.fromhex(found[0]).lstrip(b"\0").decode("utf-8", "replace")
        elif found and (a, b) in (TOUCH, AUTO_PAUSE):
            text = "on" if int(found[0][:2], 16) & 1 else "off"
        print(f"  {label:32} [{a}.{b}]  {text}")


def main(args, open_link=connect):
    switches = {"touch": set_touch, "pause": set_pause}
    if args not in (["read"], ["restore"]) and not (
            len(args) == 2 and args[0] in switches and args[1] in ("on", "off")):
        print(__doc__)
        return 2
    try:
        link = open_link()
        try:
            if args[0] == "read":
                show(read_all(link))
            elif args[0] == "restore":
                restore(link)
                print("Done: touch and auto-pause are back as first found.")
            else:
                backup(link)
                switches[args[0]](link, int(args[1] == "on"))
                print(f"Done and read back: {args[0]} is {args[1]}.")
        finally:
            link.sock.close()
    except (BudsError, OSError) as error:
        print(f"Stopped: {error}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
