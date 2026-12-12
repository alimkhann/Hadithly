# Fast iOS splash preview

On a Mac with the SwiftUI SDK:

```sh
python3 scripts/ios-preview/render_splash.py --watch --output /tmp/hadithly-splash.png
```

Open the PNG, or have the agent read it again after each edit. To inspect part of the sweep at a different viewport:

```sh
python3 scripts/ios-preview/render_splash.py --scene original --phase 0.27 --size 402 874
```

The script renders the actual splash artwork source, scene colors and assets. It compiles one small Swift file with the macOS SDK and reuses that binary on asset-only edits during watch mode. It does not open Xcode, build Hadithly, start a simulator, sign anything, or contact the backend. Stop it with Ctrl+C. Scratch binaries are removed on exit.

This is a frame review tool, not an iOS simulator or a hot-patch of the running app. It can check composition, cropping, contrast and the wordmark sweep at a specific phase. Use one app build after a batch to verify native glass, RealityKit, gestures and system launch behavior. If the production artwork interface changes, the script stops rather than rendering an outdated copy.
