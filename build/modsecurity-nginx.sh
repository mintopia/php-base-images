#!/bin/sh
# ModSecurity-nginx as a dynamic module for nginx.org's NGINX_VERSION, in /out with the runtime packages the images install (ADR 0038).
# Alpine has no libmodsecurity package, so it builds v3 from source and ships the library too.
set -eux

mkdir -p /src/connector /src/nginx /out/usr/lib/nginx/modules /out/deps
tar -xzf /tmp/connector.tar.gz -C /src/connector --strip-components 1
tar -xzf /tmp/nginx.tar.gz -C /src/nginx --strip-components 1

if command -v apk >/dev/null; then
	apk add --no-cache build-base linux-headers pcre2-dev libxml2-dev yajl-dev zlib-dev
	mkdir -p /src/libmodsecurity /out/usr/local/lib
	tar -xzf /tmp/libmodsecurity.tar.gz -C /src/libmodsecurity --strip-components 1
	cd /src/libmodsecurity
	./configure --prefix=/usr/local --disable-static --disable-examples --disable-doxygen-doc --without-curl --without-lua --without-geoip --without-maxmind
	make -j"$(nproc)"
	make install
	cp -a /usr/local/lib/libmodsecurity.so* /out/usr/local/lib/
	strip --strip-unneeded /out/usr/local/lib/libmodsecurity.so.*.*.*
	echo libstdc++ pcre2 libxml2 yajl > /out/deps/modsecurity-nginx
else
	apt-get update
	apt-get install -y --no-install-recommends build-essential libmodsecurity-dev libpcre2-dev zlib1g-dev
	echo libmodsecurity3t64 > /out/deps/modsecurity-nginx
	# the images must run a libmodsecurity at least as new as the one the module linked against
	dpkg-query -W -f='${Version}' libmodsecurity-dev > /out/libmodsecurity.version
fi

cd /src/nginx
./configure --with-compat --add-dynamic-module=/src/connector
make -j"$(nproc)" modules
cp objs/ngx_http_modsecurity_module.so /out/usr/lib/nginx/modules/
strip --strip-unneeded /out/usr/lib/nginx/modules/*.so
