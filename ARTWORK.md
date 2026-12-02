# The Lioness Kingdom — Artwork Manifest

This repository is **public**. The artwork in `images/` is approved for public display, and every approved image is listed in `artwork-manifest.json`. That file is the single source of truth.

## Approved artwork
All images listed in `artwork-manifest.json` are approved. Each entry has an `id` (for example `RLE-001`), a `title`, a `path`, and a ready-to-use `url`.

Images live in a single folder: `images/`. File names contain spaces, so URLs write each space as `%20`. Always use the `url` field from the manifest exactly as written; never build a URL by hand.

Approved sets include:
- Royal Lioness emblem and seal (`RLE-001`, `RLE-002`)
- Solantha: expressions (`SOL-EXP-001` to `SOL-EXP-011`), humanoid and lioness forms
- Elysara: expressions (`ELY-EXP-001` to `ELY-EXP-014`), canonical portrait (`ELY-HUM-001`)
- Orialis: expressions (`ORI-EXP-001` to `ORI-EXP-013`), humanoid and starweaver forms

## How to show an image in ChatGPT
1. Find the asset's `id` in `artwork-manifest.json`.
2. Display it with Markdown on its own line, with a blank line above and below:

   `![Short description](URL-from-manifest)`

3. Use only the `url` values from the manifest. Do not invent, regenerate, or substitute images, and do not use image-search results.
4. If a needed image is **not listed in the manifest**, show text instead and say the artwork has not been added yet. Do not describe a listed image as "unavailable" or "awaiting approval".

## Adding an asset
1. Upload the original image to `images/` without re-encoding.
2. Add an entry to `artwork-manifest.json` with its `id`, `title`, `path`, and `url`.
3. Open the `url` in a browser without signing in to confirm it loads.
4. Keep private game records out of this repository, because it is public.

## Note on file size
Images are about 3 MB each. If images load slowly or fail on a phone, add smaller copies (about 1000 px wide, under 1 MB) and point the manifest `url` at those.
