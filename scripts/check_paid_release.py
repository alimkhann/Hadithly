import argparse
import base64
import os
import re
import sys
from pathlib import Path

from local_convex import PRODUCTION

IOS = "ios/ProductionSecrets.xcconfig"
ANDROID = "android/production.secrets.properties"
PROTECTED_CORPUS = "HADITHLY_PROTECTED_CORPUS_ENABLED"
ISSUER = "clerk.hadithly.app"
BINDINGS = {
    "CLERK_FRONTEND_API_URL": "https://" + ISSUER,
    "CONVEX_URL": PRODUCTION,
    "CONVEX_CLOUD_URL": PRODUCTION,
    "REVENUECAT_ENVIRONMENT": "PRODUCTION",
}
KEYS = {
    IOS: ("CLERK_PUBLISHABLE_KEY", "REVENUECAT_API_KEY", "PRIVACY_POLICY_URL", "TERMS_OF_USE_URL"),
    ANDROID: ("clerk.publishableKey", "revenuecat.apiKey", "privacy.url", "terms.url"),
}


def client_values(path, platform):
    values = {}
    allowed = (*KEYS[platform], PROTECTED_CORPUS, *BINDINGS)
    whitespace = " \t\f" if platform == ANDROID else " \t"
    for line in path.read_text(encoding="utf-8").split("\n"):
        if not line.strip(whitespace) or line.lstrip(whitespace).startswith(("//",) if platform == IOS else ("#", "!")):
            continue
        name, separator, value = line.partition("=")
        name = name.strip(whitespace)
        if not separator or not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or line.endswith("\\"):
            raise ValueError("Unsupported setting syntax")
        if name not in allowed:
            continue
        if name in values:
            raise ValueError("Duplicate setting")
        value = value.strip(whitespace) if platform == IOS else value.lstrip(whitespace)
        if platform == IOS:
            value = value.partition("//")[0].strip().replace("$()", "")
        values[name] = value
    return values


def public_key(value, prefix):
    return bool(re.fullmatch(prefix + r"[a-zA-Z0-9_-]+={0,2}", value)) and not any(
        token in value.lower() for token in ("your_", "placeholder", "example")
    )


def failures(root):
    if os.environ.get(PROTECTED_CORPUS, "").strip() not in ("", "NO"):
        yield "Clear the private corpus build override before checking a paid release"
    production_key = "pk_live_" + base64.b64encode((ISSUER + "$").encode("ascii")).decode("ascii").rstrip("=")
    for platform, sdk_prefix in [(IOS, "appl_"), (ANDROID, "goog_")]:
        try:
            values = client_values(root / platform, platform)
        except (OSError, ValueError):
            yield f"{platform} is missing, unreadable or ambiguous"
            continue
        if values.get(PROTECTED_CORPUS, "") not in ("", "NO"):
            yield f"{platform} enables or references a private corpus setting"
        for setting, expected in BINDINGS.items():
            if setting in values and values[setting] != expected:
                yield f"{platform} has a conflicting {setting} binding"
        clerk, purchases, privacy, terms = (values.get(key, "") for key in KEYS[platform])
        if clerk != production_key:
            yield f"{platform} needs the production Hadithly Clerk issuer"
        if not public_key(purchases, sdk_prefix):
            yield f"{platform} needs a platform-specific public RevenueCat SDK key"
        for name, value in [("privacy", privacy), ("terms", terms)]:
            if not re.fullmatch(r"https://(?:www\.)?hadithly\.app/" + name + r"/?", value):
                yield f"{platform} needs the Hadithly HTTPS {name} URL"


def main():
    parser = argparse.ArgumentParser(description="Check the local production files and private corpus override without printing values.")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    problems = list(failures(parser.parse_args().root))
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        return 1
    print("Paid release inputs match. Verify the built apps, signing, vendor projects and transactions separately.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
