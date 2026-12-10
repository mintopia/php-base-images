#!/usr/bin/env bash
# A bumped upstream input must change the expected labels of exactly the images that contain it (ADR 0021),
# and the labels bake puts on an image must carry the expected ones, or the daily check rebuilds forever.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=/dev/null
. "$root/scripts/labels.sh"
failed=0
fail() { echo "FAIL [$1]"; failed=1; }

vars() {
	jq -c -n --arg os "$1" '{OS: $os, PHP_TAG: "php-8.5.1", NGINX_BASE_DIGEST: "sha256:b", PIE_VERSION: "1", GRPC_VERSION: "1",
		FRANKENPHP_SRC_VERSION: "1", CORAZA_CADDY_VERSION: "1", CRS_VERSION: "1", MODSECURITY_NGINX_VERSION: "1", LIBMODSECURITY_VERSION: "1",
		NGINX_VERSION: "1", S6_OVERLAY_VERSION: "1"}'
}
variants="cli php-fpm php-fpm-nginx nginx frankenphp"
exts='["grpc"]'

# <variable> <variants that carry it on alpine> <on trixie>
while read -r var alpine trixie; do
	for os in alpine trixie; do
		want=${alpine//,/ }
		[ "$os" = alpine ] || want=${trixie//,/ }
		base=$(vars "$os")
		bumped=$(jq -c --arg k "$var" '.[$k] = "2"' <<<"$base")
		for v in $variants; do
			changed=false
			[ "$(expected_labels "$v" "$base" "$exts")" = "$(expected_labels "$v" "$bumped" "$exts")" ] || changed=true
			case " $want " in
				*" $v "*) $changed || fail "$var bump leaves $os $v fresh" ;;
				*) ! $changed || fail "$var bump makes $os $v stale" ;;
			esac
		done
	done
done <<'EOF'
CRS_VERSION frankenphp,php-fpm-nginx,nginx frankenphp,php-fpm-nginx,nginx
CORAZA_CADDY_VERSION frankenphp frankenphp
MODSECURITY_NGINX_VERSION php-fpm-nginx,nginx php-fpm-nginx,nginx
LIBMODSECURITY_VERSION php-fpm-nginx,nginx -
NGINX_VERSION php-fpm-nginx,nginx php-fpm-nginx,nginx
EOF

for os in alpine trixie; do
	base=$(vars "$os")
	for v in $variants; do
		mapfile -t env < <(jq -r 'to_entries[] | "\(.key)=\(.value)"' <<<"$base")
		bake=$(env "${env[@]}" docker buildx bake -f "$root/docker-bake.hcl" -f "$root/versions.json" --print "$v" 2>/dev/null | jq -c --arg v "$v" '.target[$v].labels')
		missing=$(jq -n -r --argjson b "$bake" --argjson e "$(expected_labels "$v" "$base" "$exts")" '$e | to_entries[] | select($b[.key] != .value) | .key')
		[ -z "$missing" ] || fail "$os $v: bake labels differ from expected: $missing"
	done
done

[ "$failed" = 0 ] && echo "labels_test: ok"
exit "$failed"
