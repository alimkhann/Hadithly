"""Restore the inputs by HTTPS URL where the publisher still serves the pinned bytes."""

import argparse
import subprocess
from concurrent.futures import ThreadPoolExecutor
from hashlib import file_digest
from pathlib import Path

from audit import ROOT, load_json


def fetch(source, artifact, destination):
    path = (destination / source["group"] / artifact["path"]).resolve()
    if not path.is_relative_to(destination):
        raise ValueError(f"Artifact escapes its destination: {artifact['path']}")
    if path.exists():
        with path.open("rb") as stream:
            if file_digest(stream, "sha256").hexdigest() == artifact["sha256"]:
                return
        raise ValueError(f"Existing file has different bytes: {path}")

    path.parent.mkdir(parents=True, exist_ok=True)
    part = path.with_name(f"{path.name}.part")
    if parent := artifact.get("poppler_layout_input"):
        pdf = (destination / source["group"] / parent).resolve()
        if not pdf.is_relative_to(destination):
            raise ValueError(f"Derived artifact escapes its destination: {parent}")
        subprocess.run(["pdftotext", "-layout", str(pdf), str(part)], check=True)
    else:
        subprocess.run([
            "curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
            "--retry", "2", "--connect-timeout", "20", "--max-time", "900",
            "--output", str(part), artifact["url"],
        ], check=True)
    with part.open("rb") as stream:
        if file_digest(stream, "sha256").hexdigest() != artifact["sha256"]:
            raise ValueError(f"Publisher returned different bytes for {artifact['url']}. Preserved {part}.")
    part.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--source", action="append", help="Download only these source IDs")
    args = parser.parse_args()
    artifacts = {}
    selected = set()
    for source in load_json(ROOT / "coverage.json")["sources"]:
        if args.source and source["id"] not in args.source:
            continue
        selected.add(source["id"])
        for artifact in source["artifacts"]:
            path = source["group"], artifact["path"]
            if path in artifacts and artifact != artifacts[path][1]:
                raise ValueError(f"Conflicting receipts for {path}")
            artifacts[path] = (source, artifact)
    if args.source and set(args.source) - selected:
        parser.error(f"Unknown sources: {sorted(set(args.source) - selected)}")

    errors = []
    root = args.destination.resolve()
    derived = [pair for pair in artifacts.values() if "poppler_layout_input" in pair[1]]
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = [
            pool.submit(fetch, source, artifact, root) for source, artifact in artifacts.values()
            if "poppler_layout_input" not in artifact
        ]
        for job in jobs:
            try:
                job.result()
            except (ValueError, OSError, subprocess.CalledProcessError) as error:
                errors.append(str(error))
    for source, artifact in derived:
        try:
            fetch(source, artifact, root)
        except (ValueError, OSError, subprocess.CalledProcessError) as error:
            errors.append(str(error))
    if errors:
        parser.exit(1, "\n".join(errors) + "\n")
    print(f"Verified {len(artifacts)} input files.")


if __name__ == "__main__":
    main()
