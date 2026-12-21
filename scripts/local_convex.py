import argparse
import getpass
import ipaddress
import json
import os
import plistlib
import re
import sys
import tempfile
from pathlib import Path

PROFILE = Path.home() / ".config/hadithly/local-convex.json"
CLOUD_DEVELOPMENT = "https://festive-cobra-664.eu-west-1.convex.cloud"
PRODUCTION = "https://giddy-ox-648.eu-west-1.convex.cloud"
PRIVATE = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))


def validate(url, key=None):
    if key is None and url in (CLOUD_DEVELOPMENT, "https://example.invalid"):
        return url
    match = re.fullmatch(r"http://(localhost|[0-9.]+):([1-9][0-9]{3,4})/?", url)
    if not match or not 1024 <= int(match[2]) < 65535:
        raise ValueError
    if key is None and match[1] in ("localhost", "127.0.0.1"):
        return url.rstrip("/")
    address = ipaddress.IPv4Address(match[1])
    if not any(address in network for network in PRIVATE):
        raise ValueError
    if key is not None and not re.fullmatch("[0-9a-f]{64}", key):
        raise ValueError
    return url.rstrip("/")


def configure(url, key):
    if not key:
        raise ValueError
    profile = {"url": validate(url, key), "localQaKey": key}
    PROFILE.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=PROFILE.parent, delete=False) as output:
        json.dump(profile, output)
    os.replace(output.name, PROFILE)


def debug_profile(override):
    if override:
        return validate(override), None
    try:
        mode = PROFILE.stat().st_mode
    except FileNotFoundError:
        return "http://127.0.0.1:3210", None
    if mode & 0o077:
        raise ValueError
    profile = json.loads(PROFILE.read_text())
    key = profile["localQaKey"]
    if not key:
        raise ValueError
    return validate(profile["url"], key), key


def ios():
    source = Path(os.environ["SCRIPT_INPUT_FILE_0"])
    target = Path(os.environ["SCRIPT_OUTPUT_FILE_0"])
    settings = plistlib.loads(source.read_bytes())
    override = os.environ.get("CONVEX_URL", "")
    if os.environ["CONFIGURATION"] == "Debug":
        if os.environ.get("HADITHLY_RELEASE_CHANNEL") == "external-beta":
            settings["HadithlyReleaseChannel"] = "external-beta"
        url, key = debug_profile(override)
        settings["ConvexURL"] = url
        if key:
            settings["LocalQaKey"] = key
        settings["NSAppTransportSecurity"] = {"NSAllowsLocalNetworking": True}
        settings["NSLocalNetworkUsageDescription"] = "Connect to the local Hadithly development server."
    elif override != PRODUCTION:
        raise ValueError
    if settings.get("HadithlyReleaseChannel") == "external-beta":
        settings["NSMicrophoneUsageDescription"] = "Dictate feedback into a draft. Audio is not attached."
        settings["NSSpeechRecognitionUsageDescription"] = "Convert your feedback to editable text on this device."
    target.write_bytes(plistlib.dumps(settings, sort_keys=False))


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="mode", required=True)
    commands.add_parser("configure").add_argument("url")
    commands.add_parser("android")
    commands.add_parser("ios")
    args = parser.parse_args()
    try:
        if args.mode == "configure":
            key = getpass.getpass("Local QA key ") if sys.stdin.isatty() else sys.stdin.readline().strip()
            configure(args.url, key)
        elif args.mode == "android":
            print(debug_profile(os.environ.get("CONVEX_URL"))[0])
        else:
            ios()
    except (OSError, ValueError, KeyError, TypeError):
        sys.exit("Invalid Hadithly Convex configuration. Check the build override and private local profile.")


if __name__ == "__main__":
    main()
