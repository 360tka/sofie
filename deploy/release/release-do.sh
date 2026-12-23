#!/usr/bin/env bash
# release-do.sh [prerelease 1|0] — run release-check, then deploy everything it found new.
#
# Order: images (Core must be up first) → blueprints → RE types → Caspar templates.
# Each item records its new version in $STATE_FILE only after it succeeded, so a
# failed run is safe to re-run. Ends with the manual checklist for what a script can't do.
set -euo pipefail

# shellcheck source=release-check.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release-check.sh"

PRE="${1:-1}"
CASPAR_TEMPLATE_DIR="${CASPAR_TEMPLATE_DIR:-}"
MANUAL=()
FAILED=0

state_set() { # state_set <key> <value>
	touch "$STATE_FILE"
	sed -i "/^$1=/d" "$STATE_FILE"
	echo "$1=$2" >>"$STATE_FILE"
}
step() { echo; echo "==> $*"; }
fail() { echo "  !! $*" >&2; FAILED=1; }

wait_for_core() {
	local i
	for i in $(seq 60); do
		# Any HTTP answer counts: /health is non-2xx while a migration is pending, Core is still up.
		[[ "$(curl -s --max-time 5 -o /dev/null -w '%{http_code}' "$CORE_URL/health")" != 000 ]] && return 0
		sleep 5
	done
	return 1
}

do_images() { # $@ = compose services
	step "Docker: pull + up ($*)"
	if compose pull "$@" && compose up -d "$@"; then
		if [[ " $* " == *" core "* ]]; then
			MANUAL+=("Core WebUI → Settings → Upgrade Database → Run automatic migration (ak hlási Version mismatch)")
		fi
	else
		fail "docker compose pull/up zlyhal"
	fi
}

do_blueprints() { # $1 = release tag
	step "Blueprinty $1 → $CORE_URL"
	wait_for_core || { fail "Core neodpovedá na $CORE_URL"; return; }
	local tmp
	tmp=$(mktemp)
	if curl -fsSL -o "$tmp" "https://github.com/$BLUEPRINTS_REPO/releases/download/$1/bundle.json" &&
		jq -e '.blueprints | length > 0' <"$tmp" >/dev/null &&
		curl -fsS -X POST -H 'Content-Type: application/json' --data-binary "@$tmp" \
			"$CORE_URL/api/private/blueprints/restore"; then
		state_set blueprints "$1"
		echo "  ok"
		MANUAL+=("Core → Settings → Blueprints / Studio / Show Style: skontroluj upgrade konfigurácie blueprintov")
	else
		fail "upload blueprintov $1 zlyhal"
	fi
	rm -f "$tmp"
}

do_type() { # $1 = piece|part|segment, $2 = megarepo sha
	local f="sofie-rundown-editor-$1-types.json" tmp
	step "RE typy: $f @ ${2:0:7} → $ASSETS_DIR"
	mkdir -p "$ASSETS_DIR"
	tmp=$(mktemp -p "$ASSETS_DIR")
	# Validate before swap: RE must never see a half-written or broken manifest.
	if curl -fsSL -o "$tmp" "https://raw.githubusercontent.com/$MEGAREPO/$2/assets/$f" && jq -e . <"$tmp" >/dev/null &&
		chmod 644 "$tmp" && mv -f "$tmp" "$ASSETS_DIR/$f"; then
		state_set "type.$1" "$2"
		echo "  ok"
	else
		rm -f "$tmp"
		fail "stiahnutie $f zlyhalo"
		return 1
	fi
}

do_demo_assets() { # $1 = demo-assets sha
	step "Caspar šablóny @ ${1:0:7}"
	if [[ -z "$CASPAR_TEMPLATE_DIR" ]]; then
		MANUAL+=("Caspar: skopíruj template/ z $DEMO_ASSETS_REPO@${1:0:7} do Caspar template-path (alebo nastav CASPAR_TEMPLATE_DIR)")
		return
	fi
	local tmp
	tmp=$(mktemp -d)
	if gh_api "repos/$DEMO_ASSETS_REPO/tarball/$1" | tar -xz -C "$tmp" --strip-components=1 &&
		[[ -d "$tmp/template" ]] && cp -R "$tmp/template/." "$CASPAR_TEMPLATE_DIR/"; then
		state_set demo-assets "$1"
		echo "  ok"
	else
		fail "nasadenie šablón zlyhalo"
	fi
	rm -rf "$tmp"
}

release_check "$PRE"
# A failed check still deploys what it did find; the run then exits 1.
((ERRORS)) && FAILED=1
((${#NEW[@]})) || exit "$FAILED"

images=() types_changed=0
for item in "${NEW[@]}"; do [[ "$item" == image\|* ]] && { IFS='|' read -r _ svc _ <<<"$item"; images+=("$svc"); }; done
((${#images[@]})) && do_images "${images[@]}"

for item in "${NEW[@]}"; do
	IFS='|' read -r kind name target <<<"$item"
	case "$kind" in
	blueprints) do_blueprints "$target" ;;
	type) do_type "$name" "$target" && types_changed=1 ;;
	demo-assets) do_demo_assets "$target" ;;
	esac
done
((types_changed)) && MANUAL+=("Rundown Editor → Settings → Reload type manifests (RE musí mať $ASSETS_DIR namountovaný na /app/.sofie-assets)")

echo
echo "Ručný checklist:"
if ((${#MANUAL[@]})); then printf '  [ ] %s\n' "${MANUAL[@]}"; else echo "  (nič)"; fi
((FAILED)) && { echo; echo "Niektoré kroky zlyhali — oprav a spusti znova (hotové sa nezopakujú)." >&2; exit 1; }
exit 0
