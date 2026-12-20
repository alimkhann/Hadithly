# Build the Hadithly website preview

The checked-in website shows the canyon, both 3D phones, and their welcome screens.
In this public source version the phone's Get started action opens the waitlist.

The longer walkthrough includes recordings of published reading text. Keep that
media in the separately authorized deployment package, not in this public
repository. The [pinned inventory](evidence/HAD-94-web-preview.json) is the exact
set of files from the existing canyon release.

To reproduce the full walkthrough where its media is authorized, work in an
isolated copy of `site/`. Set aside that copy's `assets/app-preview` directory
and populate a new directory in its place:

```sh
python3 scripts/assemble-website-preview.py \
  /path/to/authorized/release/site/assets/app-preview \
  /path/to/staged/site/assets/app-preview
```

The assembler copies the pinned files only, after verifying every hash; it does
not fetch material, publish the output, or overwrite a directory. Website
analytics uses the existing private `HADITHLY_WEB_POSTHOG_TOKEN` deployment
variable when configured; no token belongs in source or preview evidence.

## Scene styles

The dark scene routes share their palette, spacing, corners, and interface font
roles in scene.css. Keep light support and status pages on their existing
separate stylesheet. The glass, motion, and scene styles own their individual
shadows, gradients, and responsive artwork recipes. The bundled font-face CSS
registers only the two font resources; apply them through scene typography roles.
