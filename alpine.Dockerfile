# syntax=docker/dockerfile:1
# zts, fpm, zts-frankenphp and ext are bake contexts on php-src.Dockerfile targets
# hadolint global ignore=DL3022
ARG ALPINE_VERSION=3

FROM --platform=$BUILDPLATFORM alpine:3 AS s6
ARG S6_OVERLAY_VERSION
ARG TARGETARCH
WORKDIR /tmp
# hadolint ignore=DL3018
RUN --mount=type=secret,id=github_token,env=GITHUB_TOKEN \
    apk add --no-cache curl \
    && if [ -n "${GITHUB_TOKEN:-}" ]; then set -- --oauth2-bearer "$GITHUB_TOKEN"; fi \
    && case "$TARGETARCH" in amd64) arch=x86_64 ;; arm64) arch=aarch64 ;; *) exit 1 ;; esac \
    && url="https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}" \
    && mkdir /s6 \
    && for f in noarch "$arch"; do \
        curl -fsSL --retry 5 "$@" -O "$url/s6-overlay-$f.tar.xz" -O "$url/s6-overlay-$f.tar.xz.sha256" \
        && sha256sum -c "s6-overlay-$f.tar.xz.sha256" \
        && tar -C /s6 -Jxpf "s6-overlay-$f.tar.xz" || exit 1; \
    done

FROM --platform=$BUILDPLATFORM alpine:3 AS crs
ARG CRS_VERSION
ARG CRS_SHA256
ADD --checksum=sha256:${CRS_SHA256} https://github.com/coreruleset/coreruleset/archive/refs/tags/v${CRS_VERSION}.tar.gz /tmp/crs.tar.gz
WORKDIR /tmp/crs
RUN tar -xzf /tmp/crs.tar.gz --strip-components 1 \
    && mkdir -p /out/crs \
    && mv crs-setup.conf.example /out/crs-setup.conf \
    && mv rules plugins /out/crs/

# hadolint ignore=DL3006
FROM zts AS cli
ARG PKG_STAMP
COPY --link --from=ext /files/ /
# hadolint ignore=DL3018
RUN --mount=type=bind,from=ext,source=/deps,target=/tmp/deps \
    cat /tmp/deps/* > /tmp/runtime-deps \
    && apk upgrade --no-cache \
    && xargs apk add --no-cache setpriv < /tmp/runtime-deps \
    && cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && rm /tmp/runtime-deps
COPY --link rootfs/common/ rootfs/php/ /
ENV APP_ROOT=/app \
    HOME=/tmp \
    PHP_MEMORY_LIMIT=256M \
    PHP_UPLOAD_MAX_FILESIZE=32M \
    PHP_POST_MAX_SIZE=32M \
    PHP_MAX_EXECUTION_TIME=30 \
    PHP_OPCACHE_VALIDATE_TIMESTAMPS=1 \
    PHP_SESSION_COOKIE_HTTPONLY= \
    PHP_SESSION_USE_STRICT_MODE=0 \
    PHP_SESSION_COOKIE_SAMESITE=
WORKDIR /app
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["php", "-a"]

# hadolint ignore=DL3006
FROM zts-frankenphp AS frankenphp
ARG PKG_STAMP
COPY --link --from=ext /files/ /
# hadolint ignore=DL3018
RUN --mount=type=bind,from=ext,source=/deps,target=/tmp/deps \
    cat /tmp/deps/* > /tmp/runtime-deps \
    && apk upgrade --no-cache \
    && xargs apk add --no-cache setpriv < /tmp/runtime-deps \
    && cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && rm /tmp/runtime-deps \
    && chmod 1777 /data /config /data/caddy /config/caddy \
    # file caps stop frankenphp starting under --cap-drop ALL; a plain copy drops them
    && f=/usr/local/bin/frankenphp \
    && { setpriv --bounding-set=-all "$f" version >/dev/null 2>&1 || { cp "$f" "$f.new" && mv "$f.new" "$f"; }; } \
    && setpriv --bounding-set=-all "$f" version
COPY --link rootfs/common/ rootfs/php/ rootfs/frankenphp/ rootfs/modsecurity/ /
COPY --link --from=crs /out/ /etc/modsecurity/
ENV APP_ROOT=/app \
    HOME=/tmp \
    PHP_MEMORY_LIMIT=256M \
    PHP_UPLOAD_MAX_FILESIZE=32M \
    PHP_POST_MAX_SIZE=32M \
    PHP_MAX_EXECUTION_TIME=30 \
    PHP_OPCACHE_VALIDATE_TIMESTAMPS=1 \
    PHP_SESSION_COOKIE_HTTPONLY= \
    PHP_SESSION_USE_STRICT_MODE=0 \
    PHP_SESSION_COOKIE_SAMESITE=
WORKDIR /app
EXPOSE 8080
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["frankenphp", "run", "--config", "/etc/frankenphp/Caddyfile", "--adapter", "caddyfile"]

# hadolint ignore=DL3006
FROM fpm AS php-fpm
ARG PKG_STAMP
COPY --link --from=ext /files/ /
# hadolint ignore=DL3018
RUN --mount=type=bind,from=ext,source=/deps,target=/tmp/deps \
    cat /tmp/deps/* > /tmp/runtime-deps \
    && apk upgrade --no-cache \
    && xargs apk add --no-cache setpriv < /tmp/runtime-deps \
    && cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && rm /tmp/runtime-deps \
    && rm /usr/local/etc/php-fpm.d/zz-docker.conf /usr/local/etc/php-fpm.d/www.conf.default
COPY --link rootfs/common/ rootfs/php/ rootfs/php-fpm/ /
ENV APP_ROOT=/app \
    HOME=/tmp \
    PHP_MEMORY_LIMIT=256M \
    PHP_UPLOAD_MAX_FILESIZE=32M \
    PHP_POST_MAX_SIZE=32M \
    PHP_MAX_EXECUTION_TIME=30 \
    PHP_OPCACHE_VALIDATE_TIMESTAMPS=1 \
    PHP_SESSION_COOKIE_HTTPONLY= \
    PHP_SESSION_USE_STRICT_MODE=0 \
    PHP_SESSION_COOKIE_SAMESITE= \
    PHP_FPM_PM=dynamic \
    PHP_FPM_MAX_CHILDREN=10 \
    PHP_FPM_START_SERVERS=2 \
    PHP_FPM_MIN_SPARE_SERVERS=1 \
    PHP_FPM_MAX_SPARE_SERVERS=3 \
    PHP_FPM_MAX_REQUESTS=500 \
    PHP_FPM_REQUEST_TERMINATE_TIMEOUT=60
WORKDIR /app
EXPOSE 9000
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["php-fpm", "-R"]

FROM alpine:${ALPINE_VERSION} AS modsecurity-nginx
ARG NGINX_VERSION
ARG NGINX_SRC_SHA256
ARG MODSECURITY_NGINX_VERSION
ARG MODSECURITY_NGINX_SHA256
ARG LIBMODSECURITY_VERSION
ARG LIBMODSECURITY_SHA256
ADD --checksum=sha256:${NGINX_SRC_SHA256} https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz /tmp/nginx.tar.gz
ADD --checksum=sha256:${MODSECURITY_NGINX_SHA256} https://github.com/owasp-modsecurity/ModSecurity-nginx/releases/download/v${MODSECURITY_NGINX_VERSION}/ModSecurity-nginx-v${MODSECURITY_NGINX_VERSION}.tar.gz /tmp/connector.tar.gz
ADD --checksum=sha256:${LIBMODSECURITY_SHA256} https://github.com/owasp-modsecurity/ModSecurity/releases/download/v${LIBMODSECURITY_VERSION}/modsecurity-v${LIBMODSECURITY_VERSION}.tar.gz /tmp/libmodsecurity.tar.gz
# Alpine has no libmodsecurity package (ADR 0038)
# hadolint ignore=DL3018
RUN apk add --no-cache build-base linux-headers pcre2-dev libxml2-dev yajl-dev zlib-dev \
    && mkdir -p /src/libmodsecurity /src/connector /src/nginx /out/lib /out/module \
    && tar -xzf /tmp/libmodsecurity.tar.gz -C /src/libmodsecurity --strip-components 1 \
    && tar -xzf /tmp/connector.tar.gz -C /src/connector --strip-components 1 \
    && tar -xzf /tmp/nginx.tar.gz -C /src/nginx --strip-components 1
WORKDIR /src/libmodsecurity
RUN ./configure --prefix=/usr/local --disable-static --disable-examples --disable-doxygen-doc --without-curl --without-lua --without-geoip --without-maxmind \
    && make -j"$(nproc)" && make install \
    && cp -a /usr/local/lib/libmodsecurity.so* /out/lib/ \
    && strip --strip-unneeded /out/lib/libmodsecurity.so.*.*.*
WORKDIR /src/nginx
RUN ./configure --with-compat --add-dynamic-module=/src/connector \
    && make -j"$(nproc)" modules \
    && cp objs/ngx_http_modsecurity_module.so /out/module/ \
    && strip --strip-unneeded /out/module/*.so

FROM php-fpm AS php-fpm-nginx
ARG NGINX_VERSION
ADD --checksum=sha256:ff7cf138acc09f2a5029300ab713fe6a1440605fca72e2bab76a4da9206fec87 https://nginx.org/keys/nginx_signing.rsa.pub /etc/apk/keys/
# hadolint ignore=DL3018
RUN printf '@nginx https://nginx.org/packages/alpine/v%s/main\n' "$(cut -d. -f1,2 /etc/alpine-release)" >> /etc/apk/repositories \
    && apk add --no-cache "nginx@nginx~${NGINX_VERSION}" gettext-envsubst libstdc++ pcre2 libxml2 yajl \
    && rm /etc/nginx/conf.d/default.conf
COPY --link --from=s6 /s6/ /
COPY --link --from=modsecurity-nginx /out/module/ /usr/lib/nginx/modules/
COPY --link --from=modsecurity-nginx /out/lib/ /usr/local/lib/
COPY --link rootfs/nginx/ rootfs/s6/ rootfs/modsecurity/ /
COPY --link --from=crs /out/ /etc/modsecurity/
ENV PHP_FPM_HOST=127.0.0.1 \
    PHP_FPM_PORT=9000 \
    PHP_FPM_STATUS_ALLOW="127.0.0.1 ::1" \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_KEEP_ENV=1
STOPSIGNAL SIGTERM
EXPOSE 8080
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["/init"]

FROM alpine:${ALPINE_VERSION} AS nginx
ARG PKG_STAMP
ARG NGINX_VERSION
ADD --checksum=sha256:ff7cf138acc09f2a5029300ab713fe6a1440605fca72e2bab76a4da9206fec87 https://nginx.org/keys/nginx_signing.rsa.pub /etc/apk/keys/
# hadolint ignore=DL3018
RUN printf '@nginx https://nginx.org/packages/alpine/v%s/main\n' "$(cut -d. -f1,2 /etc/alpine-release)" >> /etc/apk/repositories \
    && apk upgrade --no-cache \
    && apk add --no-cache "nginx@nginx~${NGINX_VERSION}" gettext-envsubst libstdc++ pcre2 libxml2 yajl setpriv \
    && rm /etc/nginx/conf.d/default.conf
COPY --link --from=modsecurity-nginx /out/module/ /usr/lib/nginx/modules/
COPY --link --from=modsecurity-nginx /out/lib/ /usr/local/lib/
COPY --link rootfs/common/ rootfs/nginx/ rootfs/modsecurity/ /
COPY --link --from=crs /out/ /etc/modsecurity/
ENV APP_ROOT=/app \
    PHP_FPM_HOST=php-fpm \
    PHP_FPM_PORT=9000 \
    PHP_FPM_STATUS_ALLOW="127.0.0.1 ::1" \
    PHP_POST_MAX_SIZE=32M
WORKDIR /app
EXPOSE 8080
STOPSIGNAL SIGQUIT
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["nginx", "-e", "stderr", "-g", "daemon off;"]
