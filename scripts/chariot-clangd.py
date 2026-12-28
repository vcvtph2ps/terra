#!/usr/bin/env python3

# Python script to run clangd inside of the chariot runtime.
# This allows clangd to run in the same exact environment as the build.
# This is designed for NixOS but should work fine on any other distro given the shebang is changed.

import argparse
import json
import os
import shlex
import subprocess
import sys
from os.path import abspath, dirname
from pathlib import Path
from typing import cast

project_path = Path(dirname(dirname(abspath(__file__))))
source_path = Path(os.getcwd())
os.chdir(project_path)

CLANG_WARNING_FLAGS = [
    "-Wno-language-extension-token",
    "-Wno-gnu-zero-variadic-macro-arguments",
    "-Wno-gnu-statement-expression-from-macro-expansion",
    "-Wno-extra-semi",
    "-Wno-error=unused-function",
    "-Wmissing-prototypes",
    "-Wdocumentation",
    "-Wno-error=documentation",
    "-Wmissing-noreturn",
]


def find_compile_commands(package: str, arch: str) -> Path | None:
    """Find the newest compile_commands.json chariot produced for a package."""
    builddirs = project_path / ".chariot-cache" / "builddirs"
    candidates = list(
        builddirs.glob(f"target.{package}.{arch}*/content/compile_commands.json")
    )
    if not candidates:
        return None
    return max(candidates, key=lambda path: path.stat().st_mtime)


def make_clangd_compile_commands(package: str, arch: str) -> Path | None:
    source = find_compile_commands(package, arch)
    if source is None:
        return None

    try:
        entries = json.loads(source.read_text())
    except (OSError, json.JSONDecodeError):
        return None

    for entry in entries:
        command = entry.get("command")
        if command is None and isinstance(entry.get("arguments"), list):
            command = shlex.join(entry["arguments"])
        if command is None:
            continue

        args = shlex.split(command)
        if not args:
            continue

        filtered: list[str] = []
        for arg in args:
            if arg in (
                "-ffixed-r13",
                "-mconstant-gp",
                "-mfixed-range=f16-f127",
                "-Wpedantic",
                "-Wno-error=pedantic",
            ):
                continue

            filtered.append(arg)

        filtered[1:1] = [
            "--target=x86_64-none-elf",
            "-D__ia64__=1",
            "-D__ia64=1",
            "-U__x86_64__",
            "-U__amd64__",
            "-U__x86_64",
            "-U__amd64",
        ]

        if "-Werror" in filtered:
            try:
                compile_index = filtered.index("-c")
            except ValueError:
                compile_index = len(filtered)
            filtered[compile_index:compile_index] = CLANG_WARNING_FLAGS

        entry["command"] = shlex.join(filtered)
        entry.pop("arguments", None)

    out_dir = project_path / ".chariot-clangd-cache" / f"{package}-{arch}"
    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / "compile_commands.json"
    out_path.write_text(json.dumps(entries, indent=2) + "\n")
    return out_path


# Parse arguments
def parse_kv(s: str) -> tuple[str, str]:
    if "=" not in s:
        raise argparse.ArgumentTypeError("expected KEY=VALUE")
    k, v = s.split("=", 1)
    if not k:
        raise argparse.ArgumentTypeError("key must be non-empty")
    return k, v


parser = argparse.ArgumentParser(prog="chariot_clangd.py")

_ = parser.add_argument("package", type=str)
_ = parser.add_argument("--arch", type=str)
_ = parser.add_argument(
    "-m",
    "--source-mapping",
    action="append",
    type=parse_kv,
    default=[],
    metavar="KEY=VALUE",
)
_ = parser.add_argument(
    "-o", "--option", action="append", type=parse_kv, default=[], metavar="KEY=VALUE"
)

args = parser.parse_args()

package = cast(str, args.package)
source_mappings = cast(list[tuple[str, str]], args.source_mapping)
options = cast(list[tuple[str, str]], args.option)
arch = args.arch
source_mappings = [((source_path / Path(k)).resolve(), v) for k, v in source_mappings]

clangd_compile_commands_dir: Path | None = None
if arch == "ia64":
    cdb = make_clangd_compile_commands(package, arch)
    if cdb is not None:
        clangd_compile_commands_dir = cdb.parent

# Chariot command
args = [
    "chariot",
    "exec",
    "--cache",
    project_path / ".chariot-cache",
    "--rootfs",
    project_path / ".chariot-rootfs",
    "--project-config",
    project_path / "chariot_project.toml",
    "--stdin",
]

# Prepare context
args.extend(["--build-env", package])
args.extend(["--cwd", "/chariot/build"])
args.extend(["-b", f"/chariot/build={package}"])

args.extend(["-p", "clangd"])
args.extend(["--allow-new-profiles"])

args.extend(["-m", f"{project_path}=/.chariot-clangd-cache:/chariot/clangd"])
args.extend(["-e", "HOME=/chariot/clangd"])
args.extend(["-e", "XDG_CACHE_HOME=/chariot/clangd/cache"])

path_mappings: list[tuple[str, str]] = []
for k, v in source_mappings:
    dest = "/chariot/source" if v == package else f"/chariot/sources/{v}"
    args.extend(["-m", f"{k}={dest}:ro"])
    path_mappings.append((k, dest))

if clangd_compile_commands_dir is not None:
    args.extend(["-m", f"{clangd_compile_commands_dir}=/chariot/clangd-cdb:ro"])

for k, v in options:
    args.extend(["--option", f"{k}={v}"])

if arch:
    args.extend(["--arch", arch])

# Clangd command
clangd_cmd = "clangd --background-index"
if arch != "ia64":
    clangd_cmd += " --clang-tidy"
if len(path_mappings) > 0:
    clangd_cmd += f" --path-mappings {','.join([f'{k}={v}' for k, v in path_mappings])}"
if clangd_compile_commands_dir is not None:
    clangd_cmd += " --compile-commands-dir=/chariot/clangd-cdb"

print(args, file=sys.stderr)

args.append(clangd_cmd)

# Run Clangd
_ = subprocess.run(
    args,
)
