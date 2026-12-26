#!/usr/bin/env python3
import argparse
import base64
import copy
import os
import re
import shutil
import subprocess
from pathlib import Path

import yaml

from local_convex import debug_profile, validate

BUNDLE = "com.hadithly.live-preview.functional"
TARGET = "HadithlyFunctionalPreview"


def inputs(platform, override, environment, owner_corpus=False):
    endpoint, qa_key = debug_profile(override or "")
    if owner_corpus and (override or not qa_key):
        raise ValueError("Owner corpus requires the existing authorized private LAN profile.")
    if endpoint == "http://localhost:3210":
        endpoint = "http://127.0.0.1:3210"
    if validate(endpoint) != endpoint or not endpoint.startswith("http://"):
        raise ValueError("Use the trusted local Convex profile or an explicit private IPv4 origin.")
    if endpoint.startswith("http://localhost:") or (
        platform == "device" and endpoint.startswith("http://127.0.0.1:")
    ):
        raise ValueError("Use the Mac's private LAN IPv4 address for the device preview.")
    key = environment.get("HADITHLY_PREVIEW_CLERK_PUBLISHABLE_KEY", "")
    issuer = environment.get("HADITHLY_PREVIEW_CLERK_ISSUER", "")
    if not re.fullmatch(r"pk_test_[A-Za-z0-9_-]{1,254}={0,2}", key) or not re.fullmatch(
        r"https://[a-z0-9-]+\.clerk\.accounts\.dev", issuer
    ):
        raise ValueError("Set the authorized Development Clerk public key and matching issuer.")
    data = key.removeprefix("pk_test_")
    if base64.b64decode(data + "=" * (-len(data) % 4), altchars=b"-_", validate=True) != (
        issuer.removeprefix("https://") + "$"
    ).encode("ascii"):
        raise ValueError("The Development Clerk public key and issuer do not match.")
    return endpoint, key, qa_key if owner_corpus else None


def prepare(output, endpoint, key, qa_key=None, native_apple_sign_in=False,
            device_injection=False, simulator_injection=False):
    ios = Path(__file__).resolve().parents[1] / "ios"
    source = yaml.safe_load((ios / "project.yml").read_text())
    target = copy.deepcopy(source["targets"]["Hadithly"])
    for item in target["sources"]:
        item["path"] = str((ios / item["path"]).resolve())
        if item["path"] == str(ios / "Hadithly"):
            item.setdefault("excludes", []).extend(["Info.plist", "Hadithly.entitlements"])
    appearance_sample = ios / "Hadithly/Resources/ReaderAppearanceBukhari.json"
    if qa_key is not None and appearance_sample.is_file():
        target["sources"].append({"path": str(appearance_sample), "buildPhase": "resources"})
    target["dependencies"] = [item for item in target["dependencies"] if "target" not in item]
    for field in ("configFiles", "preBuildScripts", "postBuildScripts", "entitlements", "attributes"):
        target.pop(field, None)
    target["info"]["path"] = str(output / "Info.plist")
    props = target["info"]["properties"]
    for field in ("CFBundleURLTypes", "LocalQaKey", "HadithlyReleaseChannel"):
        props.pop(field, None)
    props.update({
        "CFBundleDisplayName": "Hadithly Local",
        "CFBundleURLTypes": [{"CFBundleURLName": BUNDLE, "CFBundleURLSchemes": [BUNDLE]}],
        "ConvexURL": endpoint, "ClerkPublishableKey": key,
        "RevenueCatAPIKey": "", "ProtectedCorpusEnabled": "NO", "DiagnosticsDSN": "", "DiagnosticsEnvironment": "development",
        "PrivacyPolicyURL": "https://hadithly.app/privacy", "TermsOfUseURL": "https://hadithly.app/terms",
        "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},
        "NSLocalNetworkUsageDescription": "Read from the private Hadithly development server.",
    })
    if qa_key is not None:
        if validate(endpoint, qa_key) != endpoint:
            raise ValueError("The owner capability is bound to the private LAN origin.")
        props["LocalQaKey"] = qa_key
    settings = target["settings"]["base"]
    for field in ("CODE_SIGN_ENTITLEMENTS", "APP_ATTEST_ENVIRONMENT"):
        settings.pop(field, None)
    settings.update({
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE,
        "SWIFT_OBJC_BRIDGING_HEADER": str(ios / "Hadithly/Hadithly-Bridging-Header.h"),
        "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": "Apple Development", "SKIP_INSTALL": "YES",
    })
    if native_apple_sign_in:
        entitlements = output / "HadithlyFunctionalPreview.entitlements"
        target["entitlements"] = {
            "path": str(entitlements),
            "properties": {"com.apple.developer.applesignin": ["Default"]},
        }
        target["attributes"] = {"SystemCapabilities": {"com.apple.SignInWithApple": {"enabled": 1}}}
        settings["CODE_SIGN_ENTITLEMENTS"] = str(entitlements)
    conditions = "DEBUG HADITHLY_DEVICE_LIVE_PREVIEW HADITHLY_FUNCTIONAL_LOCAL_PREVIEW"
    if device_injection or simulator_injection:
        conditions += " HADITHLY_ENABLE_LOCAL_INJECTION"
        settings.update({
            "ENABLE_USER_SCRIPT_SANDBOXING": "NO",
            "ENABLE_DEBUG_DYLIB": "NO",
            "EMIT_FRONTEND_COMMAND_LINES": "YES",
            "OTHER_LDFLAGS": "$(inherited) -Xlinker -interposable",
        })
    if device_injection:
        props["NSLocalNetworkUsageDescription"] = "Connect to the private Hadithly development server and the Mac's temporary InjectionIII session."
        target["postBuildScripts"] = [{
            "name": "Package local device injector",
            "basedOnDependencyAnalysis": False,
            "script": """set -eu
[ "$CONFIGURATION" = "Debug" ] && [ "$PLATFORM_NAME" = "iphoneos" ] && [ "$PRODUCT_BUNDLE_IDENTIFIER" = "com.hadithly.live-preview.functional" ]
RESOURCES="$HOME/Applications/InjectionIII.app/Contents/Resources"
[ -x "$RESOURCES/copy_bundle.sh" ]
export RESOURCES
mkdir -p "$CODESIGNING_FOLDER_PATH/iOSInjection.bundle/Frameworks"
"$RESOURCES/copy_bundle.sh"
codesign --verify --deep --strict "$CODESIGNING_FOLDER_PATH/iOSInjection.bundle"
""",
        }]
    target["settings"]["configs"] = {"Debug": {
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": conditions,
    }}
    spec = {
        "name": TARGET, "configs": {"Debug": "debug"}, "options": {**source["options"], "createIntermediateGroups": False},
        "packages": source["packages"], "settings": {"base": source["settings"]["base"]},
        "targets": {TARGET: target},
        "schemes": {TARGET: {
            "build": {"targets": {TARGET: ["run"]}},
            **{action: {"config": "Debug"} for action in ("run", "test", "profile", "analyze", "archive")},
        }},
    }
    output.mkdir(mode=0o700, parents=True, exist_ok=False)
    path = output / "project.yml"
    path.write_text(yaml.safe_dump(spec, sort_keys=False))
    subprocess.run(["xcodegen", "generate", "--spec", str(path), "--project", str(output)], check=True)
    lock = Path(f"{TARGET}.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
    (output / lock).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ios / "Hadithly.xcodeproj" / Path(*lock.parts[1:]), output / lock)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--platform", choices=("device", "simulator"), required=True)
    parser.add_argument("--convex-url")
    parser.add_argument("--owner-corpus", action="store_true", help="Use the existing owner-only private LAN QA profile; never distribute this build.")
    parser.add_argument("--native-apple-sign-in", action="store_true",
                        help="Require Sign in with Apple for this isolated Development bundle. The signed profile must grant it.")
    parser.add_argument("--device-injection", action="store_true",
                        help="Opt in to signed InjectionIII in the isolated Debug iPhone target only.")
    parser.add_argument("--simulator-injection", action="store_true",
                        help="Opt in to the installed InjectionIII bundle in the local Debug simulator target.")
    args = parser.parse_args()
    if args.device_injection and args.platform != "device":
        parser.error("Device injection is only supported by the local iPhone target.")
    if args.simulator_injection and args.platform != "simulator":
        parser.error("Simulator injection is only supported by the local simulator target.")
    output = args.output.expanduser().resolve()
    repo = Path(__file__).resolve().parents[1]
    if output == repo or repo in output.parents:
        parser.error("Generate the local project outside the repository.")
    try:
        endpoint, key, qa_key = inputs(args.platform, args.convex_url, os.environ, args.owner_corpus)
    except (OSError, ValueError, KeyError):
        parser.error("Invalid local Convex or Development Clerk configuration. No project generated.")
    prepare(output, endpoint, key, qa_key, native_apple_sign_in=args.native_apple_sign_in,
            device_injection=args.device_injection, simulator_injection=args.simulator_injection)


if __name__ == "__main__":
    main()
