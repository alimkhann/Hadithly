<p align="center">
  <img src="site/assets/hadithly-icon.png" width="72" height="72" alt="">
</p>
<h1 align="center">Hadithly</h1>
<p align="center">
  <strong>Read hadith in your language.</strong><br>
  Read the Arabic alongside a translation, with the source close at hand.
</p>
<p align="center">
  <a href="https://hadithly.app">Website</a> ·
  <a href="#how-reading-works">How reading works</a> ·
  <a href="#run-locally">Run locally</a>
</p>

![The Hadithly welcome screen in the website’s 3D iPhone frame, set inside a sandstone canyon.](docs/images/hadithly-readme.webp)

<sub>Adapted [iPhone model by Ranguel](https://sketchfab.com/3d-models/iphone-18-pro-max-00c7189b1cb84cc79dc4d919400f3f03) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)</sub>

The website is live. The iOS and Android apps are in development.

## How reading works

- **Read for free, without an account.** Browse collections, search for a passage, and download available editions for offline reading.
- **See where the text comes from.** Published translations carry source credits. When a published translation isn't available in your language, Hadithly can offer a labeled AI translation where permitted. A paid plan raises the AI usage limit, not the price of reading published texts.
- **Keep your place.** Save passages and notes, then pick up where you left off. An account adds private sync across devices.

## In this repository

| Directory | What it contains |
| --- | --- |
| [`ios/`](ios/) | Native SwiftUI app · iOS 17+ |
| [`android/`](android/) | Native Jetpack Compose app · Android API 26+ |
| [`backend/`](backend/) | Shared Convex backend for reading, translations, and sync |
| [`site/`](site/) | Public website, support, and hadith reference pages |

## Run locally

From the repository root, run the backend Reader smoke test with Node.js 22. It uses synthetic data and needs no provider keys, sign-in, or Convex deployment.

```sh
npm ci --prefix backend
node scripts/generate-convex-api-local.mjs --bootstrap
npm --prefix backend run typecheck
npm --prefix backend test -- convex/readerVolumePage.test.ts
```

For the native apps, start with the [build and quality checks](docs/CODE_GUIDE.md#run-the-quality-checks). For a running backend, follow the [local Convex setup](backend/README.md#local-development).

[Architecture](docs/ARCHITECTURE.md#where-to-start) · [Design](DESIGN.md) · [Product boundaries](CONTEXT.md#product-boundaries) · [Project workflow](AGENTS.md)
