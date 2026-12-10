# Decision: Alpine builds libmodsecurity from source

Status: accepted
Date: 2026-12-10

## Context
ADR 0037 had `nginx` and `php-fpm-nginx` use the distro's libmodsecurity v3. Debian trixie ships `libmodsecurity3t64` and `libmodsecurity-dev`. Alpine has no libmodsecurity package: `apk search '*modsec*'` finds nothing on 3.20 to 3.25 or edge (main, community, testing).

## Decision
- Debian keeps the distro packages: `libmodsecurity-dev` in the connector build stage and `libmodsecurity3t64` in the images. The OS security feed patches it and the OS CVE scan covers it.
- Alpine builds libmodsecurity from the upstream release tarball in the `modsecurity-nginx` stage of `alpine.Dockerfile`, without cURL, Lua, GeoIP or MaxMind support, and ships only the stripped shared library.
- `LIBMODSECURITY_VERSION` and `LIBMODSECURITY_SHA256` are in `docker-bake.hcl`. `scripts/resolve-matrix.sh` sets them to the latest stable v3 release of owasp-modsecurity/ModSecurity and the checksum of its tarball, and the build checks it.
- The Alpine `nginx` and `php-fpm-nginx` images record the version in `net.mintopia.libmodsecurity.version`. A new release changes the label, so the daily check (ADR 0022) rebuilds both. Debian images have no such label.
- `scripts/advisories.sh` fetches owasp-modsecurity/ModSecurity advisories for the `libmodsecurity` component, so the daily scan and the site scan cover it (ADR 0029).
- The ModSecurity-nginx connector and CRS are unchanged from ADR 0037. The connector builds against nginx.org's source for `NGINX_VERSION`, with its checksum (`NGINX_SRC_SHA256`) tracked by `scripts/resolve-matrix.sh`.

## Consequences
- Alpine runs a newer libmodsecurity than Debian, so the two nginx images can differ on edge cases. The smoke tests run the same cases on both.
- No OS feed patches the Alpine build. Only a new upstream release and the advisory match do, so a fix lands on the first daily run after the release.
- The Alpine build compiles C++ for several minutes on each arch when the `modsecurity-nginx` stage is not cached.
- The Alpine library has no cURL, so `SecRemoteRules` does not work. Lua scripts and GeoIP lookups are also off. The CRS uses none of them.

## Supersedes
Part of 0037-modsecurity-waf.md: its use of the distro's libmodsecurity on Alpine. The rest of 0037 stands.
