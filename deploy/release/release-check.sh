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
# The NAS user has no docker access, only this sudo wrapper (ps|images|pull|up|… — no config).
COMPOSE="${COMPOSE:-sudo sofie-compose}"
STATE_FILE="${STATE_FILE:-$SOFIE_DIR/.release-state}"
ASSETS_DIR="${ASSETS_DIR:-$SOFIE_DIR/sofie-assets}"
CORE_URL="${CORE_URL:-http://localhost:3000}"
GH_OWNER="${GH_OWNER:-360tka}"
MEGAREPO="${MEGAREPO:-$GH_OWNER/sofie}"
BLUEPRINTS_REPO="${BLUEPRINTS_REPO:-$GH_OWNER/spravy-360s-sofie-blueprints}"
DEMO_ASSETS_REPO="${DEMO_ASSETS_REPO:-$GH_OWNER/spravy-360s-assets}"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"

TYPE_FILES=(piece part segment)

command -v jq >/dev/null || { echo "chýba jq (apt install jq)" >&2; exit 1; }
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

ghcr_digests() { # ghcr_digests <ghcr.io/owner/name:tag> <os/arch> — every digest the tag resolves to
	# Local image IDs differ by docker image store (containerd: index digest, classic: config
	# digest; compose label: platform manifest or config), so print all and match any.
	local ref="${1#ghcr.io/}" name tag token m d
	name="${ref%:*}" tag="${ref##*:}"
	[[ "$ref" == *:* ]] || { name="$ref" tag=latest; }
	# Anonymous on purpose: images are public and GHCR rejects fine-grained PATs (403).
	token=$(curl -fsS "https://ghcr.io/token?scope=repository:$name:pull" | jq -r .token)
	reg() { curl -fsS -H "Authorization: Bearer $token" -D "$hdr" \
		-H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.manifest.v1+json' \
		"https://ghcr.io/v2/$name/manifests/$1"; }
	local hdr; hdr=$(mktemp)
	m=$(reg "$tag") || { rm -f "$hdr"; return 1; }
	tr -d '\r' <"$hdr" | sed -n 's/^docker-content-digest: //Ip'
	# platform = os/arch[/variant], e.g. linux/arm/v7
	d=$(jq -r --arg p "$2" '($p | split("/")) as [$os, $arch, $var]
		| first(.manifests[]? | select(.platform.os == $os and .platform.architecture == $arch
			and ($var == null or .platform.variant == $var))) | .digest' <<<"$m")
	if [[ -n "$d" ]]; then echo "$d"; m=$(reg "$d") || { rm -f "$hdr"; return 1; }; fi
	jq -r '.config.digest // empty' <<<"$m"
	rm -f "$hdr"
}

compose() { $COMPOSE "$@"; } # word-split on purpose: "sudo sofie-compose"

NEW=() # entries: kind|name|target  (kind: image, blueprints, type, demo-assets)
ERRORS=0
row() { printf '  %-3s %-28s %s\n' "$1" "$2" "$3"; [[ "$1" != '!!' ]] || ERRORS=$((ERRORS + 1)); }

check_images() {
	echo "Docker image ($COMPOSE):"
	# shortcut: the wrapper has no `config`, so this reads what containers run (ps -a), not the
	# compose file: a never-started service or a tag edited in compose without `up` is not seen.
	# Upgrade by allowing `config --images` in sofie-compose if pinned tags get edited by hand.
	local ps imgs rows svc img local_ids platform remote
	# --format json is one array (older compose) or one object per line (newer): slurp + flatten.
	ps=$(compose ps -a --format json | jq -s 'flatten') && imgs=$(compose images --format json | jq -s 'flatten') ||
		{ row '!!' '-' "$COMPOSE ps/images zlyhal"; return; }
	rows=$(jq -nr --argjson ps "$ps" --argjson imgs "$imgs" '
		$ps | unique_by(.Service)[] | . as $c
		| ($imgs | map(select(.ContainerName == $c.Name)) | first // {}) as $i
		| ([($c.Labels // "") | split(",")[] | select(startswith("com.docker.compose.image=")) | sub(".*="; "")] + [$i.ID // empty]) as $ids
		| "\($c.Service) \($c.Image) \($i.Platform // "-") \($ids | join(","))"') ||
		{ row '!!' '-' 'neznámy formát ps/images JSON'; return; }
	[[ -n "$rows" ]] || { row '!!' '-' 'žiadne kontajnery (stack nebeží?)'; return; }
	while read -r svc img platform local_ids; do
		[[ "$img" == ghcr.io/* ]] || { row '--' "$svc" "$img (nesleduje sa, nie GHCR)"; continue; }
		[[ "$platform" == */* ]] || platform="linux/$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')"
		remote=$(ghcr_digests "$img" "$platform") || remote=''
		[[ -n "$remote" ]] || { row '!!' "$svc" "$img — nepodarilo sa zistiť digest"; continue; }
		if grep -qxFf <(tr ',' '\n' <<<"$local_ids") <<<"$remote"; then
			row 'ok' "$svc" "$img"
		else
			row 'NEW' "$svc" "$img → $(head -1 <<<"$remote" | cut -c8-19)"
			NEW+=("image|$svc|$img")
		fi
	done <<<"$rows"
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
	NEW=() ERRORS=0
	check_images
	IMAGE_ERRORS=$ERRORS # release-do: unknown image state blocks the blueprint upload
	check_blueprints "$1"; check_types; check_demo_assets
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
