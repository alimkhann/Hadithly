#!/usr/bin/env python3
"""Retain the executable and debug symbols from an iOS device build."""
import argparse
import errno
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory


def uuid_slices(path):
    result = subprocess.run(
        ["xcrun", "dwarfdump", "--uuid", str(path)], check=True, capture_output=True, text=True
    )
    slices = {
        (uuid.lower(), arch)
        for uuid, arch in re.findall(r"^UUID: ([0-9A-Fa-f-]{36}) \(([^)]+)\)", result.stdout, re.M)
    }
    if not slices:
        raise ValueError("No Mach-O UUIDs found")
    return slices


def verify_pair(binary, dsym):
    symbols = dsym / "Contents" / "Resources" / "DWARF" / binary.name
    if not binary.is_file() or dsym.suffix != ".dSYM" or not symbols.is_file():
        raise ValueError("Provide the built executable and its .dSYM bundle")
    slices = uuid_slices(binary)
    if slices != uuid_slices(symbols):
        raise ValueError("Executable and dSYM UUID or architecture mismatch")
    for arch in sorted({arch for _, arch in slices}):
        commands = subprocess.run(
            ["xcrun", "otool", "-arch", arch, "-l", str(symbols)],
            check=True, capture_output=True, text=True,
        ).stdout
        sections = dict(re.findall(
            r"sectname (__debug_info|__debug_line)\s+segname __DWARF\s+"
            r"addr 0x[0-9a-fA-F]+\s+size (0x[0-9a-fA-F]+)",
            commands,
        ))
        if any(int(sections.get(name, "0"), 16) == 0 for name in ("__debug_info", "__debug_line")):
            raise ValueError(f"The dSYM has no DWARF line information for {arch}")
    return slices, symbols


def retain(binary, dsym, store):
    slices, _ = verify_pair(binary, dsym)
    key = "_".join(sorted({uuid for uuid, _ in slices}))
    store.mkdir(parents=True, exist_ok=True, mode=0o700)
    if store.stat().st_mode & 0o077:
        raise ValueError("The symbol store must be private (mode 700)")
    entry = store / key
    if not entry.exists():
        with TemporaryDirectory(dir=store) as staging:
            pair = Path(staging) / "pair"
            pair.mkdir(mode=0o700)
            shutil.copy2(binary, pair / binary.name)
            shutil.copytree(dsym, pair / dsym.name)
            copied, _ = verify_pair(pair / binary.name, pair / dsym.name)
            if copied != slices:
                raise ValueError("The executable changed while retaining its symbols")
            try:
                pair.rename(entry)
            except OSError as error:
                if error.errno not in (errno.EEXIST, errno.ENOTEMPTY):
                    raise
    retained, _ = verify_pair(entry / binary.name, entry / dsym.name)
    if retained != slices:
        raise ValueError("The retained symbols do not match this build")
    print(f"Retained iOS crash symbols for {key}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("dsym", type=Path)
    args = parser.parse_args()
    default_store = Path.home() / "Library" / "Application Support" / "Hadithly" / "CrashSymbols"
    store = Path(os.environ.get("HADITHLY_SYMBOLS_DIR") or default_store).expanduser()
    try:
        retain(args.binary, args.dsym, store)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Could not retain iOS crash symbols. {error}\n")


if __name__ == "__main__":
    main()
