# Font license records

## App interface font

| Font | Pinned source | SHA-256 | License verified |
| --- | --- | --- | --- |
| Sora variable | [Google Fonts, commit 69109d1](https://github.com/google/fonts/tree/69109d1f48319d1d474a8d2f70018efc2346a3a7/ofl/sora) | `84ff7096ae3ec6c8be47d906d1a0ba4de7f2ce78c615275c77301964a316e16c` | SIL OFL 1.1, 2026-12-18 |

## Translation fonts

The following unmodified variable fonts are bundled on both platforms under
the SIL Open Font License 1.1. Their full license and copyright notices ship
beside the font assets. Unsupported characters use the platform font fallback.
The default remains the platform system font.

| Font id | Pinned source | SHA-256 | License verified |
| --- | --- | --- | --- |
| `literata` | [Google Fonts, commit 4e5f06d](https://github.com/google/fonts/tree/4e5f06dbb274a27ebe71ed54ea706b3ee40eabd9/ofl/literata) | `b41138c9373112f32abb589cc22e8674b06ed4048b0c513be922bdd26f274440` | 2026-11-11 |
| `noto-sans` | [Google Fonts, commit 8b0a1d0](https://github.com/google/fonts/tree/8b0a1d0f5983c89bc2b93f1b5fb55f9e252744b5/ofl/notosans) | `bfb7bb691513f12e734dc346c03a03f784912432d7e3fa8e56efcf906fe86b3d` | 2026-11-11 |

The license texts are `Literata-OFL.txt` and `NotoSans-OFL.txt` in the iOS
Fonts directory, and `literata-OFL.txt` and `noto-sans-OFL.txt` in Android's
`assets/font-licenses` directory.

## Arabic fonts

F2 introduced the `arabicFont` preference contract. R4 bundled the three
licensed faces below on both platforms. This file records the license status
of every candidate id so bundling never ships an unlicensed font. A font may
not be bundled in either app until its record here reads `verified` with a
re-check date.

| Font id | Family | Source | License | Redistribution | Status | Verified |
| --- | --- | --- | --- | --- | --- | --- |
| `amiri` | Amiri | https://github.com/aliftype/amiri (bundled from google/fonts `ofl/amiri`, Amiri-Regular.ttf, sha-256 `ab391c41…70cfcd7`) | SIL Open Font License 1.1 with font exception intent per upstream | Permitted with OFL terms; reserved names apply (no derivatives under the Amiri name) | bundled (iOS + Android) | 2026-09-09 (OFL.txt downloaded with the font and attached beside the binary) |
| `scheherazade-new` | Scheherazade New | https://software.sil.org/scheherazade/ (bundled from google/fonts `ofl/scheherazadenew`, ScheherazadeNew-Regular.ttf, sha-256 `794bac8d…3d283b3`) | SIL Open Font License 1.1 | Permitted with OFL terms; reserved names apply | bundled (iOS + Android) | 2026-09-09 (OFL.txt downloaded with the font and attached beside the binary) |
| `noto-naskh-arabic` | Noto Naskh Arabic | https://fonts.google.com/noto (bundled from google/fonts `ofl/notonaskharabic`, NotoNaskhArabic variable, sha-256 `67b5a525…e6fab72f`) | SIL Open Font License 1.1 | Permitted with OFL terms; reserved names apply | bundled (iOS + Android) | 2026-09-09 (OFL.txt downloaded with the font and attached beside the binary) |
| `system` | Platform default | iOS / Android system fonts | Platform license, no redistribution | Ship as-is | verified | 2026-09-07 |

Bundled license text locations:

- iOS: `ios/Hadithly/Resources/Fonts/{Amiri,ScheherazadeNew,NotoNaskhArabic}-OFL.txt`
- Android: `android/app/src/main/assets/font-licenses/{amiri,scheherazade-new,noto-naskh-arabic}-OFL.txt`

Rules carried forward from `docs/PLAN.md` and `docs/REFERENCE_AUDIT.md`:

1. Only fonts with verified redistribution licenses may be offered.
2. Accessing a font online does not count as permission to bundle it.
3. R4 must attach the actual license text next to the font files and re-verify
   each record above before the first release build ships a bundled face.
4. The preference contract accepts unknown font ids and falls back to
   `system`, so a future licensed addition never breaks older clients.
