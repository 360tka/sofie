#!/usr/bin/env bash
# release-check.sh [prerelease 1|0] — what is new for the NAS Sofie stack?
#
# Checks: Docker images in the compose file, blueprints (GitHub release),
# RE piece/part/segment types (megarepo assets/), Caspar templates (demo-assets).
# Prints a checklist. Exit 0 = nothing new, 10 = something new, 1 = error.
# release-do.sh sources this file and acts on NEW[].
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
[[ -f "$HERE/release.env" ]] && . "$HERE/release.env"

SOFIE_DIR="${SOFIE_DIR:-/opt/sofie}"
COMPOSE_FILE="${COMPOSE_FILE:-$SOFIE_DIR/docker-compose.yml}"
STATE_FILE="${STATE_FILE:-$SOFIE_DIR/.release-state}"
ASSETS_DIR="${ASSETS_DIR:-$SOFIE_DIR/sofie-assets}"
CORE_URL="${CORE_URL:-http://localhost:3000}"
GH_OWNER="${GH_OWNER:-360tka}"
MEGAREPO="${MEGAREPO:-$GH_OWNER/sofie}"
BLUEPRINTS_REPO="${BLUEPRINTS_REPO:-$GH_OWNER/spravy-360s-sofie-blueprints}"
DEMO_ASSETS_REPO="${DEMO_ASSETS_REPO:-$GH_OWNER/spravy-360s-assets}"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"

TYPE_FILES=(piece part segment)

# Synology DSM ships no jq; fall back to the official image.
command -v jq >/dev/null || jq() { docker run --rm -i ghcr.io/jqlang/jq "$@"; }
# Bound every request so a hung server fails the step instead of the whole run.
curl() { command curl --connect-timeout 10 --max-time 600 "$@"; }

gh_api() { # gh_api <path> — GitHub REST GET, token optional (needed for private demo-assets)
	curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
		-H 'Accept: application/vnd.github+json' "https://api.github.com/$1"
}

state_get() { [[ -f "$STATE_FILE" ]] && sed -n "s/^$1=//p" "$STATE_FILE" | tail -1 || true; }

last_commit() { # last_commit <repo> <path> — sha of newest main commit touching path
	gh_api "repos/$1/commits?sha=main&path=$2&per_page=1" | jq -r '.[0].sha // empty'
}

ghcr_digest() { # ghcr_digest <ghcr.io/owner/name:tag> — remote manifest digest
	local ref="${1#ghcr.io/}" name tag token
	name="${ref%:*}" tag="${ref##*:}"
	[[ "$ref" == *:* ]] || { name="$ref" tag=latest; }
	token=$(curl -fsS ${GITHUB_TOKEN:+-u "x:$GITHUB_TOKEN"} "https://ghcr.io/token?scope=repository:$name:pull" | jq -r .token)
	curl -fsSI -H "Authorization: Bearer $token" \
		-H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.manifest.v1+json' \
		"https://ghcr.io/v2/$name/manifests/$tag" | tr -d '\r' | sed -n 's/^docker-content-digest: //Ip'
}

compose() { docker compose -f "$COMPOSE_FILE" "$@"; }

NEW=() # entries: kind|name|target  (kind: image, blueprints, type, demo-assets)
ERRORS=0
row() { printf '  %-3s %-28s %s\n' "$1" "$2" "$3"; [[ "$1" != '!!' ]] || ERRORS=$((ERRORS + 1)); }

check_images() {
	echo "Docker image ($COMPOSE_FILE):"
	if [[ ! -f "$COMPOSE_FILE" ]] || ! command -v docker >/dev/null; then
		row '!!' '-' 'compose súbor alebo docker chýba — preskakujem'
		return
	fi
	local svc img remote cid running images
	images=$(compose config --format json | jq -r '.services | to_entries[] | select(.value.image) | "\(.key) \(.value.image)"') ||
		{ row '!!' '-' 'docker compose config zlyhal'; return; }
	while read -r svc img; do
		[[ "$img" == ghcr.io/* ]] || { row '--' "$svc" "$img (nesleduje sa, nie GHCR)"; continue; }
		remote=$(ghcr_digest "$img") || remote=''
		[[ -n "$remote" ]] || { row '!!' "$svc" "$img — nepodarilo sa zistiť digest"; continue; }
		cid=$(compose ps -q "$svc" 2>/dev/null | head -1)
		running=''
		[[ -n "$cid" ]] && running=$(docker image inspect -f '{{range .RepoDigests}}{{.}} {{end}}' \
			"$(docker inspect -f '{{.Image}}' "$cid")" 2>/dev/null || true)
		if [[ "$running" == *"$remote"* ]]; then
			row 'ok' "$svc" "$img"
		else
			row 'NEW' "$svc" "$img → ${remote:7:12}"
			NEW+=("image|$svc|$img")
		fi
	done <<<"$images"
}

check_blueprints() { # $1 = prerelease 1|0
	echo "Blueprinty ($BLUEPRINTS_REPO, prerelease=$1):"
	local tag cur
	# prerelease=0: releases/latest = newest stable (404 when there is none).
	local api="releases?per_page=1" q='.[0].tag_name // empty'
	[[ "$1" == 1 ]] || api="releases/latest" q='.tag_name'
	tag=$(gh_api "repos/$BLUEPRINTS_REPO/$api" | jq -r "$q") ||
		{ row '!!' 'blueprints' 'GitHub API zlyhalo (alebo žiadny stabilný release)'; return; }
	cur=$(state_get blueprints)
	if [[ -z "$tag" ]]; then row '--' 'blueprints' 'žiadny release'
	elif [[ "$tag" == "$cur" ]]; then row 'ok' 'blueprints' "$tag"
	else row 'NEW' 'blueprints' "${cur:-?} → $tag"; NEW+=("blueprints|blueprints|$tag"); fi
}

check_types() {
	echo "RE typy ($MEGAREPO main, assets/):"
	local t sha cur
	for t in "${TYPE_FILES[@]}"; do
		sha=$(last_commit "$MEGAREPO" "assets/sofie-rundown-editor-$t-types.json" || true)
		cur=$(state_get "type.$t")
		if [[ -z "$sha" ]]; then row '!!' "$t types" 'nepodarilo sa zistiť commit'
		elif [[ "$sha" == "$cur" ]]; then row 'ok' "$t types" "${sha:0:7}"
		else row 'NEW' "$t types" "${cur:0:7}${cur:+ }→ ${sha:0:7}"; NEW+=("type|$t|$sha"); fi
	done
}

check_demo_assets() {
	echo "Caspar šablóny ($DEMO_ASSETS_REPO main, template/):"
	local sha cur
	sha=$(last_commit "$DEMO_ASSETS_REPO" template 2>/dev/null || true)
	[[ -n "$sha" ]] || { row '!!' 'demo-assets' 'nedostupné (súkromné repo — nastav GITHUB_TOKEN)'; return; }
	cur=$(state_get demo-assets)
	if [[ "$sha" == "$cur" ]]; then row 'ok' 'demo-assets' "${sha:0:7}"
	else row 'NEW' 'demo-assets' "${cur:0:7}${cur:+ }→ ${sha:0:7}"; NEW+=("demo-assets|demo-assets|$sha"); fi
}

release_check() { # $1 = prerelease 1|0
	[[ "$1" == 0 || "$1" == 1 ]] || { echo "použitie: $0 [prerelease 1|0]" >&2; return 1; }
	NEW=()
	check_images; check_blueprints "$1"; check_types; check_demo_assets
	echo
	((ERRORS)) && echo "Chyby: $ERRORS kontrol zlyhalo (riadky !!)."
	if ((${#NEW[@]})); then echo "Nové: ${#NEW[@]} položiek. Nasadíš ich: release-do.sh $1"
	elif ((!ERRORS)); then echo "Všetko aktuálne."; fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
	release_check "${1:-1}"
	((ERRORS)) && exit 1
	((${#NEW[@]})) && exit 10
	exit 0
fi
