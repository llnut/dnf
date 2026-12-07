#!/usr/bin/env bash
# 把 Script.pvf 压缩为 Script.tgz, 超过分卷大小时自动切分
# 用法: pack-pvf.sh <版本> [Script.pvf 路径]
# PVF_ROOT 指定 pvf 根目录, PVF_PART_SIZE 指定分卷大小, 默认 90 MiB

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
# shellcheck source=build/version/lib.sh
if ! source "${SCRIPT_DIR}/lib.sh"; then
    echo "pack-pvf: 无法加载 ${SCRIPT_DIR}/lib.sh" >&2
    exit 1
fi

DEFAULT_PVF_ROOT="$(cd -- "${SCRIPT_DIR}/.." &>/dev/null && pwd)/dnf_data/home/template/init/pvf"
DEFAULT_PART_SIZE=94371840
# 分卷后缀为两位数字
MAX_PARTS=100
# 包内文件时间
# 使用1，因为某些工具会把0当成没有时间
PVF_MTIME=1

# EXIT trap 在 main 返回后才执行, 临时目录需用全局变量
stage=""

export LC_ALL=C

err() {
    echo "pack-pvf: $*" >&2
}

compress_pvf() {
    local input=$1 out=$2
    local dir base
    local -a status

    dir=$(dirname -- "$input")
    base=$(basename -- "$input")

    # 固定属主、权限与时间, 保证重复打包结果不变, 并把成员命名为 Script.pvf
    tar -C "$dir" --dereference --sort=name \
        --owner=0 --group=0 --numeric-owner --mode=0644 \
        --mtime="@${PVF_MTIME}" --transform='s|.*|Script.pvf|' \
        -cf - -- "$base" | gzip -9 -n >"$out"
    status=("${PIPESTATUS[@]}")
    if [ "${status[0]}" -ne 0 ] || [ "${status[1]}" -ne 0 ]; then
        err "压缩 $input 失败, tar=${status[0]} gzip=${status[1]}"
        return 1
    fi

    if ! gzip -t "$out"; then
        err "压缩结果校验失败: $out"
        return 1
    fi
}

replace_outputs() {
    local stage=$1 out_dir=$2 f

    for f in "$out_dir/Script.tgz" "$out_dir"/Script.tgz.[0-9][0-9]; do
        [ -e "$f" ] || continue
        if ! rm -f -- "$f"; then
            err "删除旧文件失败: $f"
            return 1
        fi
    done

    for f in "$stage"/Script.tgz*; do
        [ -e "$f" ] || continue
        if ! mv -f -- "$f" "$out_dir/"; then
            err "移动 $f 到 $out_dir 失败"
            return 1
        fi
    done
}

main() {
    if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
        echo "用法: pack-pvf.sh <版本> [Script.pvf 路径]" >&2
        return 2
    fi

    local version=$1
    local root=${PVF_ROOT:-$DEFAULT_PVF_ROOT}
    local part_size=${PVF_PART_SIZE:-$DEFAULT_PART_SIZE}
    local input out_dir size parts f

    if ! dnf_version_name_valid "$version"; then
        err "版本名非法: '$version', $DNF_VERSION_NAME_RULE"
        return 1
    fi
    if [[ ! "$part_size" =~ ^[1-9][0-9]*$ ]]; then
        err "PVF_PART_SIZE 必须为正整数: '$part_size'"
        return 1
    fi

    out_dir="$root/$version"
    input=${2:-$out_dir/Script.pvf}
    if [ ! -f "$input" ]; then
        err "找不到 pvf 文件: $input"
        return 1
    fi

    if ! mkdir -p "$out_dir"; then
        err "无法创建输出目录: $out_dir"
        return 1
    fi
    # 临时目录与输出目录在同一文件系统, 移动时不需要再次复制
    if ! stage=$(mktemp -d "$out_dir/.pack.XXXXXX"); then
        err "无法在 $out_dir 内创建临时目录"
        return 1
    fi
    trap '[ -n "$stage" ] && rm -rf -- "$stage"' EXIT

    if ! compress_pvf "$input" "$stage/Script.tgz"; then
        return 1
    fi

    if ! size=$(stat -c %s -- "$stage/Script.tgz"); then
        err "读取压缩结果大小失败"
        return 1
    fi
    if [ "$size" -gt "$part_size" ]; then
        parts=$(((size + part_size - 1) / part_size))
        if [ "$parts" -gt "$MAX_PARTS" ]; then
            err "压缩后 $size 字节, 需要 $parts 个分卷, 超过上限 $MAX_PARTS, 请调大 PVF_PART_SIZE"
            return 1
        fi
        if ! split -b "$part_size" -d -a 2 -- "$stage/Script.tgz" "$stage/Script.tgz."; then
            err "分卷失败: $stage/Script.tgz"
            return 1
        fi
        if ! rm -f -- "$stage/Script.tgz"; then
            err "删除分卷前的压缩包失败"
            return 1
        fi
    fi

    if ! replace_outputs "$stage" "$out_dir"; then
        return 1
    fi

    echo "pack-pvf: $input -> $out_dir"
    for f in "$out_dir/Script.tgz" "$out_dir"/Script.tgz.[0-9][0-9]; do
        [ -e "$f" ] || continue
        printf '  %s  %s 字节\n' "${f##*/}" "$(stat -c %s -- "$f")"
    done
}

main "$@"
exit $?
