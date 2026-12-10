# shellcheck shell=bash
# Sourced by resolve-matrix.sh and labels_test.sh.
# expected_labels <variant> <bake vars json> <extensions json>: the upstream-input labels a published image of that variant must carry (ADR 0021).
expected_labels() {
	jq -c -n --arg v "$1" --argjson vars "$2" --argjson exts "$3" '
		($v != "nginx") as $src
		| {grpc: "GRPC_VERSION", redis: "REDIS_VERSION", apcu: "APCU_VERSION", mongodb: "MONGODB_VERSION", opentelemetry: "OPENTELEMETRY_VERSION", protobuf: "PROTOBUF_VERSION"} as $ev
		| {"org.opencontainers.image.base.digest": $vars.NGINX_BASE_DIGEST}
		+ (if $src then {"net.mintopia.php.source": "php-src", "net.mintopia.php.tag": $vars.PHP_TAG, "net.mintopia.pie.version": $vars.PIE_VERSION} else {} end)
		+ (if $src and $v == "frankenphp" and $vars.FRANKENPHP_SRC_VERSION then {"net.mintopia.frankenphp.version": $vars.FRANKENPHP_SRC_VERSION, "net.mintopia.coraza-caddy.version": $vars.CORAZA_CADDY_VERSION, "net.mintopia.crs.version": $vars.CRS_VERSION} else {} end)
		+ (if $v == "nginx" then {} else [$exts[] | select($ev[.]) | {key: "net.mintopia.ext.\(.).version", value: $vars[$ev[.]]}] | from_entries end)
		+ (if $v == "nginx" or $v == "php-fpm-nginx" then {"net.mintopia.nginx.version": $vars.NGINX_VERSION} else {} end)
		+ (if $v == "nginx" or $v == "php-fpm-nginx" then {"net.mintopia.modsecurity-nginx.version": $vars.MODSECURITY_NGINX_VERSION, "net.mintopia.crs.version": $vars.CRS_VERSION} else {} end)
		+ (if ($v == "nginx" or $v == "php-fpm-nginx") and $vars.OS == "alpine" then {"net.mintopia.libmodsecurity.version": $vars.LIBMODSECURITY_VERSION} else {} end)
		+ (if $v == "php-fpm-nginx" then {"net.mintopia.s6.version": $vars.S6_OVERLAY_VERSION} else {} end)'
}
