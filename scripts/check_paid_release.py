import argparse
import re
import sys
from pathlib import Path

IOS = "ios/ProductionSecrets.xcconfig"
ANDROID = "android/production.secrets.properties"
KEYS = {
    IOS: ("CLERK_PUBLISHABLE_KEY", "REVENUECAT_API_KEY", "PRIVACY_POLICY_URL", "TERMS_OF_USE_URL"),
    ANDROID: ("clerk.publishableKey", "revenuecat.apiKey", "privacy.url", "terms.url"),
}


def client_values(path, platform):
    values = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith(("//",) if platform == IOS else ("#", "!")):
            continue
        name, separator, value = line.partition("=")
        name = name.strip()
        if not separator or not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or line.endswith("\\"):
            raise ValueError("Unsupported setting syntax")
        if name not in KEYS[platform]:
            continue
        if name in values:
            raise ValueError("Duplicate setting")
        value = value.strip()
        if platform == IOS:
            value = value.partition("//")[0].strip().replace("$()", "")
        values[name] = value
    return [values.get(key, "") for key in KEYS[platform]]


def public_key(value, prefix):
    return bool(re.fullmatch(prefix + r"[a-zA-Z0-9_-]+={0,2}", value)) and not any(
        token in value.lower() for token in ("your_", "placeholder", "example")
    )


def failures(root):
    clerks = set()
    for platform, sdk_prefix in [(IOS, "appl_"), (ANDROID, "goog_")]:
        try:
            clerk, purchases, privacy, terms = client_values(root / platform, platform)
        except (OSError, ValueError):
            yield f"{platform} is missing, unreadable or ambiguous"
            continue
        if not public_key(clerk, "pk_live_"):
            yield f"{platform} needs a production Clerk publishable key"
        else:
            clerks.add(clerk)
        if not public_key(purchases, sdk_prefix):
            yield f"{platform} needs a platform-specific public RevenueCat SDK key"
        for name, value in [("privacy", privacy), ("terms", terms)]:
            if not re.fullmatch(r"https://(?:www\.)?hadithly\.app/" + name + r"/?", value):
                yield f"{platform} needs the Hadithly HTTPS {name} URL"
    if len(clerks) > 1:
        yield "The apps use different Clerk publishable keys"


def main():
    parser = argparse.ArgumentParser(description="Check the two local production files without printing values.")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    problems = list(failures(parser.parse_args().root))
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        return 1
    print("Production file formats match. Verify the built apps, signing, vendor projects and transactions separately.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
