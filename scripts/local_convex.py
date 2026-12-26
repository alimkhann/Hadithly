import argparse
import base64
import binascii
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
LAYERED_EDGE_DEV_SITE = "https://festive-cobra-664.eu-west-1.convex.site"
LAYERED_EDGE_PROD_SITE = "https://giddy-ox-648.eu-west-1.convex.site"
PRODUCTION_CLERK_ISSUER = "clerk.hadithly.app"
PRODUCTION_CLERK_KEY = "pk_live_" + base64.b64encode((PRODUCTION_CLERK_ISSUER + "$").encode("ascii")).decode("ascii").rstrip("=")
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


def configure_testflight_beta(settings, endpoint, env):
    if endpoint != CLOUD_DEVELOPMENT:
        raise ValueError("TestFlightBeta requires the named Cloud Development endpoint.")
    protected = env.get("HADITHLY_PROTECTED_CORPUS_ENABLED", "") or "NO"
    cohort = env.get("HADITHLY_TESTFLIGHT_COHORT_APPROVAL", "")
    if protected not in ("NO", "YES") or (
        protected == "YES" and not re.fullmatch(r"[0-9a-f]{64}", cohort)
    ) or (protected == "NO" and cohort):
        raise ValueError("Protected TestFlight requires an explicit reviewed cohort fingerprint.")
    # The fingerprint is a build review marker, not a credential or entitlement.
    # The hosted server independently checks the authenticated account's live grant.
    if (
        any(env.get(key) for key in ("LOCAL_QA_KEY", "DIAGNOSTICS_DSN"))
        or any(key in settings for key in ("LocalQaKey", "NSAppTransportSecurity", "NSLocalNetworkUsageDescription"))
        or {"DEBUG", "FAWAZ_PREVIEW", "DIAGNOSTICS_VERIFICATION"} & set(
            env.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "").split()
        )
    ):
        raise ValueError("TestFlightBeta cannot include private or debug configuration.")
    if env.get("APP_ATTEST_ENVIRONMENT") != "production":
        raise ValueError("TestFlightBeta requires distribution App Attest.")
    clerk = env.get("CLERK_PUBLISHABLE_KEY", "")
    issuer = env.get("CLERK_FRONTEND_API_URL", "")
    encoded = clerk.removeprefix("pk_test_")
    if not re.fullmatch(r"https://[a-z0-9-]+\.clerk\.accounts\.dev", issuer) or not re.fullmatch(
        r"pk_test_[A-Za-z0-9_-]{1,254}={0,2}", clerk
    ):
        raise ValueError("TestFlightBeta needs the approved Development Clerk issuer and public SDK key.")
    try:
        decoded = base64.b64decode(encoded + "=" * (-len(encoded) % 4), altchars=b"-_", validate=True)
    except binascii.Error:
        raise ValueError("TestFlightBeta Clerk SDK key is malformed.") from None
    if decoded != (issuer.removeprefix("https://") + "$").encode("ascii"):
        raise ValueError("TestFlightBeta Clerk SDK key does not match the configured development issuer.")
    revenuecat = env.get("REVENUECAT_API_KEY", "")
    if not re.fullmatch(r"appl_[A-Za-z0-9_-]+", revenuecat) or any(
        marker in revenuecat.casefold() for marker in ("your_", "placeholder", "example")
    ):
        raise ValueError("TestFlightBeta needs its approved iOS RevenueCat public SDK key.")
    settings["ConvexURL"] = endpoint
    settings["HadithlyReleaseChannel"] = "testflight-beta"
    settings["ProtectedCorpusEnabled"] = protected
    edge = env.get("HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN", "")
    if edge:
        if edge != LAYERED_EDGE_DEV_SITE or protected != "YES":
            raise ValueError("TestFlightBeta edge delivery requires the named Dev site and reviewed protected cohort.")
        settings["LayeredEdgeConvexSiteOrigin"] = edge


def configure_production_edge(settings, endpoint, configuration, env):
    enabled = env.get("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "") or "NO"
    site = env.get("HADITHLY_LAYERED_EDGE_PRODUCTION_SITE_ORIGIN", "")
    cohort = env.get("HADITHLY_LAYERED_EDGE_PRODUCTION_COHORT_APPROVAL", "")
    if enabled == "NO" and not site and not cohort:
        return
    if (
        enabled != "YES"
        or configuration != "Release"
        or endpoint != PRODUCTION
        or site != LAYERED_EDGE_PROD_SITE
        or env.get("CLERK_PUBLISHABLE_KEY") != PRODUCTION_CLERK_KEY
        or env.get("APP_ATTEST_ENVIRONMENT") != "production"
        or env.get("HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN")
        or not re.fullmatch(r"[0-9a-f]{64}", cohort)
        or bool({"DEBUG", "FAWAZ_PREVIEW", "DIAGNOSTICS_VERIFICATION"} & set(env.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "").split()))
    ):
        raise ValueError("Production edge requires the exact release and reviewed cohort.")
    settings["LayeredEdgeProductionEnabled"] = "YES"
    settings["LayeredEdgeProductionSiteOrigin"] = site


def ios():
    source = Path(os.environ["SCRIPT_INPUT_FILE_0"])
    target = Path(os.environ["SCRIPT_OUTPUT_FILE_0"])
    settings = plistlib.loads(source.read_bytes())
    override = os.environ.get("CONVEX_URL", "")
    configuration = os.environ["CONFIGURATION"]
    settings.pop("LayeredEdgeConvexSiteOrigin", None)
    settings.pop("LayeredEdgeProductionEnabled", None)
    settings.pop("LayeredEdgeProductionSiteOrigin", None)
    configure_production_edge(settings, override, configuration, os.environ)
    if configuration == "Debug":
        if os.environ.get("HADITHLY_RELEASE_CHANNEL") == "external-beta":
            settings["HadithlyReleaseChannel"] = "external-beta"
        url, key = debug_profile(override)
        settings["ConvexURL"] = url
        edge = os.environ.get("HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN", "")
        if edge:
            if (edge != LAYERED_EDGE_DEV_SITE or url != CLOUD_DEVELOPMENT or
                    not os.environ.get("CLERK_PUBLISHABLE_KEY", "").startswith("pk_test_")):
                raise ValueError("Invalid private Dev edge build configuration.")
            settings["LayeredEdgeConvexSiteOrigin"] = edge
        if key:
            settings["LocalQaKey"] = key
        settings["NSAppTransportSecurity"] = {"NSAllowsLocalNetworking": True}
        settings["NSLocalNetworkUsageDescription"] = "Connect to the local Hadithly development server."
    elif configuration == "TestFlightBeta":
        configure_testflight_beta(settings, override, os.environ)
    elif override != PRODUCTION or os.environ.get("HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN"):
        raise ValueError
    if (
        configuration == "TestFlightBeta"
        or (configuration == "Debug" and settings.get("HadithlyReleaseChannel") == "external-beta")
    ):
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
    except (OSError, ValueError, KeyError, TypeError) as error:
        if isinstance(error, ValueError) and str(error).startswith(("TestFlightBeta ", "Production edge ")):
            sys.exit(str(error))
        sys.exit("Invalid Hadithly Convex configuration. Check the build override and private local profile.")


if __name__ == "__main__":
    main()
