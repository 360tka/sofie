# SPRÁVY show flow — LED vs PGM (smoke contract)

Canonical operator sequence for `assets/spravy-v3-smoke-rundown.json` and the
hypercomposed Caspar stack. Topology: [`OUTPUT_TOPOLOGY.md`](./OUTPUT_TOPOLOGY.md).
Durable ch/layer inventory: [`CASPAR-DURABLE-LAYER-MAP.md`](./CASPAR-DURABLE-LAYER-MAP.md).
DoubleBox geometry: [`DOUBLEBOX-PGM.md`](./DOUBLEBOX-PGM.md).
Prerecorded daily workflow/source of truth: [`PRERECORDED-DAILY-WORKFLOW.md`](./PRERECORDED-DAILY-WORKFLOW.md).

## Spine (5 topics — smoke 15.9.2026)

| # | Block | LED (ch1) | Program (vMix look input) | Transition |
|---|-------|-----------|---------------------------|------------|
| 1 | Headlines (3×) | editorial `bg_loop` (headline 1 piece) + fullscreen prerendered ILU | Fullscreen cam + `l3d-headline` on clean GFX + logo-bug | — |
| 2 | Intro | `bg_loop` (still running from headline 1) | Intro overlay (`assets/intro_*`) on PGM layer 210 | — |
| 3 | MOD | `bg_loop` (same piece) | Fullscreen cam + `l3d-mod` | — |
| 4 | Topic DoubleBox | `under_db_loop` (left half black / right half pre-rendered) | `db_loop` (118) over CAM pane + ILU left + topic L3D + bug | Stinger into topic / new story |
| 5 | Topic SYN | `under_db_loop` | Fullscreen SYN + timed `l3d-syn` (+ optional Zdroj) | **Hard cut** from DB (no wipe) |
| 6 | SYN → SYN | `under_db_loop` | Hard cut; L3D duration ends before next SYN | **Hard cut** |
| 7 | SYN → DB (same topic) | `under_db_loop` | Back to DoubleBox | **Hard cut** |
| 8 | SYN → new topic | `under_db_loop` | DoubleBox | **Stinger** |
| 9 | SJV (3–5 SYNs) | `under_db_loop` | Timed `l3d-sjv` over SYNs | `wipes/wipe_sjv` → Stinger2 on **first SYN** |
| 10 | Šport (2–5) | `under_db_loop` | Timed `l3d-sport` (`kicker=ŠPORT`) | `wipes/wipe_sport` → Stinger3 on **first SYN** |
| 11 | Počasie | `under_db_loop` | Transparent `gfx/pocasie` over `assets/bg_pocasie` on the claimed look + logo-bug | `wipes/wipe_pocasie` → Stinger4 + clear previous look's clip/CAM/`db_loop` |
| 12 | Odporúčanie / Závěr Avízo | `zaver_loop` + windowed `ilu-zaver` (~60%) on LED 115 | Full-look CAM + `l3d-odporucanie` — **no** `db_loop`, nothing routed to LED | Normal stinger |
| 12b | optional SYN | `zaver_loop` | Hard cut ILU↔SYN | Hard cut |
| 13 | Outro | `zaver_loop` | `assets/outro` on layer 210 (above everything); mute look-channel audio (SYN / VT / weather) + **no** kolíska / countup SFX | — |

The LED loop is editorial, not segment-name automation: the smoke rundown places an
**LED Background** (`bg-loop`) piece for `under_db_loop` on the first topic DoubleBox. It is
an infinite piece and stays up through téma/SJV/ŠPORT/Počasie until the closing **LED
Background** piece replaces it with `zaver_loop` through Závěr/Avízo and the Outro.
There is no baseline loop: the LED is empty until the first LED Background piece (smoke: `bg_loop` on headline 1).

Timing contract: a piece at `start` 0 (part start) is aligned to the wipe/stinger picture
cut on wiped Takes. A nonzero authored `start` is an explicit editorial override and fires
at that exact offset — even mid-part or ahead of the picture cut — mirroring Music Bed
semantics. Počasie keeps `under_db_loop` in the smoke rundown; operators who want the
fullscreen loop back on the LED for weather can place an LED Background piece
(`loops/bg_loop.mov` from the gfx preset) on the first Počasie part, and it then sticks
until `zaver_loop` replaces it. (The weather look's own full `bg_loop` on the look channel
is separate — it comes from the weather look, not an LED piece.)

The headline pod underlay (`assets/pod_headline.png`, LED 112) is editorial too: a fixed
technical **pod-headline** piece on each headline part (the Headline part preset adds it).
It is segment-scoped, so identical per-part pieces carry it across the headline Takes
without re-playing, and at the headlines→intro segment boundary Caspar plays its 1 s MIX
out-transition — the pod disappears into the intro instead of lingering until the first
post-intro look.

## Editorial elements rule

Every on-screen element comes from an RE piece and appears **only while that piece is
present** — no baseline/automatic graphics. Pieces: `bg-loop` (LED Background, LED 1-110),
`pod-headline` (LED 112), `logo-bug` (Počítadlo countup, clean-GFX 4-123), headline/MOD/topic
L3Ds, `intro`/`outro`, `wipe`. Removing the piece removes the element; nothing refills the
LED or the look channels behind it.

Intentional exceptions (not pieces of their own):

- DoubleBox frame `db_loop` — part of the DoubleBox part type.
- Weather full `bg_loop` on the look channel — part of the weather look, triggered by the
  `wipe_pocasie` wipe piece (there is no fallback `bg_loop` on other looks).
- Config-gated debug channel labels and pre-first-Take rehearsal calibration
  (`assets/testframe`, calibration `db_loop`).
- Pre-first-Take LED dress: from rundown activation until the first Take the LED runs
  the headline `bg_loop` (1-110) + `assets/pod_headline` (1-112) so the recording never
  opens on black. Baseline only (`.before_first_part`); the headline pieces own it after.

Countup (`logo-bug` / Počítadlo) duration: a **nonzero** piece duration ends the countup at
`start + duration`; duration `0`/unset runs it to rundown end.

## How long each piece stays on screen

What deleting an RE piece does on air. Source: blueprint piece lifespans (`develop` @ `a0a10d4b`);
read from code, not verified on air.

**Own part only.** Deleting the piece removes it from that part, nothing else:
Camera, Zdroj, Synchron (SYN), Headline Clip, ILU (DoubleBox), all L3Ds (Téma, Moderátor,
Headline, Synchrón, SJV, Šport, Odporúčanie), Počasie Mapka, Intro overlay, PGM wipe.

**Until the segment ends.** LED Headline Pod (`pod-headline`): once on air it stays through
every later part of the same segment (it mixes out at the headlines→intro segment boundary).
Deleting it from HEADLINE2 changes nothing while HEADLINE1 still has one; delete every earlier
copy in the segment to stop it sooner.

**Until the rundown ends, unless replaced by a later piece of the same type:**

| RE piece | Ends when |
|----------|-----------|
| LED Background (`bg-loop`) | the next LED Background piece |
| Music Bed (`bg-music`) | the next Music Bed. Its *audio* can stop sooner: the Outro fades out and stops every bed while the piece itself stays active, even with no later Music Bed |
| Počítadlo (`logo-bug`) | its own nonzero duration (see above), else rundown end. The piece *is* the countup (`gfx/logo-counter`); no piece → no countup |
| Záver Clip (`ilu-zaver`) | rundown end (holds through the outro) |
| Outro | rundown end (holds its last frame) |

**No piece of their own** (deleting pieces cannot remove them):

- DoubleBox frame `db_loop` — every DoubleBox part; carries across consecutive DoubleBoxes
  *within one segment* and drops as soon as the next part is not a DoubleBox (or the segment ends). DoubleBox → SYN → DoubleBox in one
  segment: the first frame ends when the SYN starts, and the second DoubleBox plays a fresh one.
- Headline SFX (`assets/headline_sfx`) — every headline part.
- Music fade-out at the outro (`BG music mute`).
- Hidden `OutOnRundownEnd` clears that kill the pre-first-Take test frame / loops — nothing visible.

## Templates (demo-assets)

| Piece type | Caspar | Source |
|------------|--------|--------|
| `l3d-mod` | `gfx/l3d-mod` | megarepo `spravy_360_predstavovak` (MOD shell) |
| `l3d-syn` | `gfx/l3d-syn` | SYN name/role L3D (RE piece type; replaces retired `l3d-predstavovak`) |
| `l3d-sjv` | `gfx/l3d-sjv` | megarepo `spravy_360_jednou_vetou` (+ kicker) |
| `l3d-sport` | `gfx/l3d-sport` | same shell, default kicker `ŠPORT` |
| `l3d-odporucanie` | `gfx/l3d-odporucanie` | same shell, **no** kicker |

## Timed L3D / Zdroj

RE piece `start` (seconds) → ingest `objectTime` (ms); `duration` (seconds) → piece enable duration.
On Take, blueprints EMPTY the look L3D layer then CG ADD after a short gap / wipe cut so the
previous L3D cannot stack and same-template SJV/ŠPORT Takes animate IN (not CG UPDATE).
Caspar STOP runs the template slide-out when a timed L3D ends. Set SYN L3D duration shorter
than the clip so it cannot overflow into the next SYN even if Takes are early.

## Media notes

- DoubleBox frame: `loops/db_loop` (production may call the file `dp_loop.mov` — rename/symlink).
  Lifespan is **OutOnSegmentEnd** (tema segment only) — not rundown-end — and the blueprint
  narrows it to **WithinPart** when the next part is not a DoubleBox, so SYNs / SJV / ŠPORT /
  Počasie / ZAVER never keep a stray DoubleBox frame on a look channel.
- Weather HTML (`bypass: false` in smoke): transparent `gfx/pocasie` over
  `assets/bg_pocasie` underlay on the ILU layer (map loop under city cards; `bg_loop`
  stays on the clip layer). The CEF warm-loads off-air via the idle preview and the
  on-air replay fires at wipe end (2000 ms).
- Weather bypass clip (when wired): PLAY `assets/weather` premade animation.
- Outro: PLAY `assets/outro` on PGM intro layer 210 (jingle); the active vMix bed fades
  out over the first second, inactive beds stay muted at zero, and all bed inputs stop at
  +1 s; mute active-look clip audio (SYN / VT / weather on the look channels) while it
  plays; kolíska beds + countup stay
  muted for the rundown after (no music restart); freeze last frame.
- Headlines: each Take also PLAYs `assets/headline_sfx` (disk `headline_sfx.wav`) on
  LED+PGM audio beds, delayed **400 ms** on a segment's first headline and **300 ms**
  on later ones. Line1/line2 copy lives only on **`l3d-headline`**
  (`headline`/`subline`) — the Headline ILU piece is media/`volume` only;
  payload `headline`/`subline` on that piece type are ignored.
- Závěr + Avízo: `ilu-zaver` windowed (~`PGM_DOUBLEBOX_ILU_FILL`, ≈60–68%) on **LED 115**
  over `zaver_loop`. The claimed look keeps fullscreen CAM + `l3d-odporucanie` — never
  routed to LED, never composed as DoubleBox (`isDoubleBoxLook` veto).

## Headline ILU media

Headline ILUs are always prerendered alpha `.mov` clips: FILL `0 0 1 1` on LED over
`bg_loop` (+ `assets/pod_headline` on layer 112 during headlines). Legacy
`iluPrerendered` / `bypass` payload flags and the `gfx/headline-fallback` HTML chrome
path are retired and ignored. Default ILU volume is **0.1** (`headline` / `doublebox-ilu` / `ilu-zaver`
manifest default, also the blueprint fallback when volume is unset). RE admins
can override per-piece-type volume defaults in site settings.
