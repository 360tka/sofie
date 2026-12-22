# DoubleBox compose + look switching

Which source → which channel: [`OUTPUT_TOPOLOGY.md`](./OUTPUT_TOPOLOGY.md).
Every durable layer: [`CASPAR-DURABLE-LAYER-MAP.md`](./CASPAR-DURABLE-LAYER-MAP.md).
This page is the DoubleBox compose, the A/B slot mechanics, and camera wiring.

```text
DoubleBox look (claimed slot's channel)
┌────────────────────────────────────────────────────────────┐
│  db_loop frame (118, alpha cutouts; bg baked in)           │
│   ┌──────────────────────────┐  ┌────────────┐             │
│   │  ILU 16:9 (116)          │  │  CAM pane  │             │
│   │  + SRC inside (117)      │  │            │             │
│   │                          │  │  (vMix DVE │             │
│   └──────────────────────────┘  │  layer 1)  │             │
│  ┌───────────────────────────────┴──────────┐              │
│  │  topic L3D (121)            360° bug     │              │
│  └──────────────────────────────────────────┘              │
└────────────────────────────────────────────────────────────┘
```

**LED rule:** the editorial **LED Background** piece usually starts `loops/under_db_loop`
at the first DoubleBox and leaves it running (baseline layer 110, plus headline ILU / pod /
testframe / headline SFX). No `l3d-*`, no intro, no db_loop, no story VT on LED.

---

## A/B slot ping-pong

Two identical look channels (A=ch2, B=ch3) feed vMix look inputs. The generated
`LookSlotSequence` gives every look-bearing Take the **idle** slot — the
opposite of the last claim — so the incoming look always LOADBGs off-air before
the vMix stinger airs it. Non-look parts (Remote / Titles / DVE) `peek()` the
last slot as a stable underlay.

Generation-time slot claims remap the `*_b` layers; runtime arming sees the real
next part (`onSetAsNext`) and also handles cross-segment / re-next cases.

## db_loop phase-lock

`loops/db_loop` (layer 118) is only ever opacity-switched, never EMPTY/paused:

| Situation | Object |
|-----------|--------|
| DoubleBox part, claimed slot | `MIXER …-118 OPACITY 1` at Take (start 0) |
| DoubleBox part, other slot | `OPACITY 1` at the outgoing part's offAirMs — frame stays dressed while off-air |
| Non-frame look part, claimed slot | `*_db_loop_hold` piece, `OPACITY 0` — stale reveals can't linger on air |
| Next part owns frame, current part armed | idle-preview `OPACITY 1` on the idle slot at `offAirMs + 1500` |

`db_loop` is `OutOnSegmentEnd` on DoubleBox parts only, narrowed to `WithinPart`
when the next part is not a DoubleBox: consecutive DoubleBoxes in one segment keep
the frame, DB→SYN→DB ends it when the SYN starts (the second DB plays a fresh one),
and it dies with the segment — SJV / Šport / Počasie / ZAVER+AVIZO never keep a
stray frame. Production file may be `dp_loop.mov` —
place/symlink as `loops/db_loop`.

**ZAVER+AVIZO is never a DoubleBox.** An active `gfx/ilu-zaver` object vetoes
`isDoubleBoxLook` (stray `doublebox` rawType / `doublebox-ilu` objects cannot
resurrect the shell) and `parseGraphicsFromObjects` drops the stray object.

## Idle preview arm (off-air channel prep)

`armIdleLookPreviewForNext` runs at `onSetAsNext` on the current part's dormant
`look_idle_preview` piece and pushes, at `offAirMs + 1500` ms on the idle
channel:

1. `playing:false`, `volume:0` clones of the next part's clip/ILU media
   (media-identical to the Take object → hot `RESUME`, no producer swap).
2. The vMix look-INPUT clone (camera pre-positioned off-air).
3. `loops/db_loop` `OPACITY 1` when the next part owns the frame.
4. `gfx/pocasie` template with **empty data** — CEF warm-load (~5 s cold);
   the Take then CG UPDATEs into the real template instead of re-ADD.
5. A mute-then-unmute pair on the look input's audio bridge so lingering clip
   audio can't leak onto the program bus during the delay.

Clears the arm would cover are moved from `offAirMs` to the same delayed point;
originals stash on the piece and restore on re-arm / re-next / cancel.

## Pocasie warm-load + replay

`gfx/pocasie` is the slowest template (~5 s CEF + cascade). Mechanics:

- Preview arm puts the template on the idle channel with `data: {}`.
- The Take's own template object enters at `start 0` (keeps the armed template
  alive — a later start would CG STOP and cold re-ADD).
- A `_replay` object at `wipeDurationMs` (`wipe_pocasie` = real 2000 ms) CG
  UPDATEs with the data — the cascade unrolls **after the wipe ends**, on air.
- Same-slot weather→weather Takes keep the template fully live (no re-warm).

## FILL geometry (tune to graphics)

| Region | Layer | FILL `x y xScale yScale` |
|--------|------:|---------------------------|
| Story ILU (DoubleBox left) | look 116 | `0.0219 0.0769 0.6802 0.6824` |
| CAM DoubleBox pane | vMix look-input layer 1 (DVE) | blueprint `PGM_DOUBLEBOX_CAMERA_FILL` `0.2 0.072 0.8 0.8` → layer 1 `{zoom 0.8, panX 0.2, panY ~0.06}` |
| CAM fullscreen (headlines/MOD/ZAVER) | vMix look-input layer 1 | full frame |
| `db_loop` frame | look 118 | full frame alpha |
| Headline ILU (LED) | LED 115 | `0 0 1 1` (media-only prerendered headline path) |

**Tuning the embedded CAM framing:** the blueprints reassert the look input's
layer-1 transform on every Take (`vmixLayerTransformFromFill`), so a manual
vMix tweak on the look input's layer 1 does **not** survive. Tune the camera
**input's own** position/zoom in the vMix preset instead — Sofie never writes
to the camera input itself, so it holds for good. To change the pane geometry
itself, edit `PGM_DOUBLEBOX_CAMERA_FILL`
(`blueprints/packages/blueprints/src/base/studio/applyConfig/mappings/casparcgLayers.ts`).

Soft compositing needs no luma matte: `db_loop` full-frame alpha + MIXER FILL /
vMix DVE crop for the windows.

---

## Camera wiring

The moderator camera is a vMix input (`vmixProgram.cameraInput`), placed on
layer 1 of the active look input — fullscreen or the DoubleBox right window via
vMix DVE. Optional `lookAFeedInput`/`lookBFeedInput` put the Caspar look feed on
layer 2 above the camera (feed mode). **No Caspar ingest channel, no
`route://`, no DeckLink/dshow in AMCP.**

---

## Wipes

vMix stingers: `wipe`→Stinger1, `wipe_sjv`→2, `wipe_sport`→3, `wipe_pocasie`→4. Lead PREVIEW selects the incoming look first (stingers air whatever sits in Preview). No Caspar wipe PLAYs.

Wipe labels record direction (`ILU TO SYN`, `Double Box`, `Spravy JV`, …) — the
file may still be the default `wipe`. Zero/empty RE duration defaults ~2.5 s;
`wipe_pocasie` is capped at its real 2000 ms.

**If wipes never appear:** check the stinger fired (vMix, not Caspar log) and the look NDI feeds.

## Smoke checklist

1. Media on disk: `loops/db_loop`, `loops/bg_loop`, `loops/under_db_loop`,
   `loops/zaver_loop`, `assets/intro_*`,
   `assets/outro`, `assets/bg_pocasie`. vMix plays the wipes as stingers (Caspar does not), but keep shared copies of the wipe files in the media tree under `wipes/` — where the Rundown Editor `wipe` piece `mediaPick` picker (subdir `wipes`) and readiness checks look. `gfx/logo-counter` is a template, not a media file.
2. Templates: `<template-path>/gfx/*.html` from `demo-assets/template/` (no build).
3. `caspar.config`: 4 channels (LED, look A, look B, clean GFX) with NDI on 2/3/4.
4. DoubleBox Take: `PLAY {look}-118 "loops/db_loop"` + `OPACITY 1` on the claimed
   slot; ILU on 116; L3D CG on 121; `MIXER {other}-118 OPACITY 1` at offAir.
5. ZAVER Take: LED `1-115` plays the avízo; **no** `*-118` opacity changes, no
   look-ILU copy.
6. Weather Take: `gfx/pocasie` CG UPDATE at wipe end (2000 ms), not under the wipe.
7. Prep a DoubleBox next: idle channel shows `OPACITY 1` db_loop during the
   preview window — no pop at the Take's wipe.
8. Intro plays on PGM 210 only, never LED.
