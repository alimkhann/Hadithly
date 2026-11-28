# Hadithly

Read hadith collections in your language. Clean, calm, and true to the sources.

[hadithly.app](https://hadithly.app) is live. The apps themselves are still in development.

[![hadithly.app](docs/screenshot-site.png)](https://hadithly.app)

- **iOS** — SwiftUI (`ios/`), iOS 17+
- **Android** — Jetpack Compose (`android/`), minSdk 26
- **Backend** — Convex (`backend/`): hadith data, AI translations, reading data

## Why I built this

Most hadith apps are cluttered or mix weak sources with strong ones. I wanted one reading app that stays close to the source texts and tells you plainly when a translation came from AI.

## How it works

Hadithly obtains hadiths through its shared Convex backend. It shows
source attribution and labels AI translations. Routine translation evidence is
checked by automated policy and review. Operators handle exceptions.

Core reading works signed out. Accounts add private sync. Upgrade applies to
AI allowances, while approved and cached text remains available when eligible.
See [the product boundaries](CONTEXT.md#product-boundaries).

## Quickstart

```sh
# backend
cd backend && npm install
npx convex dev
npm run typecheck

# iOS (regenerate after changing project.yml)
cd ios && xcodegen generate
xcodebuild -project Hadithly.xcodeproj -scheme Hadithly \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

# Android (JDK 21)
cd android && ./gradlew assembleDebug
```

Copy `.env.local.example` to `.env.local` and fill in your own keys. Secrets live in Convex env vars and local config files only. They never go into git.

## Product principles

1. Keep reading and private progress at the center.
2. Use attributed sources and label AI translations.
3. Allow personal reading goals and streaks without competition or public progress.

## Built with

- SwiftUI and xcodegen on iOS
- Jetpack Compose (Material 3) on Android
- Convex for the backend, Clerk for auth, Gemini for grounded translation drafts
- Sunnah.now as the source-text provider

## Development

[AGENTS.md](AGENTS.md) describes the Codex workflow. The active roadmap and
work queue live in the private Hadithly Linear workspace.
See [the code guide](docs/CODE_GUIDE.md), [design contract](DESIGN.md), and
[backend setup](backend/README.md).

## Contact

Alimkhan Yergebayev — alimkhan.yergebayev@gmail.com

Project link: [https://github.com/alimkhann/Hadithly](https://github.com/alimkhann/Hadithly). The archived Expo monorepo lives on the `archive/legacy` branch.
