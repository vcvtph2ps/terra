#!/usr/bin/env python3
from __future__ import annotations

import argparse
import fnmatch
import os
import platform
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path

import chariot_utils
import qemu
import run_all
from make_image import IMAGE_DIR, build_image

BEGIN_RE = re.compile(rb"MLIBC_TEST_BEGIN\s+(\S+)")
END_RE = re.compile(rb"MLIBC_TEST_END\s+(\S+)\s+status=(-?\d+)")

FAILURE_RE = re.compile(
    rb"prekernel panic|kernel panic|!!!! x64 exception|!!!! riscv exception|"
    rb"failed to load init process|failed to find init process",
    re.IGNORECASE,
)

KERNEL_FRAGMENT_RE = re.compile(
    rb"(?:ktrc|utrc|dbg|trace|info|warn|fail|okay|error) \|[^\n]*\n?"
    rb"|dbgl \|(?! ?syscall_sys_debug_log:)[^\n]*\n?"
)

HARNESS_DIR = IMAGE_DIR / "mlibc-tests"
DEFAULT_BASELINE = Path(__file__).resolve().parent / "mlibc-baseline.txt"

PASS = "PASS"
FAIL = "FAIL"
SHOULD_FAIL = "SHOULD_FAIL"
BASELINE_STATUSES = (PASS, FAIL, SHOULD_FAIL)


@dataclass(frozen=True)
class Matrix:
    arch: str
    buildtype: str
    accel: str
    bootloader: str = "theia"

    def label(self) -> str:
        return f"{self.arch} {self.buildtype} {self.accel}"


@dataclass
class Result:
    cfg: Matrix
    test: str
    ok: bool
    reason: str
    detail: str = ""
    log_path: Path | None = None
    expected_failure: bool = False
    should_fail: bool = False

    @property
    def passed(self) -> bool:
        if self.should_fail:
            return self.expected_failure
        return self.ok


def baseline_key(cfg: Matrix, test: str) -> str:
    return f"{cfg.label()} {test}"


def status_word(ok: bool) -> str:
    return "PASS" if ok else "FAIL"


def parse_baseline(path: Path) -> dict[str, str]:
    expected: dict[str, str] = {}
    for lineno, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue

        parts = line.split()
        status = parts[-1].upper() if parts else ""
        if len(parts) < 2 or status not in BASELINE_STATUSES:
            sys.exit(
                f"error: {path}:{lineno}: expected "
                f"'<arch> <buildtype> <accel> <test> "
                f"<{'|'.join(BASELINE_STATUSES)}>', got {raw!r}"
            )

        key = " ".join(parts[:-1])
        if key in expected:
            sys.exit(f"error: {path}:{lineno}: duplicate entry for '{key}'")
        expected[key] = status
    return expected


def write_baseline(
    path: Path,
    results: list[Result],
    previous: dict[str, str] | None = None,
    should_fail: set[str] | None = None,
) -> None:
    previous = previous or {}
    should_fail = should_fail or set()
    lines = [
        "# mlibc test baseline - see scripts/mlibc_tests.py --help",
        f"# <arch> <buildtype> <accel> <test> <{'|'.join(BASELINE_STATUSES)}>",
    ]
    for result in sorted(results, key=lambda r: baseline_key(r.cfg, r.test)):
        key = baseline_key(result.cfg, result.test)
        status = previous.get(key)
        if result.test in should_fail:
            status = SHOULD_FAIL
        elif status != SHOULD_FAIL:
            status = status_word(result.ok)
        lines.append(f"{key} {status}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n")


def classify_result(result: Result, expected: str | None) -> str:
    if expected is None:
        return "unpinned"
    if result.expected_failure:
        return "expected-should-fail"
    if expected == SHOULD_FAIL:
        return "unexpected-pass" if result.ok else "unexpected-fail"
    if result.ok:
        return "expected-pass" if expected == PASS else "unexpected-pass"
    return "expected-fail" if expected == FAIL else "unexpected-fail"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )

    parser.add_argument(
        "--arch",
        choices=["both", "x86_64", "riscv64", "ia64"],
        default="both",
        help="target architecture(s) (default: both)",
    )
    parser.add_argument(
        "--buildtype",
        choices=["both", "debug", "debugopt", "release"],
        default="both",
        help="kernel build type(s) (default: both)",
    )
    parser.add_argument(
        "--accel",
        choices=["auto", "tcg", "kvm"],
        default="auto",
        help=(
            "QEMU accelerator; auto uses KVM when the host arch matches and "
            "/dev/kvm exists, otherwise TCG (default: auto)"
        ),
    )
    parser.add_argument(
        "--bootloader",
        choices=["theia"],
        default="theia",
        help="bootloader to use; only theia/EFI supports the init= cmdline (default: theia)",
    )
    parser.add_argument(
        "--suite",
        action="append",
        metavar="SUITE",
        help="only run tests from this suite, e.g. 'posix' (repeatable, default: all)",
    )
    parser.add_argument(
        "--test",
        action="append",
        metavar="GLOB",
        help="only run tests matching this glob, e.g. 'posix/pthread*' (repeatable)",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=1,
        help="number of tests to run in parallel (default: 1)",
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
        default=None,
        help=(
            "seconds to wait for a test to finish before killing the VM "
            "(default: 90, 300 on ia64)"
        ),
    )
    parser.add_argument(
        "--no-build", action="store_true", help="reuse already-built base images"
    )
    parser.add_argument(
        "--fail-fast", action="store_true", help="stop after the first failure"
    )
    parser.add_argument(
        "--list", action="store_true", help="list the tests that would run and exit"
    )
    parser.add_argument(
        "--verbose", action="store_true", help="print the QEMU command for each boot"
    )
    parser.add_argument(
        "--baseline",
        type=Path,
        metavar="FILE",
        help=(
            "compare results against a pinned baseline and report unexpected "
            "pass/fail; SHOULD_FAIL entries are honoured even without this flag"
        ),
    )
    parser.add_argument(
        "--update-baseline",
        action="store_true",
        help="with --baseline, (re)write it from this run instead of comparing",
    )

    args = parser.parse_args()

    if args.timeout is None:
        args.timeout = 300.0 if args.arch == "ia64" else 90.0

    return args


def choose_accel(arch: str, mode: str) -> str:
    if mode == "kvm":
        if platform.machine() != arch:
            sys.exit(
                f"error: KVM requires the host architecture ({platform.machine()})"
            )
        return "kvm"
    if mode == "tcg":
        return "tcg"

    if arch == platform.machine() and Path("/dev/kvm").exists():
        return "kvm"
    return "tcg"


def build_matrix(args: argparse.Namespace) -> list[Matrix]:
    arches = ["x86_64", "riscv64"] if args.arch == "both" else [args.arch]
    buildtypes = ["debug", "release"] if args.buildtype == "both" else [args.buildtype]

    matrix: list[Matrix] = []
    for arch in arches:
        for buildtype in buildtypes:
            matrix.append(
                Matrix(
                    arch=arch,
                    buildtype=buildtype,
                    accel=choose_accel(arch, args.accel),
                    bootloader=args.bootloader,
                )
            )
    return matrix


def image_name(cfg: Matrix) -> str:
    return f"{cfg.bootloader}-{cfg.arch}-efi"


def base_image_path(cfg: Matrix) -> Path:
    return HARNESS_DIR / "base" / cfg.buildtype / f"{image_name(cfg)}.img"


def qemu_config(cfg: Matrix, args: argparse.Namespace) -> qemu.Config:
    qcfg = qemu.Config(
        arch=cfg.arch,
        accel=cfg.accel,
        pause=False,
        uefi=True,
        apicState=qemu.xApicState.X2APIC,
        graphics=False,
        bootloader=cfg.bootloader,
        smp=args.cores,
        memory=args.memory,
        acpi=False,
        release=cfg.buildtype == "release",
    )
    return qemu.normalize(qcfg)


def discover_tests(args: argparse.Namespace, arch: str, buildtype: str) -> list[str]:
    root = HARNESS_DIR / "manifest"
    manifest = root / "opt" / "mlibc-tests" / "tests.txt"

    if not manifest.exists() or not args.no_build:
        shutil.rmtree(root, ignore_errors=True)
        root.mkdir(parents=True, exist_ok=True)
        result = chariot_utils.install(
            ["mlibc_tests"],
            options=[("build_type", buildtype)],
            arch=arch,
            dest=str(root),
            force=True,
        )
        if result.returncode != 0:
            sys.exit("error: failed to install mlibc_tests to discover the test list")

    return [line.strip() for line in manifest.read_text().splitlines() if line.strip()]


def filter_tests(tests: list[str], args: argparse.Namespace) -> list[str]:
    if args.suite:
        tests = [test for test in tests if test.split("/", 1)[0] in args.suite]
    if args.test:
        tests = [
            test
            for test in tests
            if any(fnmatch.fnmatch(test, pat) for pat in args.test)
        ]
    return tests


def build_base(cfg: Matrix, args: argparse.Namespace) -> Path:
    path = base_image_path(cfg)
    if args.no_build:
        if not path.exists():
            sys.exit(
                f"error: base image '{path}' does not exist; run without --no-build first"
            )
        return path

    path.parent.mkdir(parents=True, exist_ok=True)
    print(f"==> building {cfg.buildtype} {cfg.arch} image ({path.name})", flush=True)
    build_image(
        image_name(cfg), qemu.load_packages(cfg.arch), path.parent, cfg.buildtype
    )
    return path


def esp_offset(image: Path) -> int:
    with image.open("rb") as f:
        mbr = f.read(512)
        if len(mbr) != 512 or mbr[510:512] != b"\x55\xaa":
            sys.exit(f"error: '{image}' is not a partitioned disk image")

        entry = mbr[446:462]
        if entry[4] != 0xEE:
            sys.exit(f"error: '{image}' does not use a protective MBR / GPT layout")

        f.seek(512)
        header = f.read(92)
        if header[:8] != b"EFI PART":
            sys.exit(f"error: '{image}' is missing a GPT header")

        entries_lba = struct.unpack_from("<Q", header, 72)[0]
        f.seek(entries_lba * 512)
        first_entry = f.read(128)
        first_lba = struct.unpack_from("<Q", first_entry, 32)[0]

    return first_lba * 512


def write_cmdline(image: Path, offset: int, text: str) -> None:
    subprocess.run(
        ["mcopy", "-o", "-i", f"{image}@@{offset}", "-", "::/boot/cmdline.txt"],
        input=text.encode(),
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )


def copy_image(src: Path, dst: Path) -> None:
    try:
        subprocess.run(["cp", "--reflink=auto", str(src), str(dst)], check=True)
    except (OSError, subprocess.CalledProcessError):
        shutil.copyfile(src, dst)


def run_single(
    cfg: Matrix,
    image: Path,
    offset: int,
    test: str,
    args: argparse.Namespace,
    log_dir: Path,
    should_fail: bool = False,
) -> Result:
    slug = f"{cfg.arch}-{cfg.buildtype}-{cfg.accel}-{test.replace('/', '-')}"
    log_path = log_dir / f"{slug}.log"
    log_dir.mkdir(parents=True, exist_ok=True)

    write_cmdline(image, offset, f"init=/opt/mlibc-tests/run/{test}.sh\n")

    gdb_socket = log_dir / f"qemu-gdb-{slug}.sock"
    gdb_socket.unlink(missing_ok=True)
    qemu_log = log_dir / f"qemu-{slug}.log"

    status: int | None = None
    failure: str | None = None
    started = False

    with log_path.open("wb") as log:
        proc = qemu.start_vm(
            qemu_config(cfg, args),
            str(image),
            gdb_socket=str(gdb_socket),
            qemu_log=str(qemu_log),
            verbose=args.verbose,
            stdin=subprocess.DEVNULL,
            stdout=log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )

        try:
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline and proc.poll() is None:
                data = run_all.read_log(log_path)
                started = started or bool(BEGIN_RE.search(data))

                if match := END_RE.search(data):
                    status = int(match.group(2))
                    break
                if match := FAILURE_RE.search(data):
                    failure = match.group(0).decode(errors="replace")
                    break

                time.sleep(0.05)

            if status is None and failure is None:
                if proc.poll() is not None:
                    failure = f"qemu exited with status {proc.returncode}"
                elif started:
                    failure = f"timed out after {args.timeout:g}s"
                else:
                    failure = (
                        f"timed out after {args.timeout:g}s before the test started"
                    )
        finally:
            qemu.stop_vm(proc, gdb_socket)

    if should_fail and status is not None and status != 0:
        result = Result(
            cfg,
            test,
            False,
            f"exit status {status} (expected)",
            "",
            log_path,
            expected_failure=True,
        )
    elif status == 0:
        reason = "unexpectedly passed" if should_fail else "pass"
        result = Result(cfg, test, True, reason, "", log_path)
    elif status is not None:
        result = Result(
            cfg,
            test,
            False,
            f"exit status {status}",
            failure_detail(log_path),
            log_path,
        )
    else:
        result = Result(
            cfg, test, False, failure or "unknown", failure_detail(log_path), log_path
        )

    result.should_fail = should_fail
    return result


def failure_detail(log_path: Path, max_lines: int = 14) -> str:
    data = KERNEL_FRAGMENT_RE.sub(b"", run_all.read_log(log_path))

    lines: list[str] = []
    for raw in data.splitlines():
        stripped = raw.strip()
        if stripped:
            lines.append(stripped.decode(errors="replace"))

    if not lines:
        return run_all.log_tail(log_path, max_lines)

    end = next((i for i, line in enumerate(lines) if "MLIBC_TEST_END" in line), None)
    if end is not None:
        lines = lines[: end + 1]

    begin = next((i for i, line in enumerate(lines) if "MLIBC_TEST_BEGIN" in line), 0)
    panic = next((i for i, line in enumerate(lines) if "panic" in line.lower()), None)

    if panic is not None:
        start = max(begin, panic - 3)
        return "\n".join(lines[start : start + max_lines])

    return "\n".join(lines[begin:][-max_lines:])


def indent_block(text: str, prefix: str = "       ") -> str:
    return "\n".join(prefix + line for line in text.splitlines())


def _print_failure_detail(result: Result) -> None:
    if result.detail:
        print(indent_block(result.detail), flush=True)
    if result.log_path is not None:
        print(f"       log: {result.log_path}", flush=True)


def run_matrix(
    cfg: Matrix,
    args: argparse.Namespace,
    tests: list[str],
    results: list[Result],
    results_lock: threading.Lock,
    stop_event: threading.Event,
    baseline: dict[str, str] | None,
    should_fail_tests: set[str],
) -> None:
    base = build_base(cfg, args)
    offset = esp_offset(base)

    jobs = max(1, min(args.jobs, len(tests)))
    work_root = HARNESS_DIR / "work" / f"{cfg.arch}-{cfg.buildtype}"
    shutil.rmtree(work_root, ignore_errors=True)
    work_root.mkdir(parents=True, exist_ok=True)

    slots: list[Path] = []
    for i in range(jobs):
        slot = work_root / f"slot{i}.img"
        copy_image(base, slot)
        slots.append(slot)

    chunks = [tests[i::jobs] for i in range(jobs)]
    log_dir = HARNESS_DIR / "logs"

    def worker(slot: Path, chunk: list[str]) -> None:
        for test in chunk:
            if stop_event.is_set():
                return

            result = run_single(
                cfg,
                slot,
                offset,
                test,
                args,
                log_dir,
                should_fail=test in should_fail_tests,
            )
            kind = (
                "plain"
                if baseline is None
                else classify_result(result, baseline.get(baseline_key(cfg, test)))
            )

            with results_lock:
                results.append(result)
                if kind == "expected-fail":
                    print(
                        f"  xfail {cfg.label():<22} {test}: {result.reason}", flush=True
                    )
                    if args.verbose and result.detail:
                        print(indent_block(result.detail), flush=True)
                elif kind == "expected-should-fail":
                    print(
                        f"  PASS  {cfg.label():<22} {test}: {result.reason}",
                        flush=True,
                    )
                    if args.verbose and result.detail:
                        print(indent_block(result.detail), flush=True)
                elif kind == "expected-pass":
                    print(f"  PASS  {cfg.label():<22} {test}", flush=True)
                elif kind == "unexpected-fail":
                    print(
                        f"  FAIL  {cfg.label():<22} {test}: {result.reason}", flush=True
                    )
                    print("        unexpected failure (expected pass)", flush=True)
                    _print_failure_detail(result)
                    if args.fail_fast:
                        stop_event.set()
                elif kind == "unexpected-pass":
                    print(f"  XPASS {cfg.label():<22} {test}", flush=True)
                    print(
                        "        unexpected pass (baseline expects failure)", flush=True
                    )
                    if args.fail_fast:
                        stop_event.set()
                elif kind == "unpinned":
                    marker = "PASS " if result.passed else "FAIL "
                    print(
                        f"  new   {cfg.label():<22} {test}: {marker}{result.reason}",
                        flush=True,
                    )
                    print("        not in baseline", flush=True)
                    if not result.passed:
                        _print_failure_detail(result)
                    if args.fail_fast:
                        stop_event.set()
                elif result.passed:
                    print(f"  PASS {cfg.label():<22} {test}", flush=True)
                else:
                    print(
                        f"  FAIL {cfg.label():<22} {test}: {result.reason}", flush=True
                    )
                    _print_failure_detail(result)
                    if args.fail_fast:
                        stop_event.set()

    threads = [
        threading.Thread(target=worker, args=(slot, chunk), daemon=True)
        for slot, chunk in zip(slots, chunks)
    ]

    try:
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
    except KeyboardInterrupt:
        stop_event.set()
        qemu.stop_all_vms()
        for thread in threads:
            thread.join(timeout=5)
        raise
    finally:
        shutil.rmtree(work_root, ignore_errors=True)


def main() -> int:
    args = parse_args()
    os.chdir(chariot_utils.project_path())

    if shutil.which("mcopy") is None:
        sys.exit("error: mtools (mcopy) is required to write \\boot\\cmdline.txt")

    matrix = build_matrix(args)

    for cfg in matrix:
        try:
            qemu.validate(qemu_config(cfg, args))
        except ValueError as exc:
            sys.exit(f"error: {cfg.label()}: {exc}")

    if args.update_baseline and args.baseline is None:
        sys.exit("error: --update-baseline requires --baseline FILE")

    baseline: dict[str, str] | None = None
    previous_baseline: dict[str, str] = {}
    if args.baseline is not None:
        if args.baseline.exists():
            previous_baseline = parse_baseline(args.baseline)
        if not args.update_baseline:
            if not args.baseline.exists():
                sys.exit(
                    f"error: baseline '{args.baseline}' does not exist; "
                    f"create it with --baseline {args.baseline} --update-baseline"
                )
            baseline = previous_baseline

    # SHOULD_FAIL is a property of the test itself, so honour it even when no
    # baseline is supplied for comparison by falling back to the checked-in one.
    should_fail_source: dict[str, str] = {}
    if DEFAULT_BASELINE.exists():
        should_fail_source.update(parse_baseline(DEFAULT_BASELINE))
    should_fail_source.update(previous_baseline)
    should_fail_tests = {
        key.split()[-1]
        for key, status in should_fail_source.items()
        if status == SHOULD_FAIL
    }

    tests = filter_tests(
        discover_tests(args, matrix[0].arch, matrix[0].buildtype), args
    )
    if not tests:
        sys.exit("error: no tests matched the filters")

    if args.list:
        for test in tests:
            print(test)
        return 0

    qemu.download_ovmf()

    print(f"Running {len(tests)} test(s) across {len(matrix)} configuration(s):")
    for cfg in matrix:
        print(f"  {cfg.label()}")

    results: list[Result] = []
    results_lock = threading.Lock()
    stop_event = threading.Event()

    for cfg in matrix:
        print(f"\n==> {cfg.label()}", flush=True)
        run_matrix(
            cfg,
            args,
            tests,
            results,
            results_lock,
            stop_event,
            baseline,
            should_fail_tests,
        )
        if args.fail_fast and stop_event.is_set():
            break

    if args.update_baseline:
        assert args.baseline is not None
        write_baseline(args.baseline, results, previous_baseline, should_fail_tests)
        print(f"\nWrote baseline with {len(results)} result(s) to {args.baseline}")
        return 0

    print("\nSummary:")
    by_config: dict[Matrix, list[Result]] = {}
    for result in results:
        by_config.setdefault(result.cfg, []).append(result)

    for cfg in matrix:
        config_results = by_config.get(cfg, [])
        if not config_results:
            continue
        passed = sum(1 for result in config_results if result.passed)
        print(f"  {cfg.label():<22} {passed}/{len(config_results)} passed")

    total_passed = sum(1 for result in results if result.passed)
    print(f"  {'total':<22} {total_passed}/{len(results)} passed")

    if baseline is None:
        failures = [result for result in results if not result.passed]
        if failures:
            print("\nFailures:")
            for result in failures:
                print(f"  {result.cfg.label():<22} {result.test}: {result.reason}")
        return 1 if failures else 0

    counts = {
        "expected-pass": 0,
        "expected-fail": 0,
        "expected-should-fail": 0,
        "unexpected-fail": 0,
        "unexpected-pass": 0,
        "unpinned": 0,
    }
    changed: list[tuple[str, Result]] = []
    ran_keys: set[str] = set()
    for result in results:
        key = baseline_key(result.cfg, result.test)
        ran_keys.add(key)
        kind = classify_result(result, baseline.get(key))
        counts[kind] += 1
        if kind in ("unexpected-fail", "unexpected-pass", "unpinned"):
            changed.append((kind, result))

    print(f"\nBaseline '{args.baseline}':")
    print(f"  {counts['expected-pass']:<4} expected pass")
    print(f"  {counts['expected-fail']:<4} expected fail")
    print(f"  {counts['expected-should-fail']:<4} expected fail (should fail)")
    print(f"  {counts['unexpected-fail']:<4} unexpected fail (regression)")
    print(f"  {counts['unexpected-pass']:<4} unexpected pass (baseline is stale)")
    print(f"  {counts['unpinned']:<4} not in baseline")

    if changed:
        labels = {
            "unexpected-fail": "Unexpected failures",
            "unexpected-pass": "Unexpected passes",
            "unpinned": "Missing from baseline",
        }
        for kind in ("unexpected-fail", "unexpected-pass", "unpinned"):
            items = [result for entry_kind, result in changed if entry_kind == kind]
            if not items:
                continue
            print(f"\n{labels[kind]}:")
            for result in items:
                status = status_word(result.passed)
                print(
                    f"  {result.cfg.label():<22} {result.test}: {status} ({result.reason})"
                )

        print(
            f"\nRe-record the baseline with: --baseline {args.baseline} --update-baseline"
        )

    unrun = sum(1 for key in baseline if key not in ran_keys)
    if unrun:
        print(
            f"\n({unrun} baseline entr{'y' if unrun == 1 else 'ies'} not exercised by this run)"
        )

    return 1 if changed else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        qemu.stop_all_vms()
        sys.exit(130)
