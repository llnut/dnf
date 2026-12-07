#!/usr/bin/env bash
# 游戏版本相关的共用函数

DNF_VERSION_NAME_RULE='由小写字母与数字组成, 可用 "-" 分隔, 每一段不能使用 base db server full dev release latest 等关键词'

# 版本名的任一段不能是层级名或 tag 后缀关键字
dnf_version_name_valid() {
    local LC_ALL=C
    local name=$1 part
    local -a parts=()

    if [[ ! "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
        return 1
    fi

    IFS='-' read -ra parts <<<"$name"
    for part in "${parts[@]}"; do
        case "$part" in
        base | db | server | full | dev | release | latest) return 1 ;;
        esac
    done
    return 0
}

# 列出 pvf 根目录下的版本
dnf_version_list_csv() {
    local root=$1
    local LC_ALL=C
    local dir name csv=""
    local -a names=()

    if [ ! -d "$root" ]; then
        echo "pvf 根目录不存在: $root" >&2
        return 1
    fi

    # 通配符末尾不加 "/", 否则 qf1031-dc 会排到 qf1031 之前
    for dir in "$root"/*; do
        [ -d "$dir" ] || continue
        name=${dir##*/}
        if ! dnf_version_name_valid "$name"; then
            echo "版本目录名非法: $name, $DNF_VERSION_NAME_RULE" >&2
            return 2
        fi
        names+=("$name")
    done

    if [ "${#names[@]}" -eq 0 ]; then
        echo "pvf 根目录下没有版本目录: $root" >&2
        return 1
    fi

    for name in "${names[@]}"; do
        csv="${csv:+$csv,}$name"
    done
    printf '%s\n' "$csv"
}
