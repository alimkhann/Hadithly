#!/usr/bin/env python3
"""Print iOS simulator route input without contacting an app, account, or device."""

import argparse
import json
import re
from urllib.parse import urlencode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("entry", choices=["daily-widget", "daily-push", "continue-widget"])
    parser.add_argument("--collection", default="bukhari")
    parser.add_argument("--number", default="57")
    parser.add_argument("--display-locale", default="kk", help="Push copy only; not Reader language")
    args = parser.parse_args()
    if args.entry == "continue-widget":
        print("com.hadithly.app://continue")
        return
    if not re.fullmatch(r"[a-z][a-z0-9-]{1,31}", args.collection):
        parser.error("Invalid collection slug")
    if not (args.collection == "muslim" and args.number == "0") and not re.fullmatch(
        r"[1-9][0-9]{0,11}(\.[0-9]{1,12})*", args.number
    ):
        parser.error("Invalid provider number")
    canonical = f"sunnah_now:{args.collection}:{args.number}"
    if args.entry == "daily-widget":
        query = urlencode({"provider": "sunnah_now", "canonicalId": canonical})
        print(f"com.hadithly.app://daily/{args.collection}/{args.number}?{query}")
    else:
        print(json.dumps({
            "aps": {"alert": {"title": "Daily route QA", "body": "Tap to open the exact reference."}},
            "collectionSlug": args.collection,
            "providerHadithId": args.number,
            "provider": "sunnah_now",
            "canonicalId": canonical,
            "locale": args.display_locale,
        }))


if __name__ == "__main__":
    main()
