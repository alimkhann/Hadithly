#!/usr/bin/env python3
"""Upload one owner-authorized dSYM, without source contents or local user paths."""
import argparse
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("dsym", type=Path)
parser.add_argument("--token-file", type=Path)
parser.add_argument("--dry-run", action="store_true")
args = parser.parse_args()
if not args.dsym.name.endswith(".dSYM") or not args.dsym.is_dir():
    raise SystemExit("Expected a dSYM bundle")
files = list((args.dsym / "Contents/Resources/DWARF").iterdir())
if len(files) != 1 or not files[0].is_file():
    raise SystemExit("Expected one binary's symbols")
if b"/Users/" in files[0].read_bytes():
    raise SystemExit("Rebuild with neutral debug/file prefix maps before upload")
environment = os.environ.copy()
environment["SENTRY_URL"] = "https://de.sentry.io"
if not args.dry_run:
    if not args.token_file or args.token_file.stat().st_mode & 0o077:
        raise SystemExit("Use an owner-approved token file with mode 600")
    environment["SENTRY_AUTH_TOKEN"] = args.token_file.read_text().strip()
command = ["npx", "--yes", "@sentry/cli@3.8.0", "debug-files", "upload", "--org", "alimkhan-yergebayev",
           "--project", "hadithly-ios", "--type", "dsym", "--no-sources", "--wait-for", "60"]
if args.dry_run:
    command.append("--no-upload")
subprocess.run(command + [str(args.dsym)], env=environment, check=True)
