# PostHog — session replay + error tracking (LAN deployment)

Sofie Core and the Rundown Editor report session replays and exceptions to one
PostHog project. Each event carries the super property `app` (`sofie-core` /
`rundown-editor`) and `environment` (`POSTHOG_ENVIRONMENT`).

## Why a proxy

The studio network has no inbound internet access, and its DNS is served
locally. PostHog only needs **outbound** HTTPS, but that has to come from the
browser. The `posthog-proxy` container (Caddy,
[`deploy/posthog-proxy/`](../../deploy/posthog-proxy/)) runs next to Sofie, so:

- Operator PCs only talk to the Docker host (`POSTHOG_API_HOST`). They need no
  internet and no public DNS.
- Only the Docker host needs outbound HTTPS to `eu.i.posthog.com` /
  `eu-assets.i.posthog.com`, and its DNS server must forward public names.
- `/static/*` and `/array/*` (lazy SDK bundles, remote config) go to the assets
  host. Everything else goes to the ingest host.

## Environment (both containers; identical contract)

| Var | Meaning |
|---|---|
| `POSTHOG_KEY` | Project token `phc_…`. Empty or unset means PostHog is fully off: no SDK and no requests. |
| `POSTHOG_API_HOST` | Browser-facing ingest URL, i.e. the proxy, e.g. `http://10.33.182.246:3020` |
| `POSTHOG_SERVER_API_HOST` | Node server SDK ingest URL. Defaults to `POSTHOG_API_HOST`. In compose, use `http://posthog-proxy:8080`. |
| `POSTHOG_UI_HOST` | `https://eu.posthog.com` (or the US equivalent) for links back into PostHog |
| `POSTHOG_MASK_TEXT` | `true` masks all text in replays. Default: text is recorded. |
| `POSTHOG_MASK_INPUTS` | `false` records typed input values in replays (Core only). Default: inputs are masked. |
| `POSTHOG_ENVIRONMENT` | Free text super property, e.g. `studio` |

The **playout-gateway** reads `POSTHOG_KEY`, `POSTHOG_SERVER_API_HOST` (falls back to
`POSTHOG_API_HOST`) and `POSTHOG_ENVIRONMENT` to report vMix command rejections (below).

## What gets captured besides replays and exceptions

| Event | From | Meaning |
|---|---|---|
| `sofie_notification` | Core WebUI | Every Notification Center toast, once per id: `level` (critical/warning/notification/tip), `message` (translated text), `source`. Toasts don't reach any server log, so this is the record of them. |
| `vmix_command_rejected` | playout-gateway | vMix answered a command with `ER <reason>`. Carries `reason` and `recent_commands`: what the gateway sent to that vMix in the 2 s before. vMix doesn't name the failing command, so pick it from that list. Also logged as a gateway `warn`. |

`vmix_command_rejected` needs the **vMix device's own Debug option** turned on
(Core → Settings → the vMix device under the playout gateway). TSR only passes vMix
replies on as device debug output and drops them when that option is off. The gateway's
"Activate Debug Logging" is not needed.

## Deploy

1. Copy `deploy/posthog-proxy/Caddyfile` to `/opt/sofie/posthog-proxy/Caddyfile`.
2. Merge `deploy/posthog-proxy/docker-compose.snippet.yml` into
   `/opt/sofie/docker-compose.yml`, filling in the token and the host's LAN address.
3. Run `docker compose up -d`.
4. Check from an operator PC:
   `curl -s -o /dev/null -w '%{http_code}\n' http://<host>:3020/static/array.js`
   should print `200`. If it fails, check the host's DNS forwarding and egress first:
   `docker compose exec posthog-proxy wget -S -qO /dev/null https://eu-assets.i.posthog.com/static/array.js` (expect `HTTP/1.1 200`).

## Caveats

- **Watching replays off-site:** replays inline CSS, but images and media
  thumbnails reload from their recorded LAN URLs. Watched inside the studio network
  they render fully. From outside, the layout shows but images are broken.
- **Readable stack traces:** these need source maps uploaded at image build time
  (`posthog-cli`, gated on the `POSTHOG_CLI_TOKEN` / `POSTHOG_CLI_ENV_ID` repo
  secrets in the consumer repos). PostHog cannot fetch them from the LAN.
- **Editorial content leaves the premises** in replays (scripts, headlines)
  unless `POSTHOG_MASK_TEXT=true`, and so do typed values (e.g. login fields) with
  `POSTHOG_MASK_INPUTS=false`. Toast texts are sent as events either way.
