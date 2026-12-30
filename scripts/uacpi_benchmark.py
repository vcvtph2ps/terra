#!/usr/bin/env python3
from __future__ import annotations

import argparse
import os
import platform
import re
import statistics
import subprocess
import sys
import tempfile
import time

import chariot_utils
import qemu
from make_image import IMAGE_DIR, build_image

ANSI_RE = re.compile(rb"\x1b\[[0-9;]*m")
SCORE_RE = re.compile(rb"avg\s+(\d+)/s")
OPS_RE = re.compile(rb"(\d+)\s+ops\s+in")
DONE_RE = re.compile(rb"namespace initialization done")


def image_name_for(cfg: qemu.Config) -> str:
    if cfg.uefi:
        firmware = "efi"
    elif cfg.arch == "riscv64":
        firmware = "opensbi"
    else:
        firmware = "bios"
    return f"{cfg.bootloader}-{cfg.arch}-{firmware}"


def build(cfg: qemu.Config, image_name: str, buildtype: str) -> None:
    print(f"==> building {buildtype} image '{image_name}'", flush=True)
    build_image(image_name, qemu.load_packages(cfg.arch), IMAGE_DIR, buildtype)


def parse_log(data: bytes) -> tuple[int | None, int | None, str]:
    text = ANSI_RE.sub(b"", data)

    score = int(m.group(1)) if (m := SCORE_RE.search(text)) else None
    ops = int(m.group(1)) if (m := OPS_RE.search(text)) else None

    line = ""
    for raw in text.splitlines():
        if b"AML blob" in raw:
            line = raw.decode(errors="replace").strip()
            break
    if not line:
        for raw in text.splitlines():
            if DONE_RE.search(raw):
                line = raw.decode(errors="replace").strip()
                break

    return score, ops, line


def boot_once(cmd: list[str], timeout: float) -> tuple[int | None, int | None, str]:
    project = chariot_utils.project_path()

    fd, log_path = tempfile.mkstemp(prefix="uacpi-bench-", suffix=".log")
    os.close(fd)

    proc = None
    try:
        with open(log_path, "wb") as log:
            proc = subprocess.Popen(
                cmd,
                stdout=log,
                stderr=subprocess.STDOUT,
                cwd=project,
                start_new_session=True,
            )

            deadline = time.time() + timeout
            while time.time() < deadline and proc.poll() is None:
                with open(log_path, "rb") as f:
                    data = ANSI_RE.sub(b"", f.read())
                if (
                    SCORE_RE.search(data)
                    or DONE_RE.search(data)
                    or proc.poll() is not None
                ):
                    break
                time.sleep(0.05)

            if proc.poll() is None:
                proc.kill()
            proc.wait()
    finally:
        if proc is not None and proc.poll() is None:
            proc.kill()
        with open(log_path, "rb") as f:
            data = f.read()
        os.unlink(log_path)

    return parse_log(data)


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "--runs", type=int, default=5, help="number of boots to average (default: 5)"
    )
    parser.add_argument("--arch", choices=["x86_64", "riscv64"], default="x86_64")
    parser.add_argument(
        "--accel", choices=["kvm", "tcg"], default="kvm", help="(default: kvm)"
    )
    parser.add_argument(
        "--bootloader",
        choices=["theia", "tartarus", "limine"],
        default="theia",
        help="(default: theia)",
    )
    parser.add_argument(
        "--cores", type=int, default=2, help="vCPUs to give the VM (default: 2)"
    )
    parser.add_argument("--uefi", action="store_true", help="boot via UEFI firmware")
    parser.add_argument("--no-x2apic", action="store_true", help="disable x2APIC")
    parser.add_argument(
        "--timeout",
        type=float,
        default=30.0,
        help="per-boot timeout, seconds (default: 30)",
    )
    parser.add_argument(
        "--no-build", action="store_true", help="reuse an already-built image"
    )
    parser.add_argument(
        "--buildtype",
        choices=["release", "debug", "debugopt"],
        default="release",
        help="kernel build type (default: release)",
    )
    parser.add_argument(
        "--debug",
        dest="buildtype",
        action="store_const",
        const="debug",
        help="alias of --buildtype debug",
    )
    parser.add_argument(
        "--debugopt",
        dest="buildtype",
        action="store_const",
        const="debugopt",
        help="alias of --buildtype debugopt",
    )
    args = parser.parse_args()

    os.chdir(chariot_utils.project_path())

    cfg = qemu.Config(
        arch=args.arch,
        accel=args.accel,
        pause=False,
        uefi=args.uefi or args.bootloader == "theia",
        apicState=qemu.xApicState.NO_X2APIC
        if args.no_x2apic
        else qemu.xApicState.X2APIC,
        graphics=False,
        bootloader=args.bootloader,
        smp=args.cores,
        acpi=False,
        release=args.buildtype == "release",
    )
    cfg = qemu.normalize(cfg)

    try:
        qemu.validate(cfg)
    except ValueError as exc:
        parser.error(str(exc))

    if cfg.accel == "kvm" and platform.machine() != cfg.arch:
        parser.error(f"KVM requires the host architecture ({platform.machine()})")

    image_name = image_name_for(cfg)
    image_path = IMAGE_DIR / f"{image_name}.img"

    if not args.no_build:
        qemu.download_ovmf()
        build(cfg, image_name, args.buildtype)
    elif not image_path.exists():
        parser.error(f"'{image_path}' does not exist; run without --no-build first")

    cmd = qemu.qemu_command(cfg, str(image_path))
    print(
        f"==> {image_name}: {args.runs} boot(s), accel={cfg.accel}, buildtype={args.buildtype}",
        flush=True,
    )

    scores: list[int] = []
    ops = None
    for i in range(1, args.runs + 1):
        score, run_ops, line = boot_once(cmd, args.timeout)
        if run_ops is not None:
            ops = run_ops
        if score is None:
            print(f"run {i}: no score ({line or 'no output'})")
            continue
        scores.append(score)
        print(f"run {i}: {score:,}/s  ({run_ops} ops)")

    if not scores:
        print("error: no successful runs", file=sys.stderr)
        return 1

    print()
    print(
        f"uACPI namespace-load score over {len(scores)} run(s)"
        + (f", {ops} ops" if ops else "")
    )
    print(f"  median: {int(statistics.median(scores)):,}/s")
    print(f"  best:   {max(scores):,}/s")
    print(f"  worst:  {min(scores):,}/s")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
