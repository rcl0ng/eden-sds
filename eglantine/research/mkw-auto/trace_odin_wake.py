"""Capture the first six-tick wait in Odin using the existing Eglantine debugger."""
import argparse
import json
import os
from pathlib import Path
import re
import socket
import struct
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

BEGIN = "        # BEGIN SDS Odin wake trace"
END = "        # END SDS Odin wake trace"
START = "        $runner = [Diagnostics.Process]::Start($info)"
DEBUG_SECTION = re.compile(r"(?im)^\[Debugging\][ \t]*\n(?P<body>.*?)(?=^\[|\Z)", re.S)
DEBUG_KEYS = re.compile(r"(?im)^[ \t]*(?:use_gdbstub|gdbstub_port)(?:\\default)?[ \t]*=[^\n]*(?:\n|\Z)")
PRESENT = re.compile(r"SDS Auto 10 trace: Present #(\d+) entered VI2, guest thread (\d+)")
WAIT = re.compile(r"\[\s*([\d.]+)\][^\n]*SDS Auto 10 trace: guest thread (\d+) enters wait for address [^\n]*?args (0x[0-9a-f]+)")
SIGNAL = re.compile(r"svc 0x35 in\s+t(\d+) \[0\]=(0x[0-9a-f]+)\b", re.I)
MARKER = re.compile(r"(?m)^" + re.escape(BEGIN) + r"\n[\s\S]*?^" + re.escape(END) + r"\n")


def read_text(path):
    data = path.read_bytes()
    return data.decode("utf-8-sig").replace("\r\n", "\n"), data


def atomic_text(path, text, original):
    if b"\r\n" in original:
        text = text.replace("\n", "\r\n")
    encoding = "utf-8-sig" if original.startswith(b"\xef\xbb\xbf") else "utf-8"
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as output:
        temp = Path(output.name)
        output.write(text.encode(encoding))
    try:
        if path.read_bytes() != original:
            raise RuntimeError(f"{path.name} changed during setup")
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def set_debug_options(text, settings):
    sections = list(DEBUG_SECTION.finditer(text))
    if len(sections) > 1:
        raise RuntimeError("Found more than one Debugging section in Odin's configuration")
    if not sections:
        return text.rstrip("\n") + "\n\n[Debugging]\n" + settings if settings else text
    body = sections[0].group("body")
    updated = DEBUG_KEYS.sub("", body)
    if updated and not updated.endswith("\n"):
        updated += "\n"
    start, end = sections[0].span("body")
    return text[:start] + settings + updated + text[end:]


def paths(root):
    sds = root / "SunshineDualScreen"
    user = root / "emulators" / "SDS-NX2-P1" / "user"
    return (sds / "Launch-Eglantine.ps1", user / "config" / "sdl2-config.ini",
            sds / "config" / "game.lock", user / "log" / "eglantine_log.txt",
            root / "SDS-backups" / "Odin-wake-trace")


def arm(root, port, frame_range):
    launcher, config, lock, _, backup = paths(root)
    backup.parent.mkdir(parents=True, exist_ok=True)
    with lock.open("a+b"):
        script, raw_script = read_text(launcher)
        ini, raw_ini = read_text(config)
        if backup.exists() or BEGIN in script or script.count(START) != 1:
            raise RuntimeError("Restore any previous wake trace first. Expected one SDS seat launch anchor.")
        if "# SDS Auto 10 FPS fallback" not in script:
            raise RuntimeError("Expected the installed Auto 10 launcher")
        changed_script = script.replace(
            START, f"{BEGIN}\n        if ($seat -eq 1) {{\n"
            f"            $info.EnvironmentVariables['EDEN_NX2_SVC_TRACE'] = '{frame_range}'\n"
            f"        }}\n{END}\n{START}", 1)
        changed_ini = set_debug_options(
            ini, f"use_gdbstub=true\nuse_gdbstub\\default=false\n"
                 f"gdbstub_port={port}\ngdbstub_port\\default=false\n")
        backup.mkdir()
        (backup / launcher.name).write_bytes(raw_script)
        (backup / config.name).write_bytes(raw_ini)
        try:
            atomic_text(launcher, changed_script, raw_script)
            atomic_text(config, changed_ini, raw_ini)
        except BaseException:
            restore(root, already_locked=True)
            raise


def restore(root, already_locked=False):
    launcher, config, lock, _, backup = paths(root)
    if not backup.is_dir():
        return
    if not already_locked:
        with lock.open("a+b"):
            restore(root, already_locked=True)
        return
    prior_ini, _ = read_text(backup / config.name)
    prior_section = DEBUG_SECTION.search(prior_ini)
    prior_settings = "".join(DEBUG_KEYS.findall(prior_section.group("body"))) if prior_section else ""
    if prior_settings and not prior_settings.endswith("\n"):
        prior_settings += "\n"
    script, raw_script = read_text(launcher)
    ini, raw_ini = read_text(config)
    changed, count = MARKER.subn("", script)
    if (BEGIN in script and count != 1) or count > 1:
        raise RuntimeError(f"Wake trace launcher marker is damaged. Original files are at {backup}.")
    atomic_text(launcher, changed, raw_script)
    atomic_text(config, set_debug_options(ini, prior_settings), raw_ini)
    backup.rename(backup.with_name(backup.name + "-" + time.strftime("%Y%m%d-%H%M%S")))
    print("Restored Odin's previous debugger settings and removed the temporary launcher trace.")


class Debugger:
    def __init__(self, connection):
        self.connection = connection
        self.reader = connection.makefile("rb")

    def send(self, command):
        data = command.encode("ascii")
        self.connection.sendall(b"$" + data + f"#{sum(data) & 255:02x}".encode("ascii"))

    def byte(self):
        value = self.reader.read(1)
        if not value:
            raise EOFError("Odin debugger disconnected")
        return value

    def receive(self):
        while self.byte() != b"$":
            pass
        data = bytearray()
        while (byte := self.byte()) != b"#":
            data.extend(byte)
            if len(data) > 0x10000:
                raise RuntimeError("Unexpectedly large debugger reply")
        checksum = self.byte() + self.byte()
        if (sum(data) & 255) != int(checksum, 16):
            raise RuntimeError("Debugger reply checksum mismatch")
        self.connection.sendall(b"+")
        return re.sub(rb"}(.)", lambda m: bytes([m[1][0] ^ 0x20]), data).decode("utf-8")

    def query(self, command):
        self.send(command)
        return self.receive()

    def transfer(self, name):
        chunks = []
        position = 0
        for _ in range(32):
            data = self.query(f"qXfer:{name}:read::{position:x},1000")
            if not data or data[0] not in "lm":
                raise RuntimeError(f"Could not read debugger {name}")
            chunks.append(data[1:])
            if data[0] == "l":
                return "".join(chunks)
            position += len(data[1:].encode("utf-8"))
        raise RuntimeError(f"Debugger {name} exceeded the snapshot limit")

    def register(self, number):
        data = self.query(f"p{number:x}")
        if not re.fullmatch(r"[a-fA-F0-9]{16}", data):
            raise RuntimeError(f"Could not read guest register {number}")
        return int.from_bytes(bytes.fromhex(data), "little")

    def memory(self, addr, size):
        data = self.query(f"m{addr:x},{size:x}")
        if not re.fullmatch(r"[a-fA-F0-9]+", data) or len(data) != size * 2:
            return None
        return bytes.fromhex(data)

    def thread_snapshot(self, thread):
        if self.query(f"Hg{thread:x}") != "OK":
            raise RuntimeError(f"Guest thread {thread} was not available")
        args = [hex(self.register(i)) for i in range(4)]
        fp, lr, sp, pc = [self.register(i) for i in (29, 30, 31, 32)]
        chain = []
        for _ in range(16):
            if fp < sp or fp > sp + 0x100000 or fp % 16:
                break
            data = self.memory(fp, 16)
            if data is None:
                break
            next_fp, caller = struct.unpack("<QQ", data)
            chain.append(hex(caller))
            if next_fp <= fp:
                break
            fp = next_fp
        return {"thread": thread, "pc": hex(pc), "lr": hex(lr), "sp": hex(sp),
                "x0_to_x3": args, "frame_chain_return_addresses": chain}

    def snapshot(self, thread, address, signalers):
        self.connection.sendall(b"\x03")
        stopped = self.receive()
        result = self.thread_snapshot(thread)
        value = self.memory(address, 4)
        threads = self.transfer("threads")
        producers = list(dict.fromkeys(signalers))
        try:
            thread_list = ET.fromstring(threads)
        except ET.ParseError:
            thread_list = ()
        for item in thread_list:
            if item.get("name") == "MainThread":
                producers.append(int(item.attrib["id"], 16))
        producers = [tid for tid in dict.fromkeys(producers) if tid != thread][:2]
        other_threads = []
        for tid in producers:
            try:
                other_threads.append(self.thread_snapshot(tid))
            except RuntimeError as error:
                other_threads.append({"thread": tid, "debugger_error": str(error)})
        return {**result, "stop_reply": stopped, "wait_address": hex(address),
                "wait_word": int.from_bytes(value, "little") if value is not None else None,
                "threads": threads, "modules": self.transfer("libraries"),
                "producer_threads": other_threads}

    def close(self):
        self.reader.close()
        self.connection.close()


def tail(path):
    try:
        with path.open("rb") as log:
            log.seek(max(0, path.stat().st_size - 2_000_000))
            return log.read().decode("utf-8", errors="replace")
    except FileNotFoundError:
        return ""


def capture(root, frame_range, port):
    _, _, _, log, backup = paths(root)
    identity = log.stat().st_mtime_ns if log.exists() else -1
    end = time.monotonic() + 900
    print("Start SDS with Odin hosting and K and Y on. Leave D off.")
    print("The helper will continue Odin from debugger startup, then capture its first stalled wait.")
    connection = None
    while connection is None and time.monotonic() < end:
        try:
            connection = socket.create_connection(("127.0.0.1", port), timeout=1)
        except OSError:
            time.sleep(0.5)
    if connection is None:
        raise RuntimeError("Odin's debugger did not start before the timeout")
    connection.settimeout(5)
    debugger = Debugger(connection)
    found = None
    connected_to_debugger = False
    try:
        if not debugger.query("?").startswith(("T", "S")):
            raise RuntimeError("The selected port did not reply as an Eglantine debugger")
        connected_to_debugger = True
        debugger.send("c")
        while time.monotonic() < end:
            result = tail(log)
            if log.exists() and log.stat().st_mtime_ns != identity:
                found = found or PRESENT.search(result)
            if found:
                present, thread = map(int, found.groups())
                waits = [m for m in WAIT.finditer(result) if int(m[2]) == thread]
                if waits:
                    wait = waits[-1]
                    time.sleep(1.25)
                    result = tail(log)
                    exited = re.finditer(
                        rf"\[\s*([\d.]+)\][^\n]*guest thread {thread} exits SVC 0x34\b", result
                    )
                    returned = any(float(m[1]) >= float(wait[1]) for m in exited)
                    address = int(wait[3], 16)
                    report = {"present": present, "thread": thread, "wait_address": hex(address),
                              "wait_returned": returned, "svc_trace_window": frame_range}
                    if not returned:
                        try:
                            signalers = [int(m[1]) for m in SIGNAL.finditer(result)
                                         if int(m[2], 16) == address]
                            report.update(debugger.snapshot(thread, address, signalers))
                        except (OSError, EOFError, RuntimeError) as error:
                            report["debugger_error"] = str(error)
                    report["relevant_odin_lines"] = [
                        line for line in tail(log).splitlines() if
                        "SDS Auto 10 trace:" in line or
                        (hex(address) in line and ("svc 0x34" in line or "svc 0x35" in line))
                    ][-100:]
                    out = backup.parent / ("SDS-Odin-Wake-" + time.strftime("%Y%m%d-%H%M%S") + ".json")
                    out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
                    print(f"Captured Odin's wait at {out}")
                    return
            time.sleep(0.5)
        raise RuntimeError("No six-tick address wait appeared before the timeout")
    finally:
        try:
            if connected_to_debugger:
                debugger.send("c")
        except OSError:
            pass
        debugger.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(r"D:\RetroBatLink"))
    parser.add_argument("--port", type=int, default=6471)
    parser.add_argument("--frames", default="3600:5300", help="SVC trace present-count window")
    parser.add_argument("--restore", action="store_true", help="Restore launch settings after both seats have closed")
    args = parser.parse_args()
    if os.name != "nt":
        parser.error("Run this helper on the Windows SDS host")
    if not 1024 <= args.port <= 65535 or not re.fullmatch(r"\d+:\d+", args.frames):
        parser.error("Use an unprivileged port and a start:end trace window")
    lo, hi = map(int, args.frames.split(":"))
    if lo > hi or hi - lo > 3000:
        parser.error("The trace window must be ascending and at most 3000 presents wide")
    try:
        if args.restore:
            restore(args.root)
        else:
            with socket.socket() as check_port:
                check_port.bind(("127.0.0.1", args.port))
            arm(args.root, args.port, args.frames)
            try:
                capture(args.root, args.frames, args.port)
            finally:
                try:
                    restore(args.root)
                except OSError:
                    print("Close both Eglantine windows, then rerun this command with --restore.")
    except (OSError, RuntimeError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
