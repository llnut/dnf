#!/usr/bin/env bash
# docker-bake.hcl 按版本展开 server 与 full 的结果检查

if ! SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd); then
    echo "FAIL: failed to resolve script directory" >&2
    exit 1
fi
REPO_ROOT=$(cd -- "${SCRIPT_DIR}/../.." && pwd)
BAKE_FILE="${REPO_ROOT}/.github/bake/docker-bake.hcl"
OS_LIST=(debian13 ubuntu26 alma9 centos7)
# 固定的示例版本, CI 测试任务不拉取 pvf 目录
SAMPLE_VERSIONS=qf1031,qf1031-dc
REG=registry.example/llnut/dnf
# 清除环境中同名的 bake 变量, 结果只由各用例传入的值决定
BAKE_VARS=(OS BASE_TAG DB_TAG BASE_TAGS_CSV DB_TAGS_CSV SERVER_TAGS_CSV FULL_TAGS_CSV
    VERSIONS_CSV CACHE_REPO CACHE_SLUG CACHE_FALLBACK_SLUG CACHE_VERSION)

passed=0

fail() {
    echo "FAIL $*" >&2
    exit 1
}

# 本地缺少工具时跳过, CI 中必须执行
require_tool() {
    local name=$1
    shift
    if "$@" >/dev/null 2>&1; then
        return 0
    fi
    if [ "${GITHUB_ACTIONS:-}" = true ]; then
        fail "${name} is required in CI"
    fi
    echo "skip: ${name} is not available"
    exit 0
}

require_tool "docker buildx" docker buildx version
require_tool jq command -v jq

if ! WORK=$(mktemp -d); then
    fail "failed to create work directory"
fi
trap 'rm -rf "$WORK"' EXIT

assert_eq() {
    local expected=$1
    local actual=$2
    local message=$3
    if [ "$expected" != "$actual" ]; then
        fail "${message}: expected '${expected}', got '${actual}'"
    fi
    passed=$((passed + 1))
}

# 用法: bake_print <输出文件> [VAR=值 ...] -- <目标 ...>
bake_print() {
    local out=$1
    shift
    local -a vars=() unset_args=()
    local name
    for name in "${BAKE_VARS[@]}"; do
        unset_args+=(-u "$name")
    done
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
        vars+=("$1")
        shift
    done
    shift
    (cd "$REPO_ROOT" && env "${unset_args[@]}" "${vars[@]}" docker buildx bake -f "$BAKE_FILE" --print "$@") >"$out" 2>"${out}.err"
}

query() {
    local file=$1
    local filter=$2
    local value
    if ! value=$(jq -r "$filter" "$file"); then
        fail "jq failed on ${file}: ${filter}"
    fi
    printf '%s\n' "$value"
}

test_versions_expand_per_os() {
    local os out
    for os in "${OS_LIST[@]}"; do
        out="${WORK}/${os}.json"
        if ! bake_print "$out" \
            OS="$os" VERSIONS_CSV="$SAMPLE_VERSIONS" \
            CACHE_SLUG=feat-x CACHE_FALLBACK_SLUG=main \
            SERVER_TAGS_CSV="${REG}:${os}-server-{version}-dev-abc1234" \
            FULL_TAGS_CSV="${REG}:${os}-{version}-dev-abc1234,${REG}:${os}-{version}-dev-latest" \
            -- base db server full; then
            fail "bake --print failed for ${os}: $(cat "${out}.err")"
        fi

        assert_eq "base db full-qf1031 full-qf1031-dc server-qf1031 server-qf1031-dc" \
            "$(query "$out" '.target | keys | join(" ")')" "${os}: one server and one full target per version"
        assert_eq "server-qf1031 server-qf1031-dc" \
            "$(query "$out" '.group.server.targets | join(" ")')" "${os}: server group lists every version"
        assert_eq "${REG}:${os}-server-qf1031-dc-dev-abc1234" \
            "$(query "$out" '.target["server-qf1031-dc"].tags | join(",")')" "${os}: server tag carries the version"
        assert_eq "${REG}:${os}-qf1031-dev-abc1234,${REG}:${os}-qf1031-dev-latest" \
            "$(query "$out" '.target["full-qf1031"].tags | join(",")')" "${os}: every full tag carries the version"
        assert_eq "qf1031-dc qf1031-dc" \
            "$(query "$out" '[.target["server-qf1031-dc"], .target["full-qf1031-dc"]] | map(.args.DNF_VERSION) | join(" ")')" \
            "${os}: DNF_VERSION follows the target"
        assert_eq "build/${os}/Dockerfile.server build/${os}/Dockerfile.full" \
            "$(query "$out" '[.target["server-qf1031"], .target["full-qf1031"]] | map(.dockerfile) | join(" ")')" \
            "${os}: dockerfile paths"
        if [ ! -f "${REPO_ROOT}/build/${os}/Dockerfile.server" ] || [ ! -f "${REPO_ROOT}/build/${os}/Dockerfile.full" ]; then
            fail "${os}: dockerfile missing"
        fi
        passed=$((passed + 1))

        assert_eq "2 0 2 0" \
            "$(query "$out" '[.target["server-qf1031"], .target["server-qf1031-dc"], .target["full-qf1031"], .target["full-qf1031-dc"]] | map((.["cache-to"] // []) | length) | join(" ")')" \
            "${os}: only CACHE_VERSION exports cache"

        if [ "$os" = centos7 ]; then
            assert_eq 3 "$(query "$out" '.target["server-qf1031-dc"]["cache-from"] | length')" "${os}: no cross-stage cache source"
        else
            assert_eq 5 "$(query "$out" '.target["server-qf1031-dc"]["cache-from"] | length')" "${os}: cross-stage cache source"
        fi
    done
}

test_default_builds_single_version() {
    local out="${WORK}/default.json"
    if ! bake_print "$out" -- server full; then
        fail "bake --print failed with defaults: $(cat "${out}.err")"
    fi
    assert_eq "full-qf1031 server-qf1031" "$(query "$out" '.target | keys | join(" ")')" "defaults build qf1031 only"
}

test_cache_falls_back_to_first_version() {
    local out="${WORK}/fallback.json"
    if ! bake_print "$out" VERSIONS_CSV=cx1031,dzds -- server; then
        fail "bake --print failed without qf1031: $(cat "${out}.err")"
    fi
    assert_eq "2 0" \
        "$(query "$out" '[.target["server-cx1031"], .target["server-dzds"]] | map((.["cache-to"] // []) | length) | join(" ")')" \
        "first version exports cache when CACHE_VERSION is absent"
}

test_level_cap_follows_version() {
    local out="${WORK}/level-cap.json"
    if ! bake_print "$out" VERSIONS_CSV=qf1031,qf1031-dc,cx1031,dzds -- server full; then
        fail "bake --print failed for level cap: $(cat "${out}.err")"
    fi
    local version caps
    for version in qf1031 qf1031-dc cx1031; do
        caps=$(query "$out" "[.target[\"server-${version}\"], .target[\"full-${version}\"]] | map(.args.LEVEL_CAP) | join(\" \")")
        assert_eq "85 85" "$caps" "${version} keeps the native level cap 85"
    done
    assert_eq "70 70" \
        "$(query "$out" '[.target["server-dzds"], .target["full-dzds"]] | map(.args.LEVEL_CAP) | join(" ")')" \
        "dzds caps the level at 70"
}

test_missing_placeholder_is_rejected() {
    local out="${WORK}/reject.json"

    if bake_print "$out" VERSIONS_CSV="$SAMPLE_VERSIONS" \
        SERVER_TAGS_CSV="${REG}:server-{version}-dev,${REG}:server-dev" -- server; then
        fail "server tag without {version} must be rejected"
    fi
    if ! grep -q 'SERVER_TAGS_CSV: every tag must contain {version}' "${out}.err"; then
        fail "unexpected error for server tags: $(cat "${out}.err")"
    fi
    passed=$((passed + 1))

    if bake_print "$out" VERSIONS_CSV="$SAMPLE_VERSIONS" FULL_TAGS_CSV="${REG}:full-dev" -- full; then
        fail "full tag without {version} must be rejected"
    fi
    if ! grep -q 'FULL_TAGS_CSV: every tag must contain {version}' "${out}.err"; then
        fail "unexpected error for full tags: $(cat "${out}.err")"
    fi
    passed=$((passed + 1))

    if ! bake_print "$out" VERSIONS_CSV=qf1031 SERVER_TAGS_CSV="${REG}:server-dev" -- server; then
        fail "a single version may use a tag without {version}: $(cat "${out}.err")"
    fi
    passed=$((passed + 1))
}

test_versions_expand_per_os
test_default_builds_single_version
test_cache_falls_back_to_first_version
test_level_cap_follows_version
test_missing_placeholder_is_rejected

echo "pass=$passed failed=0"
