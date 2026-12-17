# Bake configuration for the multi-OS image set: base, db, server, full.
# CI env vars populate the variables. Defaults allow local invocation.

variable "OS" {
  default = "debian13"
}

variable "BASE_TAG" {
  default = ""
}

variable "DB_TAG" {
  default = ""
}

variable "BASE_TAGS_CSV" {
  default = ""
}

variable "DB_TAGS_CSV" {
  default = ""
}

# 有多个版本时, 不带 {version} 的 tag 会被各版本重复推送。
# validation 中无法调用自定义函数, 所以这里没有复用 tag_list。
variable "SERVER_TAGS_CSV" {
  default = ""
  validation {
    condition     = length(compact(split(",", VERSIONS_CSV))) <= 1 || length([for t in compact(split(",", SERVER_TAGS_CSV)) : t if replace(t, "{version}", "") == t]) == 0
    error_message = "SERVER_TAGS_CSV: every tag must contain {version} when VERSIONS_CSV lists more than one version."
  }
}

variable "FULL_TAGS_CSV" {
  default = ""
  validation {
    condition     = length(compact(split(",", VERSIONS_CSV))) <= 1 || length([for t in compact(split(",", FULL_TAGS_CSV)) : t if replace(t, "{version}", "") == t]) == 0
    error_message = "FULL_TAGS_CSV: every tag must contain {version} when VERSIONS_CSV lists more than one version."
  }
}

variable "VERSIONS_CSV" {
  default = "qf1031"
}

variable "CACHE_REPO" {
  default = "ghcr.io/llnut/dnf-cache"
}

variable "CACHE_SLUG" {
  default = "main"
}

variable "CACHE_FALLBACK_SLUG" {
  default = "main"
}

function "tag_list" {
  params = [csv]
  result = compact(split(",", csv))
}

function "version_tags" {
  params = [csv, version]
  result = tag_list(replace(csv, "{version}", version))
}

variable "CACHE_VERSION" {
  default = "qf1031"
}

function "is_cache_exporter" {
  params = [version]
  result = version == (contains(tag_list(VERSIONS_CSV), CACHE_VERSION) ? CACHE_VERSION : tag_list(VERSIONS_CSV)[0])
}

function "level_cap" {
  params = [version]
  result = lookup({ dzds = "70" }, version, "85")
}

# Targets must be invoked explicitly: db / server depend on a published base image,
# and full depends on a published db image, so a "build all" group would fail.

# Shared image exporter settings. Every published target inherits this block.
#
# oci-artifact=false keeps attestation manifests in the legacy image manifest
# form. buildkit 0.32.0 changed the default to the OCI artifact form. That
# form uses application/vnd.oci.empty.v1+json as the config descriptor.
# Aliyun ACR rejects the descriptor with "unknown manifest class". The
# release push then fails. Drop this block once Aliyun ACR accepts the OCI
# artifact form.
#
# The buildx --push flag adds push=true to this entry instead of replacing it.
target "_common" {
  output = ["type=image,oci-artifact=false"]
}

target "base" {
  inherits   = ["_common"]
  context    = "."
  dockerfile = "build/${OS}/Dockerfile.base"
  tags       = tag_list(BASE_TAGS_CSV)
  cache-from = [
    "type=registry,ref=${CACHE_REPO}:${OS}-base-${CACHE_SLUG}",
    "type=registry,ref=${CACHE_REPO}:${OS}-base-${CACHE_FALLBACK_SLUG}",
    "type=gha,scope=${OS}-base",
  ]
  cache-to = [
    "type=registry,ref=${CACHE_REPO}:${OS}-base-${CACHE_SLUG},mode=max,ignore-error=true",
    "type=gha,mode=max,scope=${OS}-base,ignore-error=true",
  ]
}

target "db" {
  inherits   = ["_common"]
  context    = "."
  dockerfile = "build/${OS}/Dockerfile.db"
  tags       = tag_list(DB_TAGS_CSV)
  args = {
    BASE_TAG = BASE_TAG
  }
  cache-from = [
    "type=registry,ref=${CACHE_REPO}:${OS}-db-${CACHE_SLUG}",
    "type=registry,ref=${CACHE_REPO}:${OS}-db-${CACHE_FALLBACK_SLUG}",
    "type=gha,scope=${OS}-db",
  ]
  cache-to = [
    "type=registry,ref=${CACHE_REPO}:${OS}-db-${CACHE_SLUG},mode=max,ignore-error=true",
    "type=gha,mode=max,scope=${OS}-db,ignore-error=true",
  ]
}

# On debian13, ubuntu26, and alma9, server and full share the dnf-compat-layer
# rust builder stage. They reuse each other's cached builder layers across runs.
# centos7 has neither builder stage; its Dockerfiles are single-FROM. The cross-
# reference would never match, so the conditional removes it to avoid noise.
target "server" {
  name       = "server-${version}"
  matrix     = { version = tag_list(VERSIONS_CSV) }
  inherits   = ["_common"]
  context    = "."
  dockerfile = "build/${OS}/Dockerfile.server"
  tags       = version_tags(SERVER_TAGS_CSV, version)
  args = {
    BASE_TAG    = BASE_TAG
    DNF_VERSION = version
    LEVEL_CAP   = level_cap(version)
  }
  cache-from = concat(
    [
      "type=registry,ref=${CACHE_REPO}:${OS}-server-${CACHE_SLUG}",
      "type=registry,ref=${CACHE_REPO}:${OS}-server-${CACHE_FALLBACK_SLUG}",
      "type=gha,scope=${OS}-server",
    ],
    OS == "centos7" ? [] : [
      "type=registry,ref=${CACHE_REPO}:${OS}-full-${CACHE_SLUG}",
      "type=registry,ref=${CACHE_REPO}:${OS}-full-${CACHE_FALLBACK_SLUG}",
    ]
  )
  cache-to = is_cache_exporter(version) ? [
    "type=registry,ref=${CACHE_REPO}:${OS}-server-${CACHE_SLUG},mode=max,ignore-error=true",
    "type=gha,mode=max,scope=${OS}-server,ignore-error=true",
  ] : []
}

target "full" {
  name       = "full-${version}"
  matrix     = { version = tag_list(VERSIONS_CSV) }
  inherits   = ["_common"]
  context    = "."
  dockerfile = "build/${OS}/Dockerfile.full"
  tags       = version_tags(FULL_TAGS_CSV, version)
  args = {
    DB_TAG      = DB_TAG
    DNF_VERSION = version
    LEVEL_CAP   = level_cap(version)
  }
  cache-from = concat(
    [
      "type=registry,ref=${CACHE_REPO}:${OS}-full-${CACHE_SLUG}",
      "type=registry,ref=${CACHE_REPO}:${OS}-full-${CACHE_FALLBACK_SLUG}",
      "type=gha,scope=${OS}-full",
    ],
    OS == "centos7" ? [] : [
      "type=registry,ref=${CACHE_REPO}:${OS}-server-${CACHE_SLUG}",
      "type=registry,ref=${CACHE_REPO}:${OS}-server-${CACHE_FALLBACK_SLUG}",
    ]
  )
  cache-to = is_cache_exporter(version) ? [
    "type=registry,ref=${CACHE_REPO}:${OS}-full-${CACHE_SLUG},mode=max,ignore-error=true",
    "type=gha,mode=max,scope=${OS}-full,ignore-error=true",
  ] : []
}

# Build db and server concurrently inside one buildkit invocation.
# Both targets share the same FROM base image, so buildkit pulls and holds its
# layers only once. The resource profiles do not overlap: db is IO and network
# bound for the mysql binary download; server is CPU bound for the rust compile.
group "middle" {
  targets = ["db", "server"]
}
