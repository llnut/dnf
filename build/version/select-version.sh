#!/usr/bin/env bash
# 按版本挑选 Script.tgz 与 init_sql.tgz, 写入镜像模板目录
# 用法: select-version.sh <版本> <源目录> <目标目录>

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
# shellcheck source=build/version/lib.sh
if ! source "${SCRIPT_DIR}/lib.sh"; then
    echo "select-version: 无法加载 ${SCRIPT_DIR}/lib.sh" >&2
    exit 1
fi

export LC_ALL=C

err() {
    echo "select-version: $*" >&2
}

assemble_script() {
    local dir=$1 out=$2
    local f expect i=0
    local -a parts=()

    for f in "$dir"/Script.tgz.[0-9][0-9]; do
        [ -e "$f" ] && parts+=("$f")
    done

    if [ -f "$dir/Script.tgz" ]; then
        if [ "${#parts[@]}" -gt 0 ]; then
            err "$dir 内同时存在 Script.tgz 与分卷, 无法选择 pvf 压缩包"
            return 1
        fi
        if ! cp "$dir/Script.tgz" "$out"; then
            err "复制 $dir/Script.tgz 失败"
            return 1
        fi
        return 0
    fi

    if [ "${#parts[@]}" -eq 0 ]; then
        err "$dir 内没有 Script.tgz 或 Script.tgz.00 等分卷"
        return 1
    fi

    for f in "${parts[@]}"; do
        printf -v expect '%s/Script.tgz.%02d' "$dir" "$i"
        if [ "$f" != "$expect" ]; then
            err "分卷序号不连续, 缺少 ${expect##*/}"
            return 1
        fi
        i=$((i + 1))
    done

    if ! cat "${parts[@]}" >"$out"; then
        err "拼接 $dir 内的分卷失败"
        return 1
    fi
}

verify_script() {
    local file=$1 list
    if ! list=$(tar -tzf "$file" 2>&1); then
        err "Script.tgz 无法解压, 文件可能缺少分卷或损坏: $list"
        return 1
    fi
    if ! grep -qxE '(\./)?Script\.pvf' <<<"$list"; then
        err "Script.tgz 内没有 Script.pvf"
        return 1
    fi
}

# 版本目录存在但缺少 init_sql.tgz 时报错, 不回退到默认模板
pick_init_sql() {
    local db_dir=$1 version=$2 sql
    if [ -d "$db_dir/$version" ]; then
        sql="$db_dir/$version/init_sql.tgz"
    else
        sql="$db_dir/init_sql.tgz"
    fi
    if [ ! -f "$sql" ]; then
        err "数据库模板不存在: $sql"
        return 1
    fi
    if ! tar -tzf "$sql" >/dev/null 2>&1; then
        err "数据库模板无法解压: $sql"
        return 1
    fi
    printf '%s\n' "$sql"
}

main() {
    if [ "$#" -ne 3 ]; then
        echo "用法: select-version.sh <版本> <源目录> <目标目录>" >&2
        return 2
    fi

    local version=$1 src=$2 dest=$3
    local pvf_dir sql staged_script staged_sql

    if ! dnf_version_name_valid "$version"; then
        err "版本名非法: '$version', $DNF_VERSION_NAME_RULE"
        return 1
    fi

    pvf_dir="$src/pvf/$version"
    if [ ! -d "$pvf_dir" ]; then
        err "版本目录不存在: $pvf_dir"
        return 1
    fi

    if ! sql=$(pick_init_sql "$src/db" "$version"); then
        return 1
    fi

    if ! mkdir -p "$dest"; then
        err "无法创建目标目录: $dest"
        return 1
    fi

    staged_script="$dest/.Script.tgz.partial"
    staged_sql="$dest/.init_sql.tgz.partial"

    if ! assemble_script "$pvf_dir" "$staged_script" || ! verify_script "$staged_script"; then
        rm -f "$staged_script"
        return 1
    fi

    if ! cp "$sql" "$staged_sql"; then
        err "复制 $sql 失败"
        rm -f "$staged_script" "$staged_sql"
        return 1
    fi

    if ! chmod 644 "$staged_script" "$staged_sql" ||
        ! mv -f "$staged_script" "$dest/Script.tgz" ||
        ! mv -f "$staged_sql" "$dest/init_sql.tgz"; then
        err "写入 $dest 失败"
        rm -f "$staged_script" "$staged_sql"
        return 1
    fi

    echo "select-version: 版本 $version 使用 ${pvf_dir#"$src"/} 与 ${sql#"$src"/}"
}

main "$@"
exit $?
