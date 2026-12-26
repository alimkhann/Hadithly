# Icon studio phone artwork

The two compact native phone images are offline 3D renders of Hadithly's
existing website models. There are no third-party app icons or branding from
the design reference, and no new model binaries in the app bundle.

- iPhone 18 Pro Max model: [Ranguel](https://sketchfab.com/3d-models/iphone-18-pro-max-00c7189b1cb84cc79dc4d919400f3f03),
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modified display,
  housing materials, studio lighting, perspective crop and still rendering.
- Samsung S26 Ultra model: [Sagar Modi (@modis1761)](https://sketchfab.com/3d-models/samsung-s26-ultra-7ff228963ea446f39f46a5541f71e352),
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Modified display,
  studio lighting, perspective crop and still rendering.

The existing [Hadithly credits](https://hadithly.app/credits/) give the source
and license. Hadithly is not endorsed by Apple or Samsung.

Regenerate both 720×1000 transparent images with
`python3 scripts/render-icon-studio.py` using Pillow, Playwright and the
repository's vendored Three.js / meshoptimizer. The script serves only local
files on an ephemeral loopback port. The phones stay anchored; live native
pagers draw genuine app icon previews above the screen plane and only the
explicit Apply action changes the installed icon.
