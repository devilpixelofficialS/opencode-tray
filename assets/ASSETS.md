# Asset Manifest - opencode-tray

Every downloaded, generated, or commissioned asset must be listed here before
it ships. Keep this file current; it is the licence audit trail.

## Rules

- One row per file, even when several files come from the same source.
- `Source` is the page you got it from, not a hotlink used by the app.
- `Licence` must be exact (`Pexels License`, `SIL OFL 1.1`, `ISC`, `CC0 1.0`,
  `Unsplash License`, `Commercial licence #123`, etc.).
- If the licence is unclear, the asset does not ship.
- Do not list secrets, fonts you have not licensed, or scraped brand assets.
- Generated assets (AI images, SVG textures, screenshots) still get a row.

## Manifest

| File | Type | Source | Author | Licence | Used in | Notes |
|---|---|---|---|---|---|---|
| `assets/icons/opencode-tray.ico` | Icon | Installed `@opencode/desktop` 2.5.1, `resources/icons/icon.ico` inside `resources/app.asar` (https://opencode.ai) | OpenCode | MIT (`@opencode/desktop` 2.5.1 `package.json` `"license": "MIT"`) | Reference copy of the tray icon; the hook loads OpenCode's own `resources/icons/icon.ico` from `app.asar` at runtime | 47,600 bytes, unchanged |
| `assets/icons/opencode-tray-32.png` | Image | Installed `@opencode/desktop` 2.5.1, `resources/icons/32x32.png` inside `resources/app.asar` (https://opencode.ai) | OpenCode | MIT (`@opencode/desktop` 2.5.1 `package.json` `"license": "MIT"`) | Embedded base64 fallback tray icon in `dist/opencode-tray-hook.mjs` (built by `src/hook/build.mjs`) | 1,255 bytes, unchanged |
| `assets/icons/opencode-tray-128.png` | Image | Installed `@opencode/desktop` 2.5.1, `resources/icons/128x128.png` inside `resources/app.asar` (https://opencode.ai) | OpenCode | MIT (`@opencode/desktop` 2.5.1 `package.json` `"license": "MIT"`) | Reference only (not shipped at runtime) | 9,013 bytes, unchanged |
| `assets/readme/banner.svg` | Image (SVG) | Original, generated for this project (no external sources) | devilpixelofficialS | OpenCode Tray Public License (no resale) (project licence, see `LICENSE`) | README header banner | 7,355 bytes, hand-written vector artwork (window + tray menu illustration) |
| `assets/readme/lifecycle.svg` | Image (SVG) | Original, generated for this project (no external sources) | devilpixelofficialS | OpenCode Tray Public License (no resale) (project licence, see `LICENSE`) | README window-lifecycle diagram | 4,293 bytes, hand-written vector artwork (3 states + arrows) |

## Attribution

Attribution is not required by the MIT licence, but the source is recorded in
`assets/credits.txt` and in the tray hook bundle.

```
OpenCode icon artwork - OpenCode (https://opencode.ai) - MIT licence
(@opencode/desktop 2.5.1 package.json "license": "MIT")
```

## Removed / rejected assets

Record assets that were removed so they are not accidentally re-added.

| File | Reason | Date |
|---|---|---|
| | | |
