#!/usr/bin/env bash
# release-do.sh [prerelease 1|0] — run release-check, then deploy everything it found new.
#
# Order: images (Core must be up first) → Caspar templates → blueprints → RE types
# (templates before blueprints: the blueprints reference them; see SPRAVY-V2-INTEGRATION.md).
# Each item records its new version in $STATE_FILE only after it succeeded, so a
# failed run is safe to re-run. Ends with the manual checklist for what a script can't do.
set -euo pipefail

# shellcheck source=release-check.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/release-check.sh"

PRE="${1:-1}"
CASPAR_TEMPLATE_DIR="${CASPAR_TEMPLATE_DIR:-}"
MANUAL=()
FAILED=0

state_set() { # state_set <key> <value> — non-zero when the record could not be written
	touch "$STATE_FILE" && sed -i "/^$1=/d" "$STATE_FILE" && echo "$1=$2" >>"$STATE_FILE"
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
		fail "$COMPOSE pull/up zlyhal"
		return 1
	fi
}

do_blueprints() { # $1 = release tag
	step "Blueprinty $1 → $CORE_URL"
	wait_for_core || { fail "Core neodpovedá na $CORE_URL"; return; }
	local tmp
	tmp=$(mktemp) || { fail "mktemp zlyhal"; return; }
	if curl -fsSL -o "$tmp" "https://github.com/$BLUEPRINTS_REPO/releases/download/$1/bundle.json" &&
		jq -e '.blueprints | length > 0' <"$tmp" >/dev/null &&
		curl -fsS -X POST -H 'Content-Type: application/json' --data-binary "@$tmp" \
			"$CORE_URL/api/private/blueprints/restore"; then
		state_set blueprints "$1" || fail "zápis do $STATE_FILE zlyhal"
		echo "  ok"
		MANUAL+=("Core → Settings → Blueprints / Studio / Show Style: skontroluj upgrade konfigurácie blueprintov")
	else
		fail "upload blueprintov $1 zlyhal"
	fi
	rm -f "$tmp"
}

do_types() { # $@ = piece:sha … — RE loads the three files as one set: swap only if all are good
	local t f dir ok=1
	step "RE typy: $* → $ASSETS_DIR"
	mkdir -p "$ASSETS_DIR" && dir=$(mktemp -d -p "$ASSETS_DIR") || { fail "mktemp v $ASSETS_DIR zlyhal"; return 1; }
	# First deploy: fetch all three so a fresh mount never hides a missing file.
	for t in "${TYPE_FILES[@]}"; do
		f="sofie-rundown-editor-$t-types.json"
		[[ -f "$ASSETS_DIR/$f" && " $* " != *" $t:"* ]] && continue
		local sha; sha=$(printf '%s\n' "$@" | sed -n "s/^$t://p")
		sha="${sha:-$(state_get "type.$t")}" # missing unplanned file: the recorded revision, not moving main
		sha="${sha:-main}"
		curl -fsSL -o "$dir/$f" "https://raw.githubusercontent.com/$MEGAREPO/$sha/assets/$f" &&
			jq -se 'length == 1 and (.[0] | type == "array" or type == "object")' <"$dir/$f" >/dev/null || { ok=0; fail "stiahnutie $f zlyhalo"; }
	done
	if ((ok)) && chmod 644 "$dir"/*.json && (for f in "$dir"/*.json; do mv -f "$f" "$ASSETS_DIR/" || exit 1; done); then
		for t in "$@"; do state_set "type.${t%%:*}" "${t#*:}" || fail "zápis do $STATE_FILE zlyhal"; done
		echo "  ok"
	else
		((ok)) && fail "presun typov do $ASSETS_DIR zlyhal"
		ok=0
	fi
	rm -rf "$dir"
	((ok))
}

do_demo_assets() { # $1 = demo-assets sha
	step "Caspar šablóny @ ${1:0:7}"
	if [[ -z "$CASPAR_TEMPLATE_DIR" ]]; then
		MANUAL+=("Caspar: skopíruj template/ z $DEMO_ASSETS_REPO@${1:0:7} do Caspar template-path (alebo nastav CASPAR_TEMPLATE_DIR)")
		return
	fi
	local tmp
	tmp=$(mktemp -d) || { fail "mktemp zlyhal"; return; }
	if gh_api "repos/$DEMO_ASSETS_REPO/tarball/$1" | tar -xz -C "$tmp" --strip-components=1 &&
		[[ -d "$tmp/template" ]] && cp -R "$tmp/template/." "$CASPAR_TEMPLATE_DIR/"; then
		state_set demo-assets "$1" || fail "zápis do $STATE_FILE zlyhal"
		echo "  ok"
	else
		fail "nasadenie šablón zlyhalo"
	fi
	rm -rf "$tmp"
}

# One run at a time: two runs could copy different revisions and record the wrong one.
command -v flock >/dev/null || { echo "chýba flock (util-linux)" >&2; exit 1; }
exec 9>"$STATE_FILE.lock" && flock -n 9 || { echo "release-do už beží (zámok $STATE_FILE.lock)" >&2; exit 1; }

release_check "$PRE"
# A failed check still deploys what it did find; the run then exits 1.
((ERRORS)) && FAILED=1
((${#NEW[@]})) || exit "$FAILED"

images=() types=() blueprints='' templates=''
for item in "${NEW[@]}"; do
	IFS='|' read -r kind name target <<<"$item"
	case "$kind" in
	image) images+=("$name") ;;
	type) types+=("$name:$target") ;;
	blueprints) blueprints="$target" ;;
	demo-assets) templates="$target" ;;
	esac
done
images_ok=$((IMAGE_ERRORS == 0))
((${#images[@]})) && { do_images "${images[@]}" || images_ok=0; }
[[ -z "$templates" ]] || do_demo_assets "$templates"
if [[ -n "$blueprints" ]]; then
	# Blueprints on top of a half-updated Core would mix versions; retry after fixing the images.
	if ((images_ok)); then do_blueprints "$blueprints"; else fail "blueprinty preskočené (image zlyhali alebo ich stav je neznámy)"; fi
fi
((${#types[@]})) && do_types "${types[@]}" && MANUAL+=("Rundown Editor → Settings → Reload type manifests (RE musí mať $ASSETS_DIR namountovaný na /app/.sofie-assets)")

echo
echo "Ručný checklist:"
if ((${#MANUAL[@]})); then printf '  [ ] %s\n' "${MANUAL[@]}"; else echo "  (nič)"; fi
((FAILED)) && { echo; echo "Niektoré kroky zlyhali — oprav a spusti znova (hotové sa nezopakujú)." >&2; exit 1; }
exit 0
