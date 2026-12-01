# The Lioness Kingdom — Artwork Manifest
This repository is currently private. Public Markdown image display requires a separately approved public asset location; do not publish private game records or change repository visibility without permission.

## Approved artwork
No existing PNG assets were found in the repository on 1 December 2026. Images must not be invented, regenerated, or replaced with image-search results.

## Image locations
- `images/emblems/` — approved lion emblem
- `images/characters/` — Solantha and other approved characters
- `images/expressions/` — individual character expressions
- `images/landscapes/` — approved kingdom scenes
- `images/maps/` — approved illustrated atlas assets
- `images/treasures/` — earned jewels and magical objects
- `images/sanctuary/` — sanctuary pieces and furnishings
- `images/rewards/` — medallions and honours

## Adding an asset
1. Retrieve the existing approved original from its authorized source.
2. Preserve the original and verify that the asset may be publicly displayed.
3. Upload the original binary without re-encoding or resizing, then record its exact pathname and source.
4. Verify that its public image URL loads without authentication before using it in ChatGPT Markdown.
5. Add an entry in `artwork-manifest.json` and use that path within the website.
6. If no approved artwork is available, show text rather than substitute art.

The website reads `artwork-manifest.json` and displays only files listed in it. The ChatGPT interface should use the same verified image URLs and native interactive controls. Website controls do not automatically synchronize with the ChatGPT conversation.
