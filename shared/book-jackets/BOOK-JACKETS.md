# Hadithly book jackets

Original Hadithly artwork for the additional works in the pinned Samt v0.1.0
manifest, the three Fawaz selections and the Sunnah.com collection catalogue.
The seven original book assets remain unchanged. The `forty` artwork is for
the composite catalogue entry only, if shown; an individual selection uses
its own canonical cover.

- `catalog.json` maps **explicit** collection identities to one work's cover.
  It does not grant rights, add collections, or identify an edition's publisher.
- `covers/<key>.png`: transparent 720×1080 straight-on closed book for the
  native catalogue, rendered from the matching original jacket.
- `textures/<key>.jpg`: opaque upright 512×768 jacket albedo, with no artificial
  lighting, hinge, paper, ribbon, margins, or backdrop. Apply it to the front
  board of the existing physical book model. The entry's `clothHex` supplies
  the cloth color on the back and spine. Reuse the book geometry instead of
  duplicating models for each work.

Generated with `python3 scripts/generate-book-jackets.py` (Pillow + NumPy,
existing bundled OFL-licensed Sora font). All artwork is original procedural
cloth, foil linework and typesetting; no publisher jacket was downloaded or
reproduced. Both platforms should package the shared folder, not separate
platform-specific copies.

Names are descriptive of the underlying works, not a publisher mark or an
authenticity claim. Sources for work membership: local pinned Samt publisher
manifest documented in `docs/HAD-61_SAMT_PREPARATION.md`, Fawaz catalogue
and the publisher collection index at <https://sunnah.com/>. The additional
three-narrator compilation is listed at <https://sunnah.com/thulathiyyat>.
