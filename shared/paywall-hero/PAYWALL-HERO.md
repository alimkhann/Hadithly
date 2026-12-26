# Hadithly+ hero
Original fixed gold plaque and theme-colored wordmark band, designed using the
user-supplied interaction as reference. All branding and engraved artwork is
original to Hadithly. The alpha channel of plate-height.png is a scalar relief
map; the native Metal and AGSL shaders derive normals, use two studio-light
specular lobes, a warm conductor reflectance and a fixed orthographic viewer.
Only the reflection vector changes with motion. The static PNG is a matching
neutral-lit CPU reference for reduced-motion, lower-power and older devices.
The complete shared resource is under 350 KB.

Regenerate with python3 scripts/generate-paywall-hero.py (Pillow and NumPy).
The optional --proof path exports dark and left/neutral/right light
orientations, and verifies that the silhouette never moves or changes alpha.
The band is a transparent repeating tile of the existing Hadithly wordmark and a subtle foil edge. Native renderers supply the current paywall accent as a solid underlay; no duplicated theme-specific textures.
