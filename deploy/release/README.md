# NAS release: `release-check.sh` / `release-do.sh`

Two scripts for the NAS that runs the Sofie Docker stack (`/opt/sofie`).

```bash
./release-check.sh 1   # what is new? (prerelease 1 = default, 0 = stable only)
./release-do.sh 1      # runs the check, then deploys everything new
```

`release-check.sh` exits `0` when everything is current, `10` when something is new
and `1` on usage errors or a failed check (any `!!` row). `release-do.sh` always runs the check first, then deploys
images → templates → blueprints → types (blueprints are skipped when the image
update failed; only one run at a time) and prints a manual checklist at the end:

| Item | "New" means | `release-do` action |
|------|-------------|---------------------|
| Docker images (every `ghcr.io/…` service with a container, from `sofie-compose ps -a`) | the container's image ≠ the registry digest of its tag | `sofie-compose pull` + `up -d` for those services |
| Blueprints (`360tka/spravy-360s-sofie-blueprints`) | newest GitHub release (`1`: pre-releases count, `0`: stable `releases/latest` only) ≠ last deployed | download `bundle.json` → `POST $CORE_URL/api/private/blueprints/restore` |
| Piece / Part / Segment types (`360tka/sofie` `assets/sofie-rundown-editor-*-types.json`) | newest `main` commit touching the file ≠ last deployed | download to `$ASSETS_DIR` (validated, atomic swap) |
| Caspar templates (`360tka/spravy-360s-assets` `template/`) | newest `main` commit touching `template/` ≠ last deployed | copy `template/` into `$CASPAR_TEMPLATE_DIR` (or a manual step if unset) |

The `prerelease` flag only changes blueprints: images follow the tag written in
compose (pin `:vX` there for stable images), types and templates follow `main`.

Deployed versions live in `$STATE_FILE` (`/opt/sofie/.release-state`). An item is
recorded only after it succeeded, so a failed run can be re-run safely; delete a
line to force that item again (also after changing `CORE_URL`, `ASSETS_DIR` or
`CASPAR_TEMPLATE_DIR`: the state records versions, not destinations).
Templates are copied over the existing tree; files deleted upstream stay.

## Manual checklist (printed by `release-do`)

- New Core image → WebUI **Settings → Upgrade Database** if it reports a version mismatch.
- New blueprints → check the blueprint config upgrade in Settings.
- New types → Rundown Editor **Settings → Reload type manifests** (the RE has no HTTP
  endpoint for it).
- Templates without `CASPAR_TEMPLATE_DIR` → copy `template/` to the Caspar template path.

## Setup

1. Put an optional `release.env` next to the scripts (it is sourced) to override:
   `SOFIE_DIR`, `COMPOSE` (default `sudo sofie-compose`), `STATE_FILE`, `ASSETS_DIR`, `CORE_URL`
   (default `http://localhost:3000`), `CASPAR_TEMPLATE_DIR`, `GITHUB_TOKEN`.
2. `GITHUB_TOKEN` (read access) is required for the private `spravy-360s-assets` repo
   and avoids the 60 requests/hour anonymous GitHub API limit.
3. Mount the downloaded types into the Rundown Editor so they replace the ones baked
   into the image:

   ```yaml
   rundown-editor:
     volumes:
       - ./sofie-assets:/app/.sofie-assets:ro
   ```

   Run `release-do.sh` once **before** adding the mount: an empty `sofie-assets/`
   would hide the baked-in types and the RE cannot load its manifests. Then recreate
   the RE so it picks up the mount: `sudo sofie-compose up -d rundown-editor`.

Needs `bash`, `curl`, `jq`, `flock` and the `sofie-compose` sudo wrapper (the scripts call only
its `ps`, `images`, `pull` and `up`; no direct `docker` access). The user running them
must be able to write `$SOFIE_DIR` (state file and `sofie-assets/`).
