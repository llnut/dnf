#!/usr/bin/env bash
# lib.sh 版本名校验与版本列表测试

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
# shellcheck source=build/version/lib.sh
if ! source "${SCRIPT_DIR}/lib.sh"; then
    echo "FAIL: 无法加载 lib.sh" >&2
    exit 1
fi

pass=0
failed=0

chk() {
    if [ "$2" = "$3" ]; then
        pass=$((pass + 1))
    else
        echo "FAIL: $1: 期望 '$2', 实际 '$3'" >&2
        failed=$((failed + 1))
    fi
}

valid_of() {
    if dnf_version_name_valid "$1"; then echo yes; else echo no; fi
}

chk "qf1031 合法" yes "$(valid_of qf1031)"
chk "dzds 合法" yes "$(valid_of dzds)"
chk "数字开头合法" yes "$(valid_of 70s2a1)"
chk "空字符串非法" no "$(valid_of '')"
chk "用横杠分段合法" yes "$(valid_of qf1031-dc)"
chk "多段合法" yes "$(valid_of qf1031-dc-2)"
chk "横杠开头非法" no "$(valid_of -qf1031)"
chk "横杠结尾非法" no "$(valid_of qf1031-)"
chk "连续横杠非法" no "$(valid_of qf1031--dc)"
chk "只有横杠非法" no "$(valid_of -)"
chk "含下划线非法" no "$(valid_of qf1031_dc)"
chk "含大写非法" no "$(valid_of QF1031)"
chk "含斜杠非法" no "$(valid_of 'qf/1031')"
chk "含点非法" no "$(valid_of '..')"
chk "含空格非法" no "$(valid_of 'qf 1031')"
chk "保留字 base 非法" no "$(valid_of base)"
chk "保留字 db 非法" no "$(valid_of db)"
chk "保留字 server 非法" no "$(valid_of server)"
chk "保留字 full 非法" no "$(valid_of full)"
chk "保留字 dev 非法" no "$(valid_of dev)"
chk "保留字 release 非法" no "$(valid_of release)"
chk "保留字 latest 非法" no "$(valid_of latest)"
chk "保留字在首段非法" no "$(valid_of server-qf1031)"
chk "保留字在末段非法" no "$(valid_of qf1031-dev)"
chk "保留字在中间段非法" no "$(valid_of qf1031-release-1)"
chk "段内包含保留字的版本名合法" yes "$(valid_of db69)"
chk "段内包含保留字的多段版本名合法" yes "$(valid_of qf1031-devx)"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

root="$WORK/pvf"
mkdir -p "$root/qf1031-dc" "$root/qf1031" "$root/cx1031" "$root/dzds" "$root/.pack.abc123"
: >"$root/README"
out=$(dnf_version_list_csv "$root")
chk "按名称排序输出, 忽略文件与隐藏目录: 退出码" 0 "$?"
chk "按名称排序输出, 忽略文件与隐藏目录: 内容" "cx1031,dzds,qf1031,qf1031-dc" "$out"

mkdir -p "$root/bad_name"
out=$(dnf_version_list_csv "$root" 2>/dev/null)
chk "存在非法版本目录时返回 2" 2 "$?"
chk "存在非法版本目录时不输出列表" "" "$out"

mkdir -p "$WORK/empty"
out=$(dnf_version_list_csv "$WORK/empty" 2>/dev/null)
chk "空目录返回 1" 1 "$?"

out=$(dnf_version_list_csv "$WORK/missing" 2>/dev/null)
chk "目录不存在返回 1" 1 "$?"

echo "pass=$pass failed=$failed"
[ "$failed" -eq 0 ]
