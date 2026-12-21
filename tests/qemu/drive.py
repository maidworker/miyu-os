#!/usr/bin/env python3
import os
import socket
import subprocess
import sys
import time


class Monitor:
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX)
        for _ in range(100):
            try:
                self.s.connect(path)
                break
            except OSError:
                time.sleep(0.1)
        self.s.settimeout(2)
        self.read()

    def read(self):
        data = b""
        try:
            while True:
                chunk = self.s.recv(4096)
                if not chunk:
                    break
                data += chunk
                if data.rstrip().endswith(b"(qemu)"):
                    break
        except socket.timeout:
            pass
        return data.decode(errors="replace")

    def cmd(self, text):
        self.s.sendall(text.encode() + b"\n")
        return self.read()


def main():
    iso, outdir, mode = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(outdir, exist_ok=True)
    sock = os.path.join(outdir, "mon.sock")
    if os.path.exists(sock):
        os.remove(sock)
    args = ["qemu-system-x86_64", "-m", os.environ.get("QMEM", "512M"), "-cpu", "max", "-cdrom", iso, "-boot", "d", "-display", "none",
            "-vga", "std", "-serial", "file:" + os.path.join(outdir, "serial.log"), "-monitor", "unix:%s,server,nowait" % sock,
            "-no-reboot", "-d", "int,cpu_reset", "-D", os.path.join(outdir, "qemu.log")]
    if mode == "uefi":
        code = "/usr/share/OVMF/OVMF_CODE_4M.fd"
        vars_src = "/usr/share/OVMF/OVMF_VARS_4M.fd"
        vars_dst = os.path.join(outdir, "vars.fd")
        open(vars_dst, "wb").write(open(vars_src, "rb").read())
        args += ["-drive", "if=pflash,format=raw,readonly=on,file=" + code, "-drive", "if=pflash,format=raw,file=" + vars_dst]
    proc = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    mon = Monitor(sock)
    wait = float(sys.argv[4]) if len(sys.argv) > 4 else 12
    time.sleep(wait)
    steps = sys.argv[5:]
    mon.cmd("screendump %s" % os.path.join(outdir, "boot.ppm"))
    for i, step in enumerate(steps):
        op, _, arg = step.partition(":")
        if op == "key":
            mon.cmd("sendkey " + arg)
            time.sleep(0.6)
        elif op == "move":
            dx, dy = arg.split(",")
            mon.cmd("mouse_move %s %s" % (dx, dy))
            time.sleep(0.3)
        elif op == "click":
            mon.cmd("mouse_button 1")
            time.sleep(0.15)
            mon.cmd("mouse_button 0")
            time.sleep(0.6)
        elif op == "type":
            for ch in arg:
                keys = {" ": "spc", ".": "dot", "-": "minus"}
                mon.cmd("sendkey " + keys.get(ch, ch))
                time.sleep(0.12)
        elif op == "wait":
            time.sleep(float(arg))
        elif op == "shot":
            mon.cmd("screendump %s" % os.path.join(outdir, arg + ".ppm"))
            time.sleep(0.5)
    mon.cmd("quit")
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()


main()
