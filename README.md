# PHP base images

Multi-arch (amd64, arm64) PHP images for Alpine and Debian trixie, published to `ghcr.io/mintopia/php`, with a matching nginx image at `ghcr.io/mintopia/nginx`. They replace `mintopia/php-docker` and `mintopia/php-frankenphp-base`.

## Using the images: [php.mintopia.net](https://php.mintopia.net/)

- [Images](https://php.mintopia.net/images/): pick a PHP version, OS and Variant for the exact tag, what's in it and every build.
- [Usage](https://php.mintopia.net/usage/): compose files for each Variant, proxies, hardening, logs, extending, Laravel and Symfony, and Xdebug.
- [Matrix](https://php.mintopia.net/matrix/): extensions per PHP version, and which Variants exist on which OS.
- [Changelog](https://php.mintopia.net/changelog/): what changed in each published build.

```dockerfile
FROM ghcr.io/mintopia/php:8.5-php-fpm
```

This README covers the codebase and the [environment variable reference](#configuration). `GLOSSARY.md` defines the project's terms, and `docs/decisions/` records why things are the way they are.

## Repository layout

```
versions.json          # the Matrix file: PHP versions, OSes, extensions, dropped 8.6 extensions
docker-bake.hcl        # build targets per Variant
alpine.Dockerfile      # Alpine images
trixie.Dockerfile      # Debian trixie images
php-src.Dockerfile     # compiles PHP from a php-src tag
build/                 # build-time scripts: extensions, grpc, FrankenPHP, docker-php-* helpers
rootfs/                # files copied into images: entrypoint, nginx, php-fpm, s6, Caddy config
scripts/               # tag logic, matrix resolution, build records
tests/smoke.sh         # smoke-tests a built image
site/                  # the Astro site at php.mintopia.net
.github/workflows/     # build, lint, site
```

## Building locally

```
PHP_TAG=$(scripts/resolve-php-tag.sh 8.5) docker buildx bake -f docker-bake.hcl -f versions.json   # 8.5 alpine, all targets
PHP_VERSION=8.4 OS=trixie PHP_TAG=$(scripts/resolve-php-tag.sh 8.4) docker buildx bake -f docker-bake.hcl -f versions.json cli
PHP_VERSION=8.6 PHP_TAG=$(scripts/resolve-php-tag.sh 8.6) docker buildx bake -f docker-bake.hcl -f versions.json cli
tests/smoke.sh php:8.5-alpine-cli cli
```

## CI

- A push to `main` rebuilds and publishes every lane when it changes an image input (Dockerfiles, `docker-bake.hcl`, `versions.json`, `build/`, `rootfs/`, `scripts/tags.sh`). Other pushes run the daily upstream check. The site deploys at the end of every build run. To rebuild after a workflow-only change, run `build` with `force`.
- A daily job rebuilds only the images whose upstream inputs have changed, whose OS packages have CVEs with a fix available, or that were built over 30 days ago. The rest of the lane keeps its published digest. It compares the current PHP, OS, nginx, FrankenPHP, s6-overlay, PIE and extension versions against the labels on the published images. Every component, grpc included, tracks its latest upstream release, so an upstream fix arrives as a version change. It also scans everything the site scans (below). Fixable OS package CVEs trigger a rebuild, since every CI build upgrades OS packages. CVEs that only a new upstream release fixes are logged.
- `workflow_dispatch` with `force` rebuilds everything.
- Older patch releases are still maintained. Once `8.5.12` ships, `8.5.11-*` tags keep getting the same daily rebuilds, built from the `php-8.5.11` source tag. Only the `8.5.11*` tags move.
- Each PHP version builds and merges in its own call of `.github/workflows/lanes.yml`, so one version publishes without waiting for the others.
- Each site build lists every recorded build's CVEs and flags the critical ones. OS package and Go module CVEs come from a Trivy scan of the build's SBOM. PHP, FrankenPHP, PIE, s6-overlay, grpc and the PIE extensions get their CVEs from their GitHub security advisories, and nginx from nginx.org's (`scripts/advisories.sh`).
- Pull requests build and smoke-test 8.5 amd64 on both OSes without publishing. The `full-build` label builds every lane.
- The workflow signs published manifests with keyless cosign. To verify one: `cosign verify ghcr.io/mintopia/php:8.5 --certificate-identity-regexp 'https://github.com/mintopia/php-base-images/' --certificate-oidc-issuer https://token.actions.githubusercontent.com`.
- Each lane first restores its build products (compiled PHP, FrankenPHP, libgrpc and the PIE and grpc extensions) from the GitHub Actions cache, and builds any that are missing. A `products` job before the lanes keeps every lane's products cached, rebuilding them after 30 days. libgrpc is shared by every PHP version and is kept cached by its own `libgrpc` job. There is no BuildKit registry cache.
- Lanes push untagged per-arch images by digest to `php` or `nginx`. The merge job makes the multi-arch image from them and then deletes the per-arch index it consumed. Published images are never deleted, so superseded `@sha256:` digests keep resolving. See `docs/decisions/0025-per-arch-digests-merged-into-index.md`.

### PHP source

CI compiles PHP from the latest php-src tag for each minor version, using RCs for unstable versions, so a release ships as soon as php-src tags it. The official `php` images are not used. See `docs/decisions/0001-php-src-builds.md`.

To avoid Docker Hub rate limits, set the optional repo variable `DOCKERHUB_USERNAME` and secret `DOCKERHUB_TOKEN`.

## Site

`site/` is an Astro site, rebuilt and deployed to GitHub Pages after every publish, with an `llms.txt` index for LLM tools. Its data comes from `versions.json`, `scripts/tags.sh`, this README's proxy table and the build records on the `site-data` branch, one JSON file per published manifest. To run it locally:

```
git fetch origin site-data && git worktree add .site-data site-data
cd site && npm ci && npm run dev
```

## Configuration

The images read all settings from environment variables when the container starts.

| Variant | Sections | Listens on |
|---|---|---|
| `cli` | [Common](#common) | nothing |
| `php-fpm` | [Common](#common), [php-fpm](#php-fpm) | `[::]:9000`, or `0.0.0.0:9000` without IPv6 |
| `nginx` | [nginx](#nginx) | `0.0.0.0:8080` and `[::]:8080`, or IPv4 only without IPv6 |
| `php-fpm-nginx` | [Common](#common), [php-fpm](#php-fpm), [nginx](#nginx) | the same as `nginx`, plus php-fpm on `9000` |
| `frankenphp` | [Common](#common), [FrankenPHP](#frankenphp) | `:8080`, plain HTTP |

### Common

| Variable | Default |
|---|---|
| `APP_ROOT` | `/app`, the working directory |
| `APP_PUBLIC_PATH` | `$APP_ROOT/public`, served by nginx and FrankenPHP |
| `HOME` | `/tmp`, writable under PUID and a read-only root |
| `PUID`, `PGID` | unset, so processes run as root |
| `PHP_MEMORY_LIMIT` | `256M` |
| `PHP_UPLOAD_MAX_FILESIZE` | `32M` |
| `PHP_POST_MAX_SIZE` | `32M` |
| `PHP_MAX_EXECUTION_TIME` | `30` |
| `PHP_INI_MODE` | `production`. `development` loads `php.ini-development` instead. Anything else stops the container |
| `PHP_OPCACHE_VALIDATE_TIMESTAMPS` | `1`. Set `0` in production for speed, but code changes then need a restart |
| `PHP_SESSION_COOKIE_HTTPONLY` | empty, which is off, as in `php.ini-production` |
| `PHP_SESSION_USE_STRICT_MODE` | `0` |
| `PHP_SESSION_COOKIE_SAMESITE` | empty, which sends no `SameSite` attribute |

Setting `PUID` runs the container's processes with that UID. The group ID is `PGID`, which defaults to `PUID`. The IDs are applied numerically, so no user is added to `/etc/passwd`. php-fpm's master stays root and runs its workers as `PUID`. The entrypoint doesn't chown anything, so mounts must already be readable by that user. The one exception is [`LARAVEL_OPTIMIZE`](#laravel).

#### Chaining entrypoints

The entrypoint runs each executable file in `/docker-entrypoint.d/` in filename order, as root, after its own setup and before the container's command. Each hook does its work and then runs `exec "$@"` to pass control to the next one. A hook that doesn't run `exec "$@"` stops the container's command from starting. When `PUID` is set, the switch to that user happens at the end of the chain, so hooks can still chown or write root-owned files. Each image built on top of another can add its own hook. Hook filenames must not contain spaces.

```dockerfile
FROM ghcr.io/mintopia/php:8.5-php-fpm
COPY --chmod=755 migrate.sh /docker-entrypoint.d/50-migrate
```

```sh
#!/bin/sh
set -e
php /app/artisan migrate --force
exec "$@"
```

### php-fpm

These settings apply to `php-fpm` and `php-fpm-nginx`.

| Variable | Default |
|---|---|
| `PHP_FPM_PM` | `dynamic` |
| `PHP_FPM_MAX_CHILDREN` | `10` |
| `PHP_FPM_START_SERVERS` | `2` |
| `PHP_FPM_MIN_SPARE_SERVERS` | `1` |
| `PHP_FPM_MAX_SPARE_SERVERS` | `3` |
| `PHP_FPM_MAX_REQUESTS` | `500` |
| `PHP_FPM_REQUEST_TERMINATE_TIMEOUT` | `60` |
| `PHP_FPM_STATUS_PATH` | unset, which turns it off |
| `PHP_FPM_PING_PATH` | unset, which turns it off |

php-fpm answers the status and ping paths over FastCGI. In `php-fpm-nginx`, nginx publishes them over HTTP to the addresses in `PHP_FPM_STATUS_ALLOW`. With the separate `nginx` image, set the same paths on both containers.

### nginx

These settings apply to the `nginx` image (`ghcr.io/mintopia/nginx`) and to `php-fpm-nginx`.

| Variable | Default |
|---|---|
| `APP_ROOT`, `APP_PUBLIC_PATH` | as in [Common](#common). nginx serves `APP_PUBLIC_PATH` |
| `PHP_POST_MAX_SIZE` | `32M`, used as nginx's `client_max_body_size` |
| `PHP_FPM_HOST` | `php-fpm` in `nginx`, `127.0.0.1` in `php-fpm-nginx`. Re-resolved every 10s via the nameservers in `/etc/resolv.conf`, which ignores search domains, so use a FQDN on Kubernetes |
| `PHP_FPM_PORT` | `9000` |
| `TRUSTED_PROXIES`, `CLIENT_IP_HEADER` | see [Client IP and proxies](#client-ip-and-proxies) |
| `NGINX_STATUS_PATH` | unset, which turns it off. Serves nginx's `stub_status` page |
| `PHP_FPM_STATUS_PATH`, `PHP_FPM_PING_PATH` | unset, which turns them off. nginx proxies them to php-fpm |
| `PHP_FPM_STATUS_ALLOW` | `127.0.0.1 ::1`. Space-separated CIDRs allowed to reach every status and ping path |

### FrankenPHP

| Variable | Default |
|---|---|
| `SERVER_NAME` | `:8080`. Setting a hostname turns on Caddy's automatic HTTPS |
| `FRANKENPHP_CONFIG` | unset. Goes inside the `frankenphp` global block, for example `worker ./public/index.php` |
| `FRANKENPHP_PHP_SERVER_CONFIG` | unset. Goes inside `php_server`; set by `LARAVEL_OCTANE` |
| `MODSECURITY_RULE_ENGINE` | `Off`. `DetectionOnly` logs OWASP Core Rule Set matches, `On` also blocks with 403. See [ModSecurity](#modsecurity) |
| `MODSECURITY_PARANOIA_LEVEL` | `1`. CRS paranoia level, 1 to 4 |
| `MODSECURITY_INBOUND_ANOMALY_THRESHOLD` | `5`. Request anomaly score at which `On` blocks |
| `MODSECURITY_OUTBOUND_ANOMALY_THRESHOLD` | `4`. The same for responses |
| `MODSECURITY_AUDIT_LOG` | `Off`. `On` writes a JSON audit entry to stdout for each transaction that matched a rule |
| `CADDY_GLOBAL_OPTIONS` | unset. Caddy global options |
| `CADDY_EXTRA_CONFIG` | unset. Extra top-level Caddyfile config |
| `CADDY_SERVER_EXTRA_DIRECTIVES` | unset. Extra directives in the site block |
| `TRUSTED_PROXIES`, `CLIENT_IP_HEADER` | see [Client IP and proxies](#client-ip-and-proxies) |

FrankenPHP also imports any `*.caddyfile` files in `/etc/frankenphp/Caddyfile.d/`.

#### ModSecurity

`frankenphp` runs [Coraza](https://coraza.io); `nginx` and `php-fpm-nginx` run libmodsecurity v3 through nginx's ModSecurity connector, which is always loaded. Each uses one pinned OWASP Core Rule Set v4 release, loaded from disk. `Off` renders no WAF config. Anything but `Off`, `DetectionOnly` or `On` stops the container at start-up. The WAF blocks with 403 and does not inspect response bodies. Matches appear in the container log (Caddy's log, or nginx's error log) with the client IP resolved from `TRUSTED_PROXIES`.

Invalid `MODSECURITY_*` values stop the container at start-up. Tune in `DetectionOnly` before `On`: `.conf` files in `/etc/modsecurity.d/` load around the CRS. `*-after-crs.conf` files (any case) load after it, all others before it, so the exclusion files from the `owasp/modsecurity-crs` images work unchanged. See the [usage guide](https://php.mintopia.net/usage/#modsecurity).

Static config is in `/etc/modsecurity/` (`modsecurity.conf`, `crs-setup.conf`, `crs/`); the entrypoint renders `env.conf` and `main.conf` into `/tmp/modsecurity/`, so a read-only root needs a writable `/tmp`. The versions are in the `net.mintopia.crs.version`, `net.mintopia.coraza-caddy.version` (`frankenphp`) and `net.mintopia.modsecurity-nginx.version` labels. Alpine's nginx images also carry `net.mintopia.libmodsecurity.version`, since Alpine has no libmodsecurity package and the image builds it from source (ADR 0038).

Keep the image's start command. Replacing `CMD` or `ENTRYPOINT`, including with `php artisan octane:frankenphp`, or setting `USER`, bypasses the entrypoint and this Caddyfile, so `TRUSTED_PROXIES`, `HTTPS` behind a proxy, `PUID` and `/docker-entrypoint.d/` hooks are all lost. Use [`LARAVEL_OCTANE`](#laravel) instead.

#### Laravel

| Variable | Image | Default |
|---|---|---|
| `LARAVEL_OCTANE` | `frankenphp` | unset. `true` runs `vendor/laravel/octane/bin/frankenphp-worker.php` as a worker for every request that isn't a static file |
| `LARAVEL_OCTANE_WORKERS` | `frankenphp` | unset. FrankenPHP then starts two per CPU the container may use |
| `LARAVEL_OPTIMIZE` | all PHP | unset. `true` runs `php artisan optimize` as PUID at start |

These replace `php artisan octane:frankenphp`, so every role keeps the image's start. `LARAVEL_OCTANE` adds the worker to `php_server` through `FRANKENPHP_PHP_SERVER_CONFIG` and refuses to start if `FRANKENPHP_CONFIG` also defines one. `octane:status` and `octane:reload` don't apply; `MAX_REQUESTS` sets requests per worker.

Before optimising, `LARAVEL_OPTIMIZE` creates Laravel's storage directories and, when PUID is set and anything in `storage/` or `bootstrap/cache` is owned by someone else, chowns those two directories to PUID:PGID. That needs `CAP_CHOWN`; without it, mount them as a tmpfs with `uid=` and `gid=`, or the container stops with an explanation. See ADR 0036, and the [usage guide](https://php.mintopia.net/usage/#octane) for the full recipe.

### Client IP and proxies

This applies to `nginx`, `php-fpm-nginx` and `frankenphp`. The web server works out the real client and scheme and hands them to PHP, so apps don't need a trusted-proxy setup of their own.

| Variable | Default |
|---|---|
| `TRUSTED_PROXIES` | unset, which trusts nothing. Space-separated CIDRs of the proxies or load balancers in front of the container |
| `CLIENT_IP_HEADER` | `X-Forwarded-For`. The header a trusted proxy puts the client address in |

`NGINX_REAL_IP_FROM` and `NGINX_REAL_IP_HEADER` are still read as older names for these.

The web server accepts forwarded headers only from addresses in `TRUSTED_PROXIES`. The [usage guide](https://php.mintopia.net/usage/#proxies) shows what PHP receives either way.

Common setups:

| In front of the container | Set |
|---|---|
| Nothing; clients connect directly | nothing |
| AWS ALB, or another load balancer in a private network | `TRUSTED_PROXIES=10.0.0.0/16`, the VPC CIDR or the load balancer's subnets |
| Traefik, Caddy or nginx on the same Docker network | `TRUSTED_PROXIES=172.16.0.0/12`, or the network's subnet |
| Kubernetes ingress controller | the pod CIDR, for example `TRUSTED_PROXIES=10.244.0.0/16` |
| Cloudflare, straight to the container | Cloudflare's published IP ranges in `TRUSTED_PROXIES`, and `CLIENT_IP_HEADER=CF-Connecting-IP` |

With several proxies in a chain, such as Cloudflare in front of a load balancer, list every hop's range.

Don't trust `0.0.0.0/0` in production. Anything that can reach the container directly could then claim any address and scheme. The status and ping allowlists check the resolved client address.

`php-fpm` on its own has no HTTP side. It takes `REMOTE_ADDR` and `HTTPS` from whatever sends it FastCGI, such as the `nginx` image, so set `TRUSTED_PROXIES` there.

On FrankenPHP, `TRUSTED_PROXIES` adds a `servers` block to Caddy's global options. If `CADDY_GLOBAL_OPTIONS` already has one, as older versions of this README suggested, Caddy won't start with both. Move the CIDRs into `TRUSTED_PROXIES` and remove the block.
