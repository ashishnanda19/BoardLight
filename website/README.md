# Boardlight website

A static download page for the Mac app: plain HTML, CSS and JavaScript, no build step, no cookies, no tracking.

## Update it after a new build

```sh
# 1. Build Release and make the DMG in dist/ (Boardlight-<version>-preview.dmg)
# 2. Copy the DMG, version, size, SHA-256, prices and screenshots into the site
website/scripts/sync.sh
```

`sync.sh` writes `downloads/Boardlight.dmg`, `assets/release.js` (version, size, checksum, date), `assets/prices.js` (from the app's `price_config.json`, so the site and the app always show the same prices) and `assets/shots/*.jpg` (from `/screenshots`).

`downloads/Boardlight.dmg` is committed, because Vercel builds the site from the repo. Commit it again after `sync.sh`.

## Preview locally

```sh
cd website && python3 -m http.server 8765
# open http://127.0.0.1:8765
```

Opening `index.html` directly also works.

## Host it

Vercel is set up by `vercel.json` in the repo root: pushing to `main` publishes this folder, together with the server ([server](../server/README.md#on-vercel)).

Any static host works (GitHub Pages, Netlify, Cloudflare Pages, S3). Upload the whole `website/` folder, including `downloads/`. If the host limits file size, put the DMG on a release page or bucket and change `file` in `assets/release.js` (and the `href` on the download buttons) to that URL.

## Before a public release

- The preview DMG is ad-hoc signed and not notarized, so macOS blocks it until users click Open Anyway in System Settings → Privacy & Security. A Developer ID signature and notarization remove that step.
- Paid plans show "Opens with 1.0" and have no checkout yet.
