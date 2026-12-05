#!/usr/bin/env python3
from __future__ import annotations

import argparse
import os
import platform
import re
import signal
import subprocess
import sys
import time
from dataclasses import dataclass, replace
from pathlib import Path

import chariot_utils
import qemu
from make_image import IMAGE_CHOICES, IMAGE_DIR, build_image

ANSI_RE = re.compile(rb"\x1b\[[0-9;]*m")
PREKERNEL_UP_RE = re.compile(rb"Hai :333")
KERNEL_UP_RE = re.compile(rb"Lunar .*\(built ")
FAILURE_RE = re.compile(
    rb"prekernel panic|kernel panic|!!!! x64 exception|"
    rb"!!!! riscv exception|ubsan:|runtime error:|stack smashing detected",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class Result:
    image: str
    buildtype: str
    accel: str
    ok: bool
    status: str
    detail: str = ""
    log_path: Path | None = None


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )

    parser.add_argument(
        "--image",
        action="append",
        choices=IMAGE_CHOICES,
        help="Only run this image (repeatable, default: all)",
    )

    buildtype = parser.add_mutually_exclusive_group()
    buildtype.add_argument(
        "--debug",
        dest="buildtypes",
        action="store_const",
        const=["debug"],
        help="Only run debug builds",
    )
    buildtype.add_argument(
        "--release",
        dest="buildtypes",
        action="store_const",
        const=["release"],
        help="Only run release builds",
    )
    parser.set_defaults(buildtypes=["debug", "release"])

    parser.add_argument(
        "--accel",
        choices=["auto", "tcg", "kvm"],
        default="auto",
        help=(
            "QEMU accelerator; auto uses KVM when the host arch matches and /dev/kvm exists, "
            "kvm requests KVM where supported and TCG elsewhere (default: auto)"
        ),
    )
    parser.add_argument(
        "--cores", type=int, default=2, help="vCPUs per VM (default: 2)"
    )
    parser.add_argument(
        "--memory", type=int, default=512, help="VM memory in MiB (default: 512)"
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=20.0,
        help="Seconds to wait for the kernel to come up (default: 20)",
    )
    parser.add_argument(
        "--settle",
        type=float,
        default=2.0,
        help="Seconds to keep the VM alive after boot to catch early panics (default: 2)",
    )
    parser.add_argument(
        "--no-build", action="store_true", help="Reuse already-built images"
    )
    parser.add_argument(
        "--fail-fast",
        action="store_true",
        help="Stop after the first failed configuration",
    )
    parser.add_argument(
        "--verbose", action="store_true", help="Print the QEMU command for each boot"
    )

    return parser.parse_args()


def config_for_image(
    image: str, buildtype: str, args: argparse.Namespace
) -> qemu.Config:
    bootloader, arch, firmware = image.split("-")

    cfg = qemu.Config(
        arch=arch,
        accel="tcg",
        pause=False,
        uefi=firmware == "efi",
        apicState=qemu.xApicState.X2APIC,
        graphics=False,
        bootloader=bootloader,
        smp=args.cores,
        memory=args.memory,
        acpi=False,
        release=buildtype == "release",
    )

    return qemu.normalize(cfg)


def choose_accel(cfg: qemu.Config, mode: str) -> str:
    if mode != "auto":
        return mode

    host_has_kvm = Path("/dev/kvm").exists()
    if cfg.arch == platform.machine() and host_has_kvm:
        return "kvm"
    return "tcg"


def prepare_command(cmd: list[str], slug: str, log_dir: Path) -> Path:
    gdb_socket = Path(f"/tmp/qemu-gdb-lunar-{slug}.sock")
    gdb_socket.unlink(missing_ok=True)

    qemu_log = log_dir / f"qemu-{slug}.log"
    for i, argument in enumerate(cmd):
        if argument == "-gdb" and i + 1 < len(cmd):
            cmd[i + 1] = f"unix:{gdb_socket},server,nowait"
        elif argument == "-D" and i + 1 < len(cmd):
            cmd[i + 1] = str(qemu_log)

    return gdb_socket


def read_log(path: Path) -> bytes:
    try:
        return ANSI_RE.sub(b"", path.read_bytes())
    except FileNotFoundError:
        return b""


def log_tail(path: Path, lines: int = 15) -> str:
    text = read_log(path).decode(errors="replace").strip()
    if not text:
        return "<no serial output>"
    return "\n".join(text.splitlines()[-lines:])


def stop_vm(proc: subprocess.Popen[bytes], gdb_socket: Path) -> None:
    if proc.poll() is None:
        try:
            proc.terminate()
        except ProcessLookupError:
            pass
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()

    gdb_socket.unlink(missing_ok=True)


def boot_once(
    cfg: qemu.Config,
    image_path: Path,
    buildtype: str,
    args: argparse.Namespace,
    log_dir: Path,
) -> Result:
    slug = f"{buildtype}-{image_path.stem}"
    log_path = log_dir / f"{slug}.log"
    log_path.parent.mkdir(parents=True, exist_ok=True)

    cmd = qemu.qemu_command(cfg, str(image_path))
    gdb_socket = prepare_command(cmd, slug, log_dir)

    if args.verbose:
        print(" ".join(cmd), flush=True)

    with log_path.open("wb") as log:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=log,
            stderr=subprocess.STDOUT,
            cwd=chariot_utils.project_path(),
            start_new_session=True,
        )

        failure: str | None = None
        kernel_up = False
        prekernel_up = False

        try:
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline and proc.poll() is None:
                data = read_log(log_path)
                prekernel_up = prekernel_up or bool(PREKERNEL_UP_RE.search(data))
                kernel_up = kernel_up or bool(KERNEL_UP_RE.search(data))

                if match := FAILURE_RE.search(data):
                    failure = match.group(0).decode(errors="replace")
                    break
                if kernel_up:
                    break
                time.sleep(0.1)

            if failure is None and proc.poll() is not None:
                failure = f"qemu exited with status {proc.returncode}"
            elif failure is None and not kernel_up:
                failure = f"timed out after {args.timeout:g}s waiting for the kernel"

            if failure is None:
                settle_deadline = time.monotonic() + args.settle
                while time.monotonic() < settle_deadline and proc.poll() is None:
                    data = read_log(log_path)
                    if match := FAILURE_RE.search(data):
                        failure = match.group(0).decode(errors="replace")
                        break
                    time.sleep(0.1)

            if failure is None and proc.poll() is not None:
                failure = f"qemu exited with status {proc.returncode} during settle"
        finally:
            stop_vm(proc, gdb_socket)

    if failure is not None:
        return Result(
            image_name(cfg),
            buildtype,
            cfg.accel,
            False,
            failure,
            log_tail(log_path),
            log_path,
        )

    return Result(
        image_name(cfg),
        buildtype,
        cfg.accel,
        True,
        "booted" if prekernel_up else "booted (prekernel marker missed)",
        log_tail(log_path) if args.verbose else "",
        log_path,
    )


def main() -> int:
    args = parse_args()
    os.chdir(chariot_utils.project_path())

    images = args.image or IMAGE_CHOICES
    configs: list[tuple[str, qemu.Config, str]] = []

    for buildtype in args.buildtypes:
        for image in images:
            cfg = config_for_image(image, buildtype, args)
            accel = choose_accel(cfg, args.accel)
            if accel == "kvm" and platform.machine() != cfg.arch:
                configs.append((buildtype, cfg, "tcg"))
            else:
                configs.append((buildtype, cfg, accel))

    if any(cfg.uefi for _, cfg, _ in configs):
        qemu.download_ovmf()

    results: list[Result] = []
    failed = False

    try:
        for index, (buildtype, base_cfg, accel) in enumerate(configs, start=1):
            image = image_name(base_cfg)
            cfg = replace(base_cfg, accel=accel)

            print(
                f"[{index}/{len(configs)}] {buildtype} {image} ({accel})",
                flush=True,
            )

            try:
                qemu.validate(cfg)
            except ValueError as exc:
                result = Result(
                    image, buildtype, accel, False, f"invalid config: {exc}"
                )
                results.append(result)
                failed = True
                print(f"  SKIP: {result.status}", flush=True)
                if args.fail_fast:
                    break
                continue

            image_dir = IMAGE_DIR / "run-all" / buildtype
            image_path = image_dir / f"{image}.img"

            if args.no_build:
                if not image_path.exists():
                    fallback = IMAGE_DIR / f"{image}.img"
                    if fallback.exists():
                        image_path = fallback
                    else:
                        result = Result(
                            image, buildtype, accel, False, "image not built"
                        )
                        results.append(result)
                        failed = True
                        print(f"  FAIL: {result.status}", flush=True)
                        if args.fail_fast:
                            break
                        continue
            else:
                try:
                    build_image(
                        image, qemu.load_packages(cfg.arch), image_dir, buildtype
                    )
                except (Exception, SystemExit) as exc:
                    result = Result(
                        image, buildtype, accel, False, f"build failed: {exc}"
                    )
                    results.append(result)
                    failed = True
                    print(f"  FAIL: {result.status}", flush=True)
                    if args.fail_fast:
                        break
                    continue

            try:
                result = boot_once(
                    cfg, image_path, buildtype, args, IMAGE_DIR / "run-all" / "logs"
                )
            except OSError as exc:
                result = Result(
                    image, buildtype, accel, False, f"qemu failed to start: {exc}"
                )

            results.append(result)
            if result.ok:
                print(f"  PASS: {result.status}", flush=True)
            else:
                failed = True
                print(f"  FAIL: {result.status}", flush=True)
                print(result.detail, flush=True)
                if result.log_path is not None:
                    print(f"  log: {result.log_path}", flush=True)
                if args.fail_fast:
                    break
    finally:
        print()
        print("Summary:")
        for result in results:
            marker = "PASS" if result.ok else "FAIL"
            print(
                f"  {marker} {result.buildtype:<7} {result.image:<26} "
                f"{result.accel:<3} {result.status}"
            )

    return 1 if failed else 0


def image_name(cfg: qemu.Config) -> str:
    if cfg.uefi:
        firmware = "efi"
    elif cfg.arch == "riscv64":
        firmware = "opensbi"
    else:
        firmware = "bios"
    return f"{cfg.bootloader}-{cfg.arch}-{firmware}"


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
