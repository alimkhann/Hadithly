#!/usr/bin/env python3
"""Validate and upload an owner-authorized iOS dSYM without source contents."""
import argparse
import os
from pathlib import Path
import subprocess

from ios_diagnostics_symbols import verify_pair


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dsym", type=Path)
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--token-file", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    try:
        slices, symbols = verify_pair(args.binary, args.dsym)
        if b"/Users/" in symbols.read_bytes():
            raise ValueError("Rebuild with neutral debug/file prefix maps before upload")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Could not verify the dSYM. {error}\n")

    environment = os.environ.copy()
    environment["SENTRY_URL"] = "https://de.sentry.io"
    cli = ["npx", "--yes", "@sentry/cli@3.8.0", "debug-files"]
    print("Verified UUID(s): " + ", ".join(f"{uuid} ({arch})" for uuid, arch in sorted(slices)), flush=True)
    if args.dry_run:
        environment.pop("SENTRY_AUTH_TOKEN", None)
        subprocess.run(cli + ["check", str(symbols)], env=environment, check=True)
        return

    if args.token_file:
        if args.token_file.stat().st_mode & 0o077:
            parser.error("Use a private, owner-approved token file")
        environment["SENTRY_AUTH_TOKEN"] = args.token_file.read_text().strip()
    if not environment.get("SENTRY_AUTH_TOKEN"):
        parser.error("Set the owner-approved SENTRY_AUTH_TOKEN or pass --token-file")

    command = cli + [
        "upload", "--org", "alimkhan-yergebayev", "--project", "hadithly-ios", "--type",
        "dsym", "--no-sources", "--wait-for", "60", "--require-all",
    ]
    for uuid in sorted({uuid for uuid, _ in slices}):
        command.extend(["--id", uuid])
    subprocess.run(command + [str(symbols)], env=environment, check=True)


if __name__ == "__main__":
    main()
