"""Create the bounded Convex operator plan from a sealed decoded publisher index."""

import argparse
import hashlib
import json
from pathlib import Path

BATCH_SIZE = 128


def reference_plan(data: bytes, expected: str) -> dict:
    index_sha = hashlib.sha256(data).hexdigest()
    if index_sha != expected or len(data) > 2_097_152:
        raise ValueError("Decoded publisher index differs from the sealed release")
    rows = json.loads(data)
    if not isinstance(rows, list) or not 1 <= len(rows) <= 4_096:
        raise ValueError("Invalid publisher index membership count")
    members = [{"number": row["number"], "canonicalId": row["canonicalId"]} for row in rows]
    batches = [members[offset:offset + BATCH_SIZE] for offset in range(0, len(members), BATCH_SIZE)]
    return {
        "indexSHA256": index_sha,
        "batchSHA256s": [
            hashlib.sha256(json.dumps(batch, separators=(",", ":")).encode()).hexdigest()
            for batch in batches
        ],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path)
    parser.add_argument("sha256", help="Decoded index SHA-256 from the sealed release receipt")
    args = parser.parse_args()
    with args.index.open("rb") as stream:
        data = stream.read(2_097_153)
    print(json.dumps(reference_plan(data, args.sha256), separators=(",", ":")))
