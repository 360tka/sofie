# PGM recording — vMix PROGRAM (ffmpeg-from-Caspar not applicable)

**Primary method:** the program recording is the switched **vMix PROGRAM** output (look A/B,
clean GFX, stingers, camera, beds). Blueprints insert a vMix `RECORDING { on: true }` piece
(layer `vmix_recording`) on the first on-air Take; it stops when the rundown ends
(one show = one recording).

The Caspar FFmpeg consumer below only captures a single Caspar channel (ch2 = look A
only), **not** the switched program, so it is **not applicable** for program recording.
It remains valid only for ISO captures of an individual Caspar channel.

# FFmpeg recording — single Caspar channel ISO (not the program)

Record one **Caspar channel** (default **2** = look A only; not the switched program
and not a composed PGM picture) with an FFmpeg consumer for an ISO of that look plus
stereo PCM for post / podcast stems. Discrete multi-channel
PCM needs the four-channel configuration below.

## Always-on consumer (`caspar.config`)

```xml
<channel> <!-- 2 = look A (ISO only) -->
  <video-mode>1080p5000</video-mode>
  <consumers>
    <!-- existing Screen / NDI / SDI … -->
    <ffmpeg>
      <path>recordings/pgm_%Y%m%d_%H%M%S.mov</path>
      <args>-codec:v libx264 -preset:v veryfast -crf:v 18 -pix_fmt yuv420p -codec:a pcm_s24le -filter:a aformat=sample_fmts=s32:channel_layouts=stereo</args>
    </ffmpeg>
  </consumers>
</channel>
```

For **4 discrete channels** (requires mixer layout ≥4 / `passthru`):

```xml
<args>-codec:v libx264 -preset:v veryfast -crf:v 18 -pix_fmt yuv420p -codec:a pcm_s24le -filter:a pan=4c|c0=c0|c1=c1|c2=c2|c3=c3</args>
```

## Runtime AMCP

```text
ADD 2 FILE "recordings/pgm.mov" -codec:v libx264 -preset:v veryfast -crf:v 18 -filter:v format=yuv420p -codec:a pcm_s24le
REMOVE 2 FILE
```

Multi-channel ISO:

```text
ADD 2 FILE "recordings/pgm_4ch.mov" -codec:v libx264 -preset:v veryfast -crf:v 18 -filter:v format=yuv420p -codec:a pcm_s24le -filter:a pan=4c|c0=c0|c1=c1|c2=c2|c3=c3
```

## Audio layout prerequisite

```xml
<audio>
  <channel-layouts>
    <quad>
      <type>4.0</type>
      <num-channels>4</num-channels>
      <channels>L R Ls Rs</channels>
    </quad>
  </channel-layouts>
</audio>
```

Or use built-in `passthru`. Always pass `-codec:a pcm_s24le` (or similar) when recording
more than stereo — default AAC/stereo encoders reject multi-channel layouts.

## Stem strategy

| Goal | Approach |
|------|----------|
| Single-channel ISO (look A) | One ffmpeg consumer on ch2 (video + mixed stereo); not the program recording |
| Separate music / VO | Multi-channel layout + `pan=Nc\|…`, or post-split the multi-channel MOV |
| Per-file stems | Multiple Caspar channels each with their own ffmpeg consumer |

Caspar ISO recording is an ops / `caspar.config` concern and does not depend on rundown
take; program recording is the vMix `RECORDING` object described above.

## Related

- [`CASPAR-FFMPEG-BUFFERS.md`](./CASPAR-FFMPEG-BUFFERS.md) — DShow capture `rtbufsize`
- [`AUDIO-SQ5-ROUTING.md`](./AUDIO-SQ5-ROUTING.md) — live stems into SQ-5
- [`OUTPUT_TOPOLOGY.md`](./OUTPUT_TOPOLOGY.md) — LED / PGM channel policy
- [`CASPAR-DURABLE-LAYER-MAP.md`](./CASPAR-DURABLE-LAYER-MAP.md) — durable ch/layer inventory
