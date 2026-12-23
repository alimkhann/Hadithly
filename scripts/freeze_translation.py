import argparse
import json
import sqlite3
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

DEV = (3126, 65494, 3231, 5776, 65915, 64652)
HOLDOUT = (
    65248, 66038, 3037, 5951, 66161, 6987, 10568, 65740, 5653, 65863,
    4319, 4811, 8392, 65688, 6268, 11306, 6391, 65144, 65934, 3723,
    10885, 64600, 66057, 65390, 66180, 6093, 65636, 4955, 65882, 6764,
)
TARGETS = ("ru", "kk", "es-419", "en", "ky", "uz", "tr", "id", "ur", "fr", "pt-BR", "sw", "hi", "bn")


def freeze(archive):
    pin = json.loads((Path(__file__).parent / "content/hadeethenc-pilot.json").read_bytes())["sources"]["ar"]
    if sha256(archive.read_bytes()).hexdigest() != pin["sha256"]:
        raise ValueError("Wrong Arabic edition")
    groups = {}
    with TemporaryDirectory() as directory, ZipFile(archive) as bundle:
        path = bundle.extract("ar.sqlite", directory)
        db = sqlite3.connect(f"file:{path}?immutable=1", uri=True)
        for split, ids in (("dev", DEV), ("holdout", HOLDOUT)):
            for number in ids:
                (row,) = db.execute(
                    "SELECT version,title,attribution,reference,hadeeth,explanation "
                    "FROM hadeeths WHERE current=1 AND id=?", (number,)
                )
                if number in groups or not all(row) or any(row[4] == x["hadith"] for x in groups.values()):
                    raise ValueError(number)
                groups[number] = dict(split=split, revision=row[0], title=row[1], attribution=row[2],
                                      reference=row[3], hadith=row[4], explanation=row[5])
        db.close()
    return dict(edition="hadeethenc-ar", pin=pin, targets=TARGETS, groups=groups)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    data = json.dumps(freeze(args.archive), ensure_ascii=False, sort_keys=True).encode()
    with args.output.open("xb") as output:
        output.write(data)
    print(sha256(data).hexdigest())
