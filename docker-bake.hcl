variable "PHP_VERSION" { default = "8.5" }
variable "OS" { default = "alpine" }
variable "PLATFORMS" { default = "" }
variable "PHP_TAG" {
  default = ""
  validation {
    condition     = PHP_TAG != ""
    error_message = "PHP_TAG (php-src tag, e.g. php-8.5.11) is required; use scripts/resolve-php-tag.sh."
  }
}
# space-separated build products restored under PRODUCTS_DIR, used instead of building them (ADR 0023)
variable "PRODUCTS" { default = "" }
variable "PRODUCTS_DIR" { default = "products" }

variable "ALPINE_VERSION" { default = "3" }
# changes per CI day so final stages re-run apk/apt upgrade instead of reusing cached package layers
variable "PKG_STAMP" { default = "" }
variable "FRANKENPHP_SRC_VERSION" { default = "1.13.5" }
variable "FRANKENPHP_SRC_SHA256" { default = "c853ae46bfa87a355a8dd3f18e25fb7e986a9fbff4b0ae70139b7fe6662f4a83" }
variable "CORAZA_CADDY_VERSION" { default = "2.6.2" }
variable "CORAZA_CADDY_SHA256" { default = "ce9040123573fcb21e5d5c64f4f4316187250efff6cda68f0b4b61143152b57c" }
variable "CRS_VERSION" { default = "4.31.0" }
variable "CRS_SHA256" { default = "ee97340420db67e0c090240dd1ece46a1e0636e959c0d4747491c971538da886" }
variable "MODSECURITY_NGINX_VERSION" { default = "1.0.4" }
variable "MODSECURITY_NGINX_SHA256" { default = "6bdc7570911be884c1e43aaf85046137f9fde0cfa0dd4a55b853c81c45a13313" }
# Alpine only; Debian uses the distro package
variable "LIBMODSECURITY_VERSION" { default = "3.0.17" }
variable "LIBMODSECURITY_SHA256" { default = "f283b33d5c21130fd3a15c84a93a1abe12bd1949edaf44288b12af571b671a50" }
variable "GO_VERSION" { default = "1.27" }
variable "WATCHER_VERSION" { default = "0.14.5" }
variable "WATCHER_SHA256" { default = "190bbe5e19923083db2beb3aa68f4e99a563c8f685d8037b0536780b0116c4d3" }
variable "NGINX_VERSION" { default = "1.30.6" }
variable "NGINX_SRC_SHA256" { default = "3cf46f5ed7504d460125866b7bea99fb357f31d887e2e63b35503310e9b8b6c8" }
variable "S6_OVERLAY_VERSION" { default = "3.2.3.2" }
variable "PIE_VERSION" { default = "1.5.3" }
variable "GRPC_VERSION" { default = "1.85.0" }
variable "REDIS_VERSION" { default = "6.3.0" }
variable "APCU_VERSION" { default = "5.1.28" }
variable "MONGODB_VERSION" { default = "2.5.5" }
variable "OPENTELEMETRY_VERSION" { default = "1.4.2" }
variable "PROTOBUF_VERSION" { default = "35.1" }

# git commit, set by CI
variable "REVISION" { default = "" }

variable "NGINX_BASE_DIGEST" { default = "" }

function "ext_versions" {
  params = []
  result = {
    grpc          = GRPC_VERSION
    redis         = REDIS_VERSION
    apcu          = APCU_VERSION
    mongodb       = MONGODB_VERSION
    opentelemetry = OPENTELEMETRY_VERSION
    protobuf      = PROTOBUF_VERSION
  }
}

# extensions built as their own product, if this PHP version has them
function "ext_products" {
  params = []
  result = [for ext, v in ext_versions() : ext if contains(VERSIONS[PHP_VERSION].extensions, ext)]
}

function "product_names" {
  params = []
  result = concat(["php"], VERSIONS[PHP_VERSION].frankenphp ? ["frankenphp"] : [], [for ext in ext_products() : "ext-${ext}"])
}

# named contexts for the restored products among names
function "products" {
  params = [names]
  result = { for n in names : n => "${PRODUCTS_DIR}/${n}" if contains(split(" ", PRODUCTS), n) }
}

function "oci_labels" {
  params = [version]
  result = merge({
    "org.opencontainers.image.source"   = "https://github.com/mintopia/php-base-images"
    "org.opencontainers.image.licenses" = "MIT"
    "org.opencontainers.image.version"  = version
  }, REVISION == "" ? {} : { "org.opencontainers.image.revision" = REVISION })
}

function "tag" {
  params = [variant]
  result = "php:${PHP_VERSION}-${OS}-${variant}"
}

function "base_labels" {
  params = [name, digest]
  result = {
    "org.opencontainers.image.base.name"   = name
    "org.opencontainers.image.base.digest" = digest
  }
}

function "os_base" {
  params = []
  result = { alpine = "docker.io/library/alpine:${ALPINE_VERSION}", trixie = "docker.io/library/debian:trixie-slim" }[OS]
}

# the restored modsecurity-nginx product, else one built from php-src.Dockerfile
function "modsecurity_nginx_contexts" {
  params = []
  result = merge({ modsecurity-nginx = "target:product-modsecurity-nginx" }, products(["modsecurity-nginx"]))
}

function "modsecurity_labels" {
  params = []
  result = merge({
    "net.mintopia.modsecurity-nginx.version" = MODSECURITY_NGINX_VERSION
    "net.mintopia.crs.version"               = CRS_VERSION
  }, OS == "alpine" ? { "net.mintopia.libmodsecurity.version" = LIBMODSECURITY_VERSION } : {})
}

function "php_labels" {
  params = []
  result = merge(base_labels(os_base(), NGINX_BASE_DIGEST), {
    "net.mintopia.php.source" = "php-src"
    "net.mintopia.php.tag"    = PHP_TAG
  })
}

group "default" {
  targets = concat(
    ["cli", "php-fpm", "php-fpm-nginx", "nginx"],
    VERSIONS[PHP_VERSION].frankenphp ? ["frankenphp"] : [],
  )
}

# every build product of the Lane, each exported on its own by the products job
group "products" {
  targets = [for n in product_names() : "product-${n}"]
}

target "_common" {
  dockerfile = "${OS}.Dockerfile"
  platforms  = PLATFORMS == "" ? [] : split(",", PLATFORMS)
  secret     = ["id=github_token,env=GITHUB_TOKEN"]
  args = {
    NGINX_VERSION      = NGINX_VERSION
    S6_OVERLAY_VERSION = S6_OVERLAY_VERSION
    PKG_STAMP          = PKG_STAMP
  }
  labels = merge(oci_labels(trimprefix(PHP_TAG, "php-")), { "net.mintopia.pie.version" = PIE_VERSION }, {
    for ext, version in ext_versions() : "net.mintopia.ext.${ext}.version" => version if contains(VERSIONS[PHP_VERSION].extensions, ext)
  })
}

target "cli" {
  inherits = ["_common"]
  target   = "cli"
  tags     = [tag("cli")]
  labels   = php_labels()
  contexts = { zts = "target:src-zts", ext = "target:src-ext" }
}

target "frankenphp" {
  inherits = ["_common"]
  target   = "frankenphp"
  tags     = [tag("frankenphp")]
  labels = merge(php_labels(), {
    "net.mintopia.frankenphp.version"   = FRANKENPHP_SRC_VERSION
    "net.mintopia.coraza-caddy.version" = CORAZA_CADDY_VERSION
    "net.mintopia.crs.version"          = CRS_VERSION
  })
  contexts = { zts-frankenphp = "target:src-frankenphp", ext = "target:src-ext", crs = "target:src-crs" }
}

target "php-fpm" {
  inherits = ["_common"]
  target   = "php-fpm"
  tags     = [tag("php-fpm")]
  labels   = php_labels()
  contexts = { fpm = "target:src-fpm", ext = "target:src-ext" }
}

target "php-fpm-nginx" {
  inherits = ["_common"]
  target   = "php-fpm-nginx"
  tags     = [tag("php-fpm-nginx")]
  contexts = merge({ fpm = "target:src-fpm", ext = "target:src-ext", crs = "target:src-crs" }, modsecurity_nginx_contexts())
  labels = merge(php_labels(), modsecurity_labels(), {
    "net.mintopia.nginx.version" = NGINX_VERSION
    "net.mintopia.s6.version"    = S6_OVERLAY_VERSION
  })
}

target "nginx" {
  dockerfile = "${OS}.Dockerfile"
  platforms  = PLATFORMS == "" ? [] : split(",", PLATFORMS)
  target     = "nginx"
  tags       = [tag("nginx")]
  args       = { NGINX_VERSION = NGINX_VERSION, ALPINE_VERSION = ALPINE_VERSION }
  contexts   = merge({ crs = "target:src-crs" }, modsecurity_nginx_contexts())
  labels = merge(oci_labels(NGINX_VERSION), base_labels(os_base(), NGINX_BASE_DIGEST), modsecurity_labels(), {
    "net.mintopia.nginx.version" = NGINX_VERSION
  })
}

target "_src" {
  dockerfile = "php-src.Dockerfile"
  platforms  = PLATFORMS == "" ? [] : split(",", PLATFORMS)
  # anonymous GitHub API calls hit the shared runner IP rate limit
  secret = ["id=github_token,env=GITHUB_TOKEN"]
  args = {
    PHP_TAG                = PHP_TAG
    OS                     = OS
    ALPINE_VERSION         = ALPINE_VERSION
    PIE_VERSION            = PIE_VERSION
    FRANKENPHP_SRC_VERSION = FRANKENPHP_SRC_VERSION
    FRANKENPHP_SRC_SHA256  = FRANKENPHP_SRC_SHA256
    CORAZA_CADDY_VERSION   = CORAZA_CADDY_VERSION
    CORAZA_CADDY_SHA256    = CORAZA_CADDY_SHA256
    GO_VERSION             = GO_VERSION
    WATCHER_VERSION        = WATCHER_VERSION
    WATCHER_SHA256         = WATCHER_SHA256
    EXTENSIONS             = join(" ", VERSIONS[PHP_VERSION].extensions)
    GRPC_VERSION           = GRPC_VERSION
    REDIS_VERSION          = REDIS_VERSION
    APCU_VERSION           = APCU_VERSION
    MONGODB_VERSION        = MONGODB_VERSION
    OPENTELEMETRY_VERSION  = OPENTELEMETRY_VERSION
    PROTOBUF_VERSION       = PROTOBUF_VERSION
  }
}

target "src-zts" {
  inherits = ["_src"]
  target   = "zts"
  contexts = products(["php"])
}

target "src-fpm" {
  inherits = ["_src"]
  target   = "fpm"
  contexts = products(["php"])
}

target "src-frankenphp" {
  inherits = ["_src"]
  target   = "zts-frankenphp"
  contexts = products(["php", "frankenphp"])
}

target "src-ext" {
  inherits = ["_src"]
  target   = "ext"
  contexts = products(concat(["php", "libgrpc"], [for ext in ext_products() : "ext-${ext}"]))
}

target "product-php" {
  inherits = ["_src"]
  target   = "php"
}

target "product-frankenphp" {
  inherits = ["_src"]
  target   = "frankenphp"
  contexts = products(["php"])
}

target "product-ext" {
  name     = "product-ext-${ext}"
  matrix   = { ext = ext_products() }
  inherits = ["_src"]
  target   = "ext-${ext}"
  contexts = products(["php", "libgrpc"])
}

# shared by every leg of an OS and arch, so built by its own job, not the products group (ADR 0030)
target "product-libgrpc" {
  inherits = ["_src"]
  target   = "libgrpc"
}

# like libgrpc, shared by every PHP version of an OS and arch, so built by its own job (ADR 0038)
target "product-modsecurity-nginx" {
  inherits = ["_src"]
  target   = "modsecurity-nginx"
  args = {
    NGINX_VERSION             = NGINX_VERSION
    NGINX_SRC_SHA256          = NGINX_SRC_SHA256
    MODSECURITY_NGINX_VERSION = MODSECURITY_NGINX_VERSION
    MODSECURITY_NGINX_SHA256  = MODSECURITY_NGINX_SHA256
    LIBMODSECURITY_VERSION    = LIBMODSECURITY_VERSION
    LIBMODSECURITY_SHA256     = LIBMODSECURITY_SHA256
  }
}

target "src-crs" {
  inherits = ["_src"]
  target   = "crs"
  args     = { CRS_VERSION = CRS_VERSION, CRS_SHA256 = CRS_SHA256 }
}
