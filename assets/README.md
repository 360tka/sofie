# Shared Sofie manifests (megarepo source of truth)

Piece / part / segment type manifests and the SPRÁVY smoke rundown live **here** —
in the `tojemoc/sofie` megarepo — not in `sofie-demo-blueprints` or `unopus`.

Caspar channel/layer map (LED 1, look A/B 2/3, clean GFX 4; the camera is a vMix
input, DoubleBox ILU = look **116**):
[`docs/integration/OUTPUT_TOPOLOGY.md`](../docs/integration/OUTPUT_TOPOLOGY.md).

| File | Purpose |
|------|---------|
| `sofie-rundown-editor-piece-types.json` | Piece type definitions and GFX preview templates |
| `sofie-rundown-editor-part-types.json` | Part presets (ILU, DoubleBox, SYN, GFX, Intro, …) |
| `sofie-rundown-editor-segment-types.json` | Segment presets (Headlines, Opening, …) |
| `spravy-v3-smoke-rundown.json` | End-to-end smoke rundown (`spravy-v3-smoke`) |

Piece types are kept in sync with the smoke rundown. Sofie **Intro** parts need
piece type **`intro`** (“Intro overlay” — alpha/znelka on **clean-GFX 4-210**, never
LED), not a plain `video`. Also keep `bg-loop` and `wipe`. Thematic DoubleBox
parts use piece type **`doublebox-ilu`** (look-feed left window) — not `headline` —
plus `l3d-tema` + `camera`. Legacy demo pieces
`remote` / `split` / `guest` (and part presets REMI / DVE / Guest) were removed.

Smoke Intro uses `assets/intro_michal` (disk `assets/intro_michal.mov`). LED
allow-list is **headline ILU + loop + pod only**: editorial **LED Background**
(`bg-loop`) and `pod-headline` pieces — there is no baseline loop. Presenter MOD
and other L3Ds ride the **clean-GFX / look** feeds. See integration log and
`docs/integration/RE-READINESS-AND-PLAYOUT-UX.md`.
Standalone **SRC** piece type id is `source` → Caspar template **`gfx/source`**
(demo-assets `template/gfx/source.html` / deploy `gfx/source.html`). Preview
id `source`. If the pill does nothing on air, confirm that HTML template is on
the Caspar template path and Sofie Reset Rundown after reload.

Wipes: piece type `wipe` → a vMix stinger on the Take, chosen by file (`wipes/wipe` →
`Stinger1`, `wipe_sjv` → `Stinger2`, `wipe_sport` → `Stinger3`, `wipe_pocasie` →
`Stinger4`). Caspar never plays wipe files; load the same `.mov` files into the vMix
stinger slots. Canonical map: `docs/integration/OUTPUT_TOPOLOGY.md`; see also
`docs/integration/DOUBLEBOX-PGM.md`.

## Media folder layout (`bg-loop`, wipe, clips, assets)

Three different strings get confused — keep them separate:

| Role | Example | Notes |
|------|---------|--------|
| **Disk filename** | `clips/<yy-mm-dd>/HEADLINE1.mov` (or `.mp4`) | Real file under `casparcgMediaFolder` / ingest root |
| **Piece / ExpectedPackage path** | Prefer disk name with extension for clips (`clips/<yy-mm-dd>/HEADLINE1.mov`) | Package Manager `LOCAL_FOLDER` looks up this exact relative path |
| **Caspar PLAY path** | `clips/<yy-mm-dd>/HEADLINE1` | What blueprints put on the timeline after `toCasparPlayPath` (strips `.mp4`/`.mov`/…). Caspar resolves it to the on-disk file |

CLS media listings also omit extensions; that is Caspar’s inventory display, **not** the contract for RE payloads or Package Manager paths. This blueprints stack uses extensionless values only as **PLAY** paths (and for some loops/wipes/assets piece `fileName`s that are then mapped for PM via `toPackageManagerPath` → `.mov`).

**Package Manager vs Caspar:** Sofie Core readiness (“can't be found on the
playout system”) checks ExpectedPackage paths with a `LOCAL_FOLDER` lookup —
that needs the **disk filename including extension**. Demo blueprints map
extensionless `loops/` / `wipes/` / `assets/` PLAY-style paths to `.mov` when
emitting ExpectedPackages (`toPackageManagerPath`); timeline `PLAY` still uses
`toCasparPlayPath`. Prefer storing clips with their real extension
(disk: `clips/<yy-mm-dd>/HEADLINE1.mov`) so PM does not have to guess.

```text
<casparcgMediaFolder>/
  loops/bg_loop.mov           ← disk; PLAY / piece path often `loops/bg_loop`
  loops/db_loop.mov           ← DoubleBox compositing frame (alpha, 32s, bg_loop baked in)
  loops/bg_music_a.wav        ← A-block background music
  loops/bg_music_c.wav        ← C-block background music (declared from Šport)
  wipes/wipe.mov              ← vMix Stinger1 file; piece path `wipes/wipe` (SFX embedded)
  assets/intro_michal.mov     ← disk; intro piece `fileName` often `assets/intro_michal`
  clips/<yy-mm-dd>/HEADLINE1.mov
                              ← daily disk filename (ILU / VT); PLAY → `clips/<yy-mm-dd>/HEADLINE1`
  clips/<yy-mm-dd>/ILU ….mp4
  clips/<yy-mm-dd>/SYN ….mp4
```

- Editorial clips are date-scoped: `clips/<yy-mm-dd>/<file>`. Loops, wipes, and assets
  remain two levels (`<subdir>/<file>`). There is no `spravy/<rundownId>/…` nesting.
- Legacy flat clip paths (`clips/HEADLINE1.mov`) predate the daily-folder contract. To
  migrate a show, create its `clips/<yy-mm-dd>/` folder, move only that show's editorial
  clips and final vMix recording there, and update the Rundown Editor `fileName` /
  `iluFile` values to include the date folder. Do not move `loops/`, `wipes/`, or
  `assets/` into the date folder.
- Rundown Editor `mediaPick.subdir` (`loops` / `wipes` / `clips` / `assets`) only
  scopes the picker UI under the ingest root — the saved `fileName` must include
  the full relative path, including `clips/<yy-mm-dd>/` for editorial clips.
- `bg-loop` plays on LED ClipPlayer1 (layer 110) only. There is no baseline loop:
  the LED is empty until the first `bg-loop` piece, which is sticky
  (`OutOnRundownEnd`) until the next `bg-loop` piece replaces it. Smoke carries
  `loops/bg_loop.mov` on the first headline, `loops/under_db_loop.mov` on the first
  topic DoubleBox and `loops/zaver_loop.mov` on Záver; no `bg-loop` piece on Intro.
  There is no look-channel fallback loop.
- `db_loop.mov` is the **DoubleBox compositing frame** — a 32-second alpha loop
  with `bg_loop` baked in plus the blue animated border with two cutouts (left =
  ILU/content, right = camera). It plays on **look layer 118** (above ILU **116** /
  inside-ILU SRC **117**, below clip 120 / L3D 121) on **DoubleBox Takes only**
  (`OutOnSegmentEnd`, narrowed to `WithinPart` when the next part is not a DoubleBox —
  carries across consecutive DoubleBoxes in one segment); vMix composes the camera beneath the look feed. Headlines,
  post-intro MOD, SYN, and weather stay fullscreen and do not keep `db_loop`.
- `bg-music` piece type selects the music bed on the vMix bed inputs (`bedAInput` /
  `bedCInput`) — Caspar does not play beds. Smoke stores disk paths
  `loops/bg_music_a.wav` / `loops/bg_music_c.wav` in piece `fileName` and includes
  a bed-A piece on `HEADLINE1` and a bed-C swap piece on the first Šport part.
  Caspar layer 80 carries only `assets/headline_sfx`.
- Wipe default duration in blueprints is **2500 ms**. The **cut point** — when the
  screen is fully covered and the underlying input switches — defaults to **380 ms**
  (19 frames @ 50 fps) and is editable per wipe piece via payload `cutPoint`
  (milliseconds) in the Rundown Editor; blueprints fall back to `WIPE_CUT_POINT_MS`
  when unset. Sofie only holds the previous look for each piece's
  `postrollDuration` past Take, so `cutPoint` must not exceed the reserved postroll
  (blueprints reserve ≥2500 ms look postroll by default). Wipe SFX is embedded in
  the stinger `.mov`.
- `intro` must PLAY on **clean GFX** (layer 210). A `404` on
  `PLAY … "clips/<yy-mm-dd>/HEADLINE1"` means the file is missing from the Caspar
  media folder — ingest/copy it; the rundown path is already correct.
- Do **not** put loops under `clips/` — those are editorial clips.
- HTML templates (`gfx/l3d-headline`, `gfx/l3d-tema`, …) live under Caspar
  **template-path**, not the media folder — they are **not** ExpectedPackages
  and do not drive “can't be found on the playout system” (that warning names
  the Sofie **source layer**, e.g. Lower Third / Titles, not `gfx/` vs `pgm/`).

## Consumers

- **Rundown Editor (`rundown-editor/` / unopus)** loads the three type JSON files at
  startup and via **Settings → Connection → Reload type manifests from assets**.
  When nested in this megarepo it resolves `../assets/` from the editor root.
- **Demo Blueprints (`blueprints/`)** uses `spravy-v3-smoke-rundown.json` as the
  ingest smoke-test fixture (same nested-megarepo resolution).

Do not reintroduce copies under `blueprints/assets/` or `rundown-editor/assets/`.
Edit these files in PRs against `tojemoc/sofie`.

## Standalone CI / Docker (pin + checksums)

Standalone clones must **not** download from mutable refs (`main`, `cursor/…`).
Fetch scripts pin an **immutable sofie commit SHA** and verify each file’s **SHA-256**
before exporting `SOFIE_MEGAREPO_ASSETS`. See
[`docs/integration/MEGAREPO-ASSETS-FETCH.md`](../docs/integration/MEGAREPO-ASSETS-FETCH.md)
and [unopus PR #45](https://github.com/tojemoc/unopus/pull/45).

When you change files here, bump the consumer pin **and** checksums in the same follow-up
PR(s) — otherwise CI will fail closed on mismatch.
