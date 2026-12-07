#!/usr/bin/env bash
# pack-pvf.sh 压缩与分卷测试, 并用 select-version.sh 验证能还原

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
PACK="${SCRIPT_DIR}/pack-pvf.sh"
SELECT="${SCRIPT_DIR}/select-version.sh"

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

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

root="$WORK/pvf"
mkdir -p "$root/cx1031" "$root/qf1031" "$WORK/db"
# 随机数据几乎无法压缩, 压缩后仍大于分卷大小
head -c 300000 /dev/urandom >"$root/cx1031/Script.pvf"
printf 'small pvf\n' >"$WORK/small.pvf"
printf 'sql\n' >"$WORK/d_taiwan.sql"
tar -C "$WORK" -czf "$WORK/db/init_sql.tgz" d_taiwan.sql

fails() {
    if "$@" >/dev/null 2>&1; then echo no; else echo yes; fi
}

run_pack() {
    PVF_ROOT="$root" PVF_PART_SIZE=100000 bash "$PACK" "$@" >/dev/null 2>&1
}

parts_of() {
    (cd "$1" && find . -maxdepth 1 -name 'Script.tgz*' -printf '%f\n' | sort | tr '\n' ' ')
}

run_pack cx1031
chk "分卷: 退出码" 0 "$?"
chk "分卷: 输出 4 个分卷且没有单个压缩包" "Script.tgz.00 Script.tgz.01 Script.tgz.02 Script.tgz.03 " "$(parts_of "$root/cx1031")"
chk "分卷: 每个分卷不超过最大分卷大小" yes "$(find "$root/cx1031" -name 'Script.tgz.*' -size +100000c | grep -q . && echo no || echo yes)"
chk "分卷: 原始 pvf 保留" yes "$([ -f "$root/cx1031/Script.pvf" ] && echo yes || echo no)"
chk "分卷: 不残留临时目录" "" "$(find "$root/cx1031" -name '.pack.*' | head -1)"

mkdir -p "$WORK/src"
ln -s "$root" "$WORK/src/pvf"
ln -s "$WORK/db" "$WORK/src/db"
bash "$SELECT" cx1031 "$WORK/src" "$WORK/dest" >/dev/null 2>&1
chk "还原: 退出码" 0 "$?"
mkdir -p "$WORK/extract"
tar -xzf "$WORK/dest/Script.tgz" -C "$WORK/extract" 2>/dev/null
chk "还原: Script.pvf 与原文件相同" yes "$(cmp -s "$WORK/extract/Script.pvf" "$root/cx1031/Script.pvf" && echo yes || echo no)"
chk "包内文件只有 Script.pvf" "Script.pvf" "$(tar -tzf "$WORK/dest/Script.tgz" | tr '\n' ' ' | sed 's/ $//')"
chk "包内owner为 root" "0/0" "$(tar -tvzf "$WORK/dest/Script.tgz" --numeric-owner | awk '{print $2}')"
chk "包内文件权限为 644" "-rw-r--r--" "$(tar -tvzf "$WORK/dest/Script.tgz" | awk '{print $1}')"
chk "包内文件时间固定" "1970-01-01 00:00:01" "$(TZ=UTC tar -tvzf "$WORK/dest/Script.tgz" --full-time | awk '{print $4, $5}')"

sum1=$(cat "$root/cx1031"/Script.tgz.* | sha256sum)
run_pack cx1031
chk "重复打包: 退出码" 0 "$?"
sum2=$(cat "$root/cx1031"/Script.tgz.* | sha256sum)
chk "重复打包: 字节不变" "$sum1" "$sum2"
touch -d '2026-01-02 03:04:05' "$root/cx1031/Script.pvf"
run_pack cx1031
chk "修改 pvf 时间后重新打包: 字节不变" "$sum1" "$(cat "$root/cx1031"/Script.tgz.* | sha256sum)"

run_pack qf1031 "$WORK/small.pvf"
chk "小文件: 退出码" 0 "$?"
chk "小文件: 只输出单个压缩包" "Script.tgz " "$(parts_of "$root/qf1031")"
chk "小文件: 包内文件为 Script.pvf" "Script.pvf" "$(tar -tzf "$root/qf1031/Script.tgz")"

cp "$WORK/small.pvf" "$WORK/cx-small.pvf"
run_pack cx1031 "$WORK/cx-small.pvf"
chk "分卷换单包: 旧分卷被清除" "Script.tgz " "$(parts_of "$root/cx1031")"
run_pack cx1031
chk "单包换分卷: 旧单包被清除" "Script.tgz.00 Script.tgz.01 Script.tgz.02 Script.tgz.03 " "$(parts_of "$root/cx1031")"
chk "分卷超过 100 个时退出码非 0" yes "$(fails env PVF_ROOT="$root" PVF_PART_SIZE=2000 bash "$PACK" cx1031)"
chk "分卷超过 100 个时保留已有输出" "Script.tgz.00 Script.tgz.01 Script.tgz.02 Script.tgz.03 " "$(parts_of "$root/cx1031")"
chk "分卷超过 100 个时不残留临时目录" "" "$(find "$root/cx1031" -name '.pack.*' | head -1)"

# 输入文件存在, 失败只能来自名称校验
chk "版本名含下划线时退出码非 0" yes "$(fails run_pack cx_1031 "$WORK/small.pvf")"
chk "版本名含保留段时退出码非 0" yes "$(fails run_pack cx1031-dev "$WORK/small.pvf")"
chk "版本名非法时不创建输出目录" no "$([ -e "$root/cx_1031" ] || [ -e "$root/cx1031-dev" ] && echo yes || echo no)"
chk "默认输入不存在时退出码非 0" yes "$(fails run_pack dzds)"
chk "默认输入不存在时不创建输出" "" "$(parts_of "$root/dzds" 2>/dev/null)"
chk "指定输入不存在时退出码非 0" yes "$(fails run_pack qf1031 "$WORK/missing.pvf")"
chk "失败时保留已有输出" "Script.tgz " "$(parts_of "$root/qf1031")"
chk "分卷大小非法时退出码非 0" yes "$(fails env PVF_ROOT="$root" PVF_PART_SIZE=abc bash "$PACK" qf1031 "$WORK/small.pvf")"

echo "pass=$pass failed=$failed"
[ "$failed" -eq 0 ]
