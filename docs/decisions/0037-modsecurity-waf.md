# Decision: ModSecurity WAF through Coraza in FrankenPHP and libmodsecurity in nginx

Status: superseded
Date: 2026-12-10

## Context
Users want a web application firewall running the OWASP Core Rule Set (CRS) in front of their app, switched on by environment variable. The images serve HTTP through Caddy (`frankenphp`) and nginx (`nginx`, `php-fpm-nginx`). No maintained Caddy module binds libmodsecurity, and nginx.org publishes no ModSecurity module for its packages.

## Decision
- `frankenphp` compiles in Coraza through `coraza-caddy`. Coraza is OWASP's Go engine and runs ModSecurity SecLang rules.
- `nginx` and `php-fpm-nginx` use the distro's libmodsecurity v3 (ADR 0038 builds it from source on Alpine, which has none) with the ModSecurity-nginx connector. The connector is built from source as a dynamic module against `NGINX_VERSION`. `MODSECURITY_NGINX_VERSION` is tracked by `scripts/resolve-matrix.sh` (with the other tool versions, not in `versions.json`) and recorded in `net.mintopia.modsecurity-nginx.version`.
- Both engines load one pinned CRS release from disk at `/etc/modsecurity/crs/`. Coraza does not use its embedded copy. `CRS_VERSION` is tracked and recorded in `net.mintopia.crs.version`.
- All three images share one config layout and env surface: `/etc/modsecurity/`, user rules in `/etc/modsecurity.d/`, and `MODSECURITY_*` variables. `MODSECURITY_RULE_ENGINE` defaults to `Off`, which renders no WAF config.
- The WAF is always installed, so there is no separate tag.

## Consequences
- Two engines behave slightly differently on edge cases, though they run identical rules. The smoke tests check that both block the same requests.
- A CRS release rebuilds `frankenphp`, `nginx` and every `php-fpm-nginx`. A connector release rebuilds the nginx images.
- The OS security feed patches libmodsecurity, and the daily CVE scan covers it. Coraza is patched through the `frankenphp` Product.
- Images grow by a few MB even when the WAF is off.

## Supersedes
None
