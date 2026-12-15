# Piece detection edge cases — composition-sensitive logic audit

Every place where blueprint (or Core) behavior depends on **which/how many
pieces a part carries**, what breaks when pieces are duplicated or edited
inconsistently, and what is done about it. Read this before touching parsers,
`pgmLook`, or piece-copy logic in the Rundown Editor.

Context: the preset-copy duplication bug (fixed in unopus PR #159) cloned
parts with every piece twice — the blank preset-seeded copy ranked **first**,
the editorially filled clone **second**. Already-generated rundowns still
carry these duplicates, so downstream detection must survive them.

## The three rules that make duplicates dangerous

1. **RE exports pieces in rank order** — seeded blank copies always sort
   before the filled clones.
2. **Blueprint finders mostly use `.find()`** — first match wins, so a blank
   duplicate shadows the filled copy.
3. **Sofie Core prunes pieces on exclusive source layers** — two pieces on
   the same source layer at overlapping times cannot coexist; Core keeps
   one and drops the other with no editorial preference. When the two are
   not identical, which one survives is effectively arbitrary.

## Fixed detections

| Detection | Was | Now |
|-----------|-----|-----|
| `findMainVideoObject` (VT/VO/SYN clip) | first non-layered video by array order — blank duplicate invalidated the part ("Video clip is missing file name") even though a filled copy existed | prefers a copy with a resolvable `fileName`; still invalidates when every copy is blank (sofie-demo-blueprints PR #250) |
| `findIntroOverlayVideo` (Intro/Outro overlay) | same failure → "Intro overlay video is missing file name" | same prefer-filled fix (PR #250) |
| `parseLayeredVideosFromObjects` (wipe / bg-loop / intro-outro overlay pieces) | every object produced a piece — duplicated wipes emitted **two pieces on the exclusive `pgm_wipe` layer**: the in-transition routing piece *and* a plain overlay piece. Core pruned one arbitrarily; losing the transition piece meant **the wipe never fired** | each `playLayer` collapses to one object before piece generation, preferring an explicit editorial `fileName`; one clip per Caspar layer is a physical constraint, so simultaneous copies could never both play anyway |
| `findWipeVideoObject` (transition timing source) | first wipe object — could resolve cutPoint/duration/file from the blank seeded copy while the piece was built from the clone | prefers the copy with an explicit `fileName`, consistent with the dedupe survivor |

Wipe semantics after the fix: **if the next part contains a wipe piece, the
wipe transition fires into it — period.** No composition requirements on the
rest of the part; duplicates can no longer suppress it.

## Known-order-sensitive detections (documented, not changed)

| Detection | Behavior with duplicates | Why it's acceptable |
|-----------|--------------------------|---------------------|
| `parseCamera` / `parseGuest` / `parseRemote` / `parseDve` input selection | first object of the type wins (`camNo`, guest input, split config). If an editor changed the value on only one copy, the surviving choice is arbitrary | both copies usually share manifest defaults; divergence requires editing exactly one copy of a duplicated pair — clean up the duplicate instead |
| `parseGfx` primary graphic classification | first graphic object classifies the part; all graphics still pass through in `objects` | classification only; rendering uses the whole object list |
| `findOutroVideoObject` | first `effects` video whose file matches the outro name | blank copies produce no piece at all (no default-file fallback for `effects`), so duplicates self-resolve in practice |
| Duplicated **graphic** pieces (e.g. two `l3d-mod`) | both generate pieces on the same source layer; Core prunes one. Identical copies render identically — but a filled-vs-blank pair is editorially ambiguous | unlike clips there is no single "filled" field to prefer (name/title/template data are all editorial). Not fixed — regenerate or manually de-duplicate affected rundowns |
| Duplicated **camera** pieces | both copies normally carry the same `camNo`; the look media is built once from the part, not per piece | harmless in practice |

## Presence-based routing (already duplicate-robust)

`parseEditorPart` content fallbacks (`hasCameraPiece`, `hasMainVideoPiece`,
`hasLayeredVideoPiece`, `hasGraphicPiece`), `isDoubleBoxLook`,
`partHasIluZaverObject` all use `.some()` — duplicates cannot flip them.

## Regex part-type routing (independent of duplication, worth knowing)

The part adapter is chosen by regex on `part.type` in a fixed order:
`doublebox|double-box`, `ilu`, `syn`, `cam`, `dve`, `gfx`, `outro`, `intro`,
`^(remi|remote)$`, `guest`, `titles`, `vo`, `^(vt|full|package|vid|sot|clip|video)$`,
then content fallbacks. These are **substring** matches — a custom part type
whose name accidentally contains `syn`, `cam`, `vo`, … will route to that
adapter regardless of intent. Keep editorial type names clear of these
substrings.

## Operational guidance

- **New rundowns**: unopus PR #159 stops duplicates at copy time.
- **Existing duplicated rundowns**: blueprints PR #250 + the layered-video
  dedupe make air output correct for clips/wipes/intros even with duplicates
  present. Graphics/camera duplicates remain cosmetic-editorial noise —
  regenerate the rundown or delete duplicate rows manually.
- After deploying new blueprints: re-upload the bundle to Core and Reload
  Ingest (or touch any part) so parsers re-run.
