"""Build a deployment-local Saved reference overlay through bounded Convex mutations."""

import argparse
import json
import os
import re
import subprocess
from pathlib import Path

from ingest import encode


def seed(backend: Path, entries: list[dict]) -> dict[str, str]:
    settings = (backend / ".env.local").read_text().splitlines()
    if "CONVEX_DEPLOYMENT=anonymous:anonymous-agent" not in settings or not any(
        re.fullmatch(r"CONVEX_URL=http://127\.0\.0\.1:[0-9]+", line) for line in settings
    ):
        raise ValueError("Select an isolated anonymous loopback Convex deployment")
    env = {key: value for key, value in os.environ.items() if not key.startswith("CONVEX_")}
    env["CONVEX_AGENT_MODE"] = "anonymous"
    result = {}
    for offset in range(0, len(entries), 128):
        batch = entries[offset:offset + 128]
        output = subprocess.check_output(
            [
                str(backend.resolve() / "node_modules/.bin/convex"), "run",
                "offlineDumps:prepareDevelopmentContentReferences", json.dumps({"entries": batch}),
            ],
            cwd=backend, env=env, text=True, timeout=30,
        )
        ids = json.loads(output)
        result.update((entry["number"], identifier) for entry, identifier in zip(batch, ids, strict=True))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", type=Path)
    parser.add_argument("entries", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    mapping = seed(args.backend, json.loads(args.entries.read_bytes()))
    pending = args.output.with_suffix(".pending")
    pending.write_bytes(encode(mapping) + b"\n")
    pending.replace(args.output)
