# CasparCG FFmpeg input buffers (DShow / Virtual Camera)

> Note: the demo blueprints no longer open live capture producers in Caspar (the camera is a
> vMix input; `pgmCameraProducer` / `pgmCameraVideoFilter` / `camIngestChannel` were removed
> 2026-12-18). This doc applies only to a hand-rolled dshow/DeckLink producer.

When PGM uses a live Windows capture producer such as:

```text
dshow://video=OBS Virtual Camera
```

CasparCG logs spam like:

```text
[ffmpeg] [dshow @ …] real-time buffer [OBS Virtual Camera] [video input] too full or near too full (102% of size: 3041280 [rtbufsize parameter])! frame dropped!
```

alongside `ffmpeg[dshow://…] Latency: N` warnings.

## What is happening

- **3041280 bytes** is FFmpeg’s default **`rtbufsize`** for DirectShow (~3 MiB).
- OBS Virtual Camera (often 1080p) can fill that buffer when Caspar’s producer thread is busy
  compositing HTML, ILU, wipes, and file loops on the same channel.
- Caspar then **drops frames** and logs latency — this is capture-side backlog, not PGM output
  `buffer-depth`.

## What does *not* fix it

| Knob | Scope | Effect on DShow spam |
|------|--------|----------------------|
| `<consumers><screen><buffer-depth>` | Output consumer | Smooths **playout to monitor/NDI** only |
| `<channels><channel><video-mode>` | Channel timing | Unrelated to FFmpeg capture buffer |
| AMCP `LOADBG` / blueprint `noStarttime` | Producer start | Reduces A/V sync warnings; **does not** resize `rtbufsize` |

`noStarttime: true` on a live producer stops DShow fighting Sofie’s timeline clock. That helps sync but **does not** stop `rtbufsize` drops.

## Fix: raise `rtbufsize` in Caspar server (recommended)

Stock CasparCG **2.4.x** does not expose `rtbufsize` for `dshow://` URLs. Patch the server once:

**File:** `src/modules/ffmpeg/av_input.cpp` (path varies slightly by fork)

**After** the existing `video_size` / `pixel_format` option block (~line 248), **before**
`avformat_open_input`:

```cpp
if (format_.find(L"dshow://") == 0 || format_.find(L"v4l2://") == 0) {
    av_dict_set(&options, "rtbufsize", "100M", 0);
}
```

Or apply the ready-made diff:

[`patches/caspar-dshow-rtbufsize.patch`](patches/caspar-dshow-rtbufsize.patch)

Rebuild CasparCG Server and redeploy. **`100M`** is a sane default for 1080p virtual cameras; use
`200M` if drops persist under heavy HTML/ILU load.

### Optional: per-studio value (future)

A per-studio `rtbufsize` is **not** exposed in studio config — stock CasparCG ignores
producer-side `rtbufsize` options. Until a patched server reads a media-content option,
only the **global patch** above applies.

## Operational mitigations (no rebuild)

1. **Lower OBS Virtual Camera output** to 1280×720 in OBS → Tools → Virtual Camera.
2. **Reduce concurrent producers** on the affected channel (fewer simultaneous file loops during camera
   stress tests).
3. **Deploy current demo blueprints** so `gfx/logo-counter` is not in rundown baseline — the counter
   latency lines at ~109 s often mean the old bundle still loads countup from segment 0.
4. **Close other DShow consumers** (only one Caspar producer per virtual camera).
5. **Demo blueprints (post route/cam fix):** camera look mappings use `LookaheadMode.NONE`
   (no idle-channel `LOADBG dshow://`), and live camera pieces skip BG look preroll so a
   second Virtual Camera is not opened under the upcoming look while the on-air look still
   holds one.

## Related docs

- [`DOUBLEBOX-PGM.md`](DOUBLEBOX-PGM.md) — UVC / virtual camera wiring
- [`OUTPUT_TOPOLOGY.md`](OUTPUT_TOPOLOGY.md) — LED / PGM / DoubleBox / Full channels
- [`PLAYOUT-NR-AND-MEDIA-PATH.md`](PLAYOUT-NR-AND-MEDIA-PATH.md) — PM path vs Caspar media tree
