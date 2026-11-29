"""Convert the pinned 138 QuranLab passage configs to local JSONL with DuckDB 1.4.4."""

import argparse
import csv
import json
from pathlib import Path

import duckdb


def convert(root):
    destination = root / "work/quranlab-json"
    destination.mkdir(parents=True, exist_ok=True)
    with (root / "raw/quranlab-configs.csv").open(encoding="utf-8", newline="") as file:
        configs = list(csv.DictReader(file))
    with duckdb.connect() as connection:
        for definition in configs:
            config = definition["config_name"]
            shards = sorted((root / "raw/quranlab" / config).glob("*.parquet"))
            if not shards:
                raise FileNotFoundError(config)
            relation = connection.read_parquet([str(path) for path in shards])
            output_path = destination / f"{config}.jsonl"
            temp_path = output_path.with_suffix(".tmp")
            with temp_path.open("w", encoding="utf-8") as output:
                for values in relation.fetchall():
                    row = dict(zip(relation.columns, values, strict=True))
                    output.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
            temp_path.replace(output_path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    convert(parser.parse_args().root)
