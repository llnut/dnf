#!/usr/bin/env bash

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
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

# 生成含 Script.pvf 的压缩包
make_script_tgz() {
    local out=$1 dir
    dir=$(mktemp -d "$WORK/pvf-src.XXXXXX") || return 1
    head -c 40000 /dev/urandom >"$dir/Script.pvf" || return 1
    tar -C "$dir" -czf "$out" Script.pvf || return 1
    cp "$dir/Script.pvf" "$out.pvf" || return 1
}

make_sql_tgz() {
    local out=$1 tag=$2 dir
    dir=$(mktemp -d "$WORK/sql-src.XXXXXX") || return 1
    printf '%s\n' "$tag" >"$dir/d_taiwan.sql" || return 1
    tar -C "$dir" -czf "$out" d_taiwan.sql || return 1
}

sql_tag_of() {
    tar -xzOf "$1" d_taiwan.sql 2>/dev/null
}

pvf_matches() {
    local tgz=$1 expect=$2 out
    out=$(mktemp -d "$WORK/extract.XXXXXX") || { echo no; return; }
    if tar -xzf "$tgz" -C "$out" 2>/dev/null && cmp -s "$out/Script.pvf" "$expect"; then
        echo yes
    else
        echo no
    fi
}

fails() {
    if "$@" >/dev/null 2>&1; then echo no; else echo yes; fi
}

run_select() {
    bash "$SELECT" "$@" >/dev/null 2>&1
}

src="$WORK/src"
mkdir -p "$src/pvf/qf1031" "$src/pvf/cx1031" "$src/db/cx1031" "$src/pvf/qf1031-dc" "$src/db/qf1031-dc"
make_script_tgz "$src/pvf/qf1031/Script.tgz"
make_script_tgz "$WORK/cx.tgz"
split -b 15000 -d -a 2 "$WORK/cx.tgz" "$src/pvf/cx1031/Script.tgz."
make_script_tgz "$src/pvf/qf1031-dc/Script.tgz"
make_sql_tgz "$src/db/init_sql.tgz" default
make_sql_tgz "$src/db/cx1031/init_sql.tgz" cx
make_sql_tgz "$src/db/qf1031-dc/init_sql.tgz" dc

dest="$WORK/dest-qf"
run_select qf1031 "$src" "$dest"
chk "单个压缩包: 退出码" 0 "$?"
chk "单个压缩包: Script.tgz 与源文件相同" yes "$(cmp -s "$src/pvf/qf1031/Script.tgz" "$dest/Script.tgz" && echo yes || echo no)"
chk "无版本数据库目录时用默认模板" default "$(sql_tag_of "$dest/init_sql.tgz")"
chk "不残留临时文件" "" "$(find "$dest" -name '.*partial*' | head -1)"
chk "Script.tgz 权限为 644" 644 "$(stat -c %a "$dest/Script.tgz")"

part_count=$(find "$src/pvf/cx1031" -name 'Script.tgz.*' | wc -l)
chk "测试数据切分成多分卷" yes "$([ "$part_count" -ge 3 ] && echo yes || echo no)"
dest="$WORK/dest-cx"
run_select cx1031 "$src" "$dest"
chk "分卷: 退出码" 0 "$?"
chk "分卷: 拼接结果与原压缩包相同" yes "$(cmp -s "$WORK/cx.tgz" "$dest/Script.tgz" && echo yes || echo no)"
chk "分卷: 解出的 Script.pvf 与原文件相同" yes "$(pvf_matches "$dest/Script.tgz" "$WORK/cx.tgz.pvf")"
chk "存在版本数据库目录时用专用模板" cx "$(sql_tag_of "$dest/init_sql.tgz")"
chk "目标目录不出现分卷文件" "" "$(find "$dest" -name 'Script.tgz.*' | head -1)"

run_select qf1031 "$src" "$dest"
chk "覆盖旧文件: 退出码" 0 "$?"
chk "覆盖旧文件: Script.tgz 换成 qf 版本" yes "$(cmp -s "$src/pvf/qf1031/Script.tgz" "$dest/Script.tgz" && echo yes || echo no)"
chk "覆盖旧文件: init_sql.tgz 换成默认模板" default "$(sql_tag_of "$dest/init_sql.tgz")"

dest="$WORK/dest-dc"
run_select qf1031-dc "$src" "$dest"
chk "带横杠的版本: 退出码" 0 "$?"
chk "带横杠的版本: Script.tgz 取自自己的目录" yes "$(cmp -s "$src/pvf/qf1031-dc/Script.tgz" "$dest/Script.tgz" && echo yes || echo no)"
chk "带横杠的版本: 用自己的数据库模板" dc "$(sql_tag_of "$dest/init_sql.tgz")"

fail_case() {
    local name=$1 version=$2 case_src=$3
    local dest="$WORK/dest-fail-$RANDOM$RANDOM"
    run_select "$version" "$case_src" "$dest"
    local rc=$?
    chk "$name: 退出码非 0" yes "$([ "$rc" -ne 0 ] && echo yes || echo no)"
    chk "$name: 不写出 Script.tgz" no "$([ -e "$dest/Script.tgz" ] && echo yes || echo no)"
    chk "$name: 不残留临时文件" "" "$(find "$dest" -name '.*partial*' 2>/dev/null | head -1)"
}

clone_src() {
    local dir
    dir=$(mktemp -d "$WORK/case.XXXXXX") || return 1
    cp -a "$src/." "$dir/" || return 1
    printf '%s' "$dir"
}

case_src=$(clone_src)
cp -a "$case_src/pvf/qf1031" "$case_src/pvf/cx_1031"
fail_case "版本名含下划线" "cx_1031" "$case_src"

case_src=$(clone_src)
cp -a "$case_src/pvf/qf1031" "$case_src/pvf/cx1031-dev"
fail_case "版本名含保留段" "cx1031-dev" "$case_src"

fail_case "版本目录不存在" "dzds" "$src"

case_src=$(clone_src)
rm -f "$case_src/pvf/cx1031/Script.tgz.01"
fail_case "分卷不连续" cx1031 "$case_src"

case_src=$(clone_src)
rm -f "$case_src/pvf/cx1031/Script.tgz.00"
fail_case "缺少第一个分卷" cx1031 "$case_src"

case_src=$(clone_src)
last=$(find "$case_src/pvf/cx1031" -name 'Script.tgz.*' | sort | tail -1)
rm -f "$last"
fail_case "缺少最后一个分卷导致压缩包不完整" cx1031 "$case_src"

case_src=$(clone_src)
cp "$src/pvf/qf1031/Script.tgz" "$case_src/pvf/cx1031/Script.tgz"
fail_case "单个压缩包与分卷同时存在" cx1031 "$case_src"

case_src=$(clone_src)
rm -f "$case_src/pvf/qf1031/Script.tgz"
fail_case "版本目录为空" qf1031 "$case_src"

case_src=$(clone_src)
tar -C "$WORK" -czf "$case_src/pvf/qf1031/Script.tgz" cx.tgz
fail_case "压缩包内没有 Script.pvf" qf1031 "$case_src"

case_src=$(clone_src)
rm -f "$case_src/db/cx1031/init_sql.tgz"
fail_case "版本数据库目录存在但缺少 init_sql.tgz" cx1031 "$case_src"

case_src=$(clone_src)
rm -f "$case_src/db/init_sql.tgz"
fail_case "默认数据库模板缺失" qf1031 "$case_src"

case_src=$(clone_src)
printf 'not a gzip file' >"$case_src/db/init_sql.tgz"
fail_case "默认数据库模板损坏" qf1031 "$case_src"

chk "参数个数不对时退出码非 0" yes "$(fails bash "$SELECT" qf1031 "$src")"

echo "pass=$pass failed=$failed"
[ "$failed" -eq 0 ]
