#!/bin/bash
# libdnf_hooks_server.so 测试

SCRIPT_PATH=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
LIB="${SCRIPT_PATH}/libdnf_hooks_server.so"

ELF_MAGIC="7f454c46"
ELFCLASS32="01"
ELFDATA2LSB="01"
ET_DYN="0300"
EM_386="0300"
GLIBC_MAX="2.17"

pass=0
failed=0

chk() {
    local desc=$1 expected=$2 actual=$3
    if [ "$expected" = "$actual" ]; then
        pass=$((pass + 1))
    else
        printf "FAIL %s: expected '%s', got '%s'\n" "$desc" "$expected" "$actual"
        failed=$((failed + 1))
    fi
}

# 用法: read_hex <偏移> <字节数>
read_hex() {
    od -An -tx1 -v -j "$1" -N "$2" "$LIB" | tr -d ' \n'
}

if [ ! -f "$LIB" ]; then
    echo "FAIL libdnf_hooks_server.so 不存在: $LIB"
    exit 1
fi

chk "ELF 魔数" "$ELF_MAGIC" "$(read_hex 0 4)"
chk "32 位 ELF" "$ELFCLASS32" "$(read_hex 4 1)"
chk "小端字节序" "$ELFDATA2LSB" "$(read_hex 5 1)"
chk "共享库类型" "$ET_DYN" "$(read_hex 16 2)"
chk "i386 架构" "$EM_386" "$(read_hex 18 2)"

# 符号版本名以字符串形式存在 .dynstr 中
glibc_needed=$(grep -ao 'GLIBC_[0-9][0-9.]*' "$LIB" | sed 's/^GLIBC_//' | sort -uV | tail -n1)
if [ -z "$glibc_needed" ]; then
    chk "glibc 符号版本" "found" "none"
else
    glibc_top=$(printf '%s\n%s\n' "$glibc_needed" "$GLIBC_MAX" | sort -V | tail -n1)
    chk "依赖的 glibc 版本不高于 $GLIBC_MAX" "$GLIBC_MAX" \
        "$([ "$glibc_top" = "$GLIBC_MAX" ] && echo "$GLIBC_MAX" || echo "$glibc_needed")"
fi

echo "pass=$pass failed=$failed"
[ "$failed" -eq 0 ]
