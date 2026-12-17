#!/bin/bash
# init-data.sh 数据初始化幂等性测试脚本

SCRIPT_PATH=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
HOOK="${SCRIPT_PATH}/init-data.sh"
LIB_PATH=$(cd -- "${SCRIPT_PATH}/../../../../home/template/init/lib" &>/dev/null && pwd)
# shellcheck source=../../../../home/template/init/lib/common.sh
source "${LIB_PATH}/common.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# 配置模板
tpl_path="$WORK/template/neople"
mkdir -p "$tpl_path/game/cfg"
cat >"$tpl_path/game/cfg/test.cfg" <<'EOF'
game_pwd=__GAME_PASSWORD__
dec_pwd=__DEC_GAME_PWD__
grp_name=__SERVER_GROUP_NAME__
grp_db=__SERVER_GROUP_DB__
grp=__SERVER_GROUP__
auction_port=__AUCTION_TCP_PORT__
db_port=__MAIN_DB_PROXY_PORT__
coserver_port=__COSERVER_UDP_PORT__
statics_port=__STATICS_UDP_PORT__
EOF
printf 'tbl_grp=__SERVER_GROUP__\ntbl_port=__STATICS_UDP_PORT__\n' >"$tpl_path/game/test.tbl"
echo junk >"$tpl_path/game/old.log"
echo junk >"$tpl_path/game/old.pid"
echo junk >"$tpl_path/game/core.999"

dd if=/dev/zero of="$tpl_path/game/bigbin.so" bs=1024 count=1100 2>/dev/null
dd if=/dev/zero of="$tpl_path/game/old-big.log" bs=1024 count=1100 2>/dev/null

printf 'grp=__SERVER_GROUP__\n' >"$tpl_path/game/cfg/big.cfg"
dd if=/dev/zero bs=1024 count=1200 2>/dev/null | tr '\0' x >>"$tpl_path/game/cfg/big.cfg"

printf 'x' >"$tpl_path/game/small.dib"

dd if=/dev/zero of="$tpl_path/game/libtss_sdk.so.1.0.394" bs=1024 count=8 2>/dev/null

mkdir -p "$tpl_path/point" "$tpl_path/auction"
: >"$tpl_path/point/iteminfo.dat"
printf 'itemdata' >"$tpl_path/auction/iteminfo.dat"

mkdir -p "$tpl_path/game/channel_info"
printf 'chinfo' >"$tpl_path/game/channel_info/channel_info.etc"

# 创建 dbmw 目录
mkdir -p "$tpl_path/dbmw_guild/cfg" "$tpl_path/dbmw_mnt/cfg" "$tpl_path/dbmw_stat/cfg"

# secagent / svcid xml: 验证 xml 标记替换与 svcid 端口更新
mkdir -p "$tpl_path/secsvr/zergsvr/cfg"
printf '<config>\n\t<gamesvr_channel_num_>__SECAGENT_CHANNEL_NUM__</gamesvr_channel_num_>\n</config>\n' \
    >"$tpl_path/secsvr/zergsvr/cfg/secagent_config.xml"
# 非self: (31,570001) 与 self: (30,570011), 只更新 self
printf '<svcid_config>\n\t<service_info_>\n\t\t<svr_type_> 31 </svr_type_>\n\t\t<svr_id_> 570001 </svr_id_>\n\t\t<svr_port_> 9000 </svr_port_>\n\t</service_info_>\n\t<service_info_>\n\t\t<svr_type_> 30 </svr_type_>\n\t\t<svr_id_> 570011 </svr_id_>\n\t\t<svr_port_> 9000 </svr_port_>\n\t</service_info_>\n</svcid_config>\n' \
    >"$tpl_path/secsvr/zergsvr/cfg/svcid.xml"

# 版本文件 + dp 目录
data_path="$WORK/data"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
echo pubkey >"$data_path/publickey.pem"

# df_dbmw_r
dbmw_bin="$WORK/df_dbmw_r"
echo dbmwbin >"$dbmw_bin"

# 文件初始化模板
tinit="$WORK/tinit"
mkdir -p "$tinit/run" "$tinit/monitor_ip" "$tinit/scheduler"
echo libhook >"$tinit/libhook.so"
echo gamebin >"$tinit/df_game_r"
mkdir -p "$WORK/pvfsrc"
echo pvf >"$WORK/pvfsrc/Script.pvf"
tar -czf "$tinit/Script.tgz" -C "$WORK/pvfsrc" Script.pvf
echo fridajs >"$tinit/frida.js"
echo getip >"$tinit/monitor_ip/get_public_ip.sh"
echo startgate >"$tinit/run/start_gate.sh"
echo userscript >"$tinit/scheduler/user-script.sh"

dest_path="$WORK/neople"

run_hook() {
    DNF_LIB_PATH="$LIB_PATH" \
        TEMPLATE_NEOPLE_PATH="$tpl_path" \
        NEOPLE_PATH="$dest_path" \
        DATA_PATH="$data_path" \
        TEMPLATE_INIT_PATH="$tinit" \
        DBMW_BIN_FILE="$dbmw_bin" \
        DNF_DB_GAME_PASSWORD=gamepwd \
        DEC_GAME_PWD=decpwd \
        SERVER_GROUP_NAME=siroco \
        SERVER_GROUP_DB=dnf3db \
        SERVER_GROUP=3 \
        AUCTION_TCP_PORT=30803 \
        MAIN_DB_PROXY_PORT=3307 \
        COSERVER_UDP_PORT=30703 \
        STATICS_UDP_PORT=30503 \
        SECAGENT_CHANNEL_NUM=12 \
        ZERGSVR_SELF_TYPE=30 \
        ZERGSVR_SELF_ID=570011 \
        ZERGSVR_PORT=9500 \
        bash "$HOOK"
}

failed=0
pass=0
chk() {
    if [ "$2" = "$3" ]; then
        pass=$((pass + 1))
    else
        printf "FAIL %-40s expected=[%s] got=[%s]\n" "$1" "$2" "$3"
        failed=1
    fi
}
exists() { [ -e "$1" ] && echo yes || echo no; }

expected_cfg=$'game_pwd=gamepwd\ndec_pwd=decpwd\ngrp_name=siroco\ngrp_db=dnf3db\ngrp=3\nauction_port=30803\ndb_port=3307\ncoserver_port=30703\nstatics_port=30503'

# 首次运行
run_hook >/dev/null 2>&1
chk "首次退出码" 0 "$?"
chk "cfg 占位符替换" "$expected_cfg" "$(cat "$dest_path/game/cfg/test.cfg")"
chk "tbl SERVER_GROUP 替换" "tbl_grp=3" "$(grep tbl_grp "$dest_path/game/test.tbl")"
chk "tbl 端口标记替换" "tbl_port=30503" "$(grep tbl_port "$dest_path/game/test.tbl")"
chk "清理 .log" no "$(exists "$dest_path/game/old.log")"
chk "清理 .pid" no "$(exists "$dest_path/game/old.pid")"
chk "清理 core.*" no "$(exists "$dest_path/game/core.999")"
chk "清理大日志文件软链接" no "$(exists "$dest_path/game/old-big.log")"
chk "Script.pvf 软链接存在" yes "$(exists "$dest_path/game/Script.pvf")"
chk "Script.pvf 软链接指向 /data/Script.pvf" "$data_path/Script.pvf" "$(readlink "$dest_path/game/Script.pvf")"
chk "df_game_r 软链接存在" yes "$(exists "$dest_path/game/df_game_r")"
chk "df_game_r 软链接指向 /data/df_game_r" "$data_path/df_game_r" "$(readlink "$dest_path/game/df_game_r")"
chk "libtss_sdk.so.1.0.394 使用软链接" yes "$([ -L "$dest_path/game/libtss_sdk.so.1.0.394" ] && echo yes || echo no)"
chk "libtss_sdk.so.1.0.394 软链接指向 template 中的源文件" "$tpl_path/game/libtss_sdk.so.1.0.394" "$(readlink "$dest_path/game/libtss_sdk.so.1.0.394")"
chk "libantisvrimport.so 软链存在" yes "$(exists "$dest_path/game/libantisvrimport.so")"
chk "libantisvrimport.so 指向 libtss_sdk.so.1.0.394" "libtss_sdk.so.1.0.394" "$(readlink "$dest_path/game/libantisvrimport.so")"
chk "libantisvrimport.so 可按文件解析" yes "$([ -f "$dest_path/game/libantisvrimport.so" ] && echo yes || echo no)"
chk "复制 publickey.pem" yes "$(exists "$dest_path/game/publickey.pem")"
chk "创建 game/history 目录" yes "$([ -d "$dest_path/game/history" ] && echo yes || echo no)"
chk "大文件使用 /home/template 软链接" "$tpl_path/game/bigbin.so" "$(readlink "$dest_path/game/bigbin.so")"
chk "大文件为软链接" yes "$([ -L "$dest_path/game/bigbin.so" ] && echo yes || echo no)"
chk "cfg 小文件不使用软链接" no "$([ -L "$dest_path/game/cfg/test.cfg" ] && echo yes || echo no)"
chk "大配置不使用软链接" no "$([ -L "$dest_path/game/cfg/big.cfg" ] && echo yes || echo no)"
chk "大配置文件替换正常" "grp=3" "$(grep '^grp=' "$dest_path/game/cfg/big.cfg")"
chk "小只读文件使用软链接 .dib" yes "$([ -L "$dest_path/game/small.dib" ] && echo yes || echo no)"
chk "iteminfo.dat 复制到 point" no "$([ -L "$dest_path/point/iteminfo.dat" ] && echo yes || echo no)"
chk "iteminfo.dat 复制到 auction" no "$([ -L "$dest_path/auction/iteminfo.dat" ] && echo yes || echo no)"
chk "channel_info.etc 复制到 game" no "$([ -L "$dest_path/game/channel_info/channel_info.etc" ] && echo yes || echo no)"
chk "dbmw_guild 软链接存在" yes "$(exists "$dest_path/dbmw_guild/df_dbmw_r")"
chk "dbmw_mnt 软链接存在" yes "$(exists "$dest_path/dbmw_mnt/df_dbmw_r")"
chk "dbmw_stat 软链接存在" yes "$(exists "$dest_path/dbmw_stat/df_dbmw_r")"
chk "df_dbmw_r 软链正确" "$dbmw_bin" "$(readlink "$dest_path/dbmw_guild/df_dbmw_r")"
chk "df_dbmw_r 可读" "dbmwbin" "$(cat "$dest_path/dbmw_guild/df_dbmw_r")"

chk "生成 privatekey.pem" yes "$(exists "$data_path/privatekey.pem")"
chk "默认保留用户自定义的 publickey.pem" "pubkey" "$(cat "$data_path/publickey.pem")"
chk "复制 libhook.so 到 dp" yes "$(exists "$data_path/dp/libhook.so")"
chk "更新 frida.js" "fridajs" "$(cat "$data_path/frida.js" 2>/dev/null)"
chk "复制 get_public_ip.sh" yes "$(exists "$data_path/monitor_ip/get_public_ip.sh")"
chk "更新 run/start_gate.sh" "startgate" "$(cat "$data_path/run/start_gate.sh" 2>/dev/null)"
chk "更新 scheduler/user-script.sh" "userscript" "$(cat "$data_path/scheduler/user-script.sh" 2>/dev/null)"

# xml 标记替换与 svcid 更新
secagent_dest="$dest_path/secsvr/zergsvr/cfg/secagent_config.xml"
svcid_dest="$dest_path/secsvr/zergsvr/cfg/svcid.xml"
chk "secagent 频道数替换" "12" "$(sed -n 's:.*<gamesvr_channel_num_>\([0-9]*\)</gamesvr_channel_num_>.*:\1:p' "$secagent_dest")"
chk "svcid self(30/570011) 端口更新为 9500" "9500" "$(svcid_lookup_port "$svcid_dest" 30 570011)"
chk "svcid 非 self(31/570001) 端口保持不变 9000" "9000" "$(svcid_lookup_port "$svcid_dest" 31 570001)"

fp1_cfg=$(cat "$dest_path/game/cfg/test.cfg")
fp1_list=$(find "$dest_path/game" -maxdepth 1 -mindepth 1 -printf '%f\n' | sort)

# 第二次运行验证幂等
run_hook >/dev/null 2>&1
chk "二次运行退出码" 0 "$?"
chk "二次运行 cfg 内容不变" "$fp1_cfg" "$(cat "$dest_path/game/cfg/test.cfg")"
chk "二次运行 game 文件列表不变" "$fp1_list" "$(find "$dest_path/game" -maxdepth 1 -mindepth 1 -printf '%f\n' | sort)"
chk "二次运行 cfg 内容正确" "$expected_cfg" "$(cat "$dest_path/game/cfg/test.cfg")"
chk "二次初始化 Script.pvf 时，软链接仍指向 /data/Script.pvf" "$data_path/Script.pvf" "$(readlink "$dest_path/game/Script.pvf")"

# PUBKEY_OVERWRITE=true: 重新生成私钥且公钥是软链接时需要先备份再创建新公钥
data_path="$WORK/data-pubsym"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
printf 'EXTPUBKEY\n' >"$data_path/ext_pub.pem"
ln -s "$data_path/ext_pub.pem" "$data_path/publickey.pem"
dest_path="$WORK/neople-pubsym"
PUBKEY_OVERWRITE=true run_hook >/dev/null 2>&1
chk "pubsym: 退出码 0" 0 "$?"
chk "pubsym: 生成私钥" "yes" "$([ -f "$data_path/privatekey.pem" ] && [ ! -L "$data_path/privatekey.pem" ] && echo yes || echo no)"
chk "pubsym: 生成公钥" "yes" "$([ -f "$data_path/publickey.pem" ] && [ ! -L "$data_path/publickey.pem" ] && echo yes || echo no)"
chk "pubsym: 旧公钥软链接已备份" 1 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"
chk "pubsym: 旧公钥软链接源文件不变" "EXTPUBKEY" "$(cat "$data_path/ext_pub.pem")"
pubsym_pm=$(openssl rsa -in "$data_path/privatekey.pem" -noout -modulus 2>/dev/null)
pubsym_um=$(openssl rsa -pubin -in "$data_path/publickey.pem" -noout -modulus 2>/dev/null)
chk "pubsym: 公钥与私钥配对" "yes" "$([ -n "$pubsym_pm" ] && [ "$pubsym_pm" = "$pubsym_um" ] && echo yes || echo no)"

# PUBKEY_OVERWRITE=true: 私钥为真实文件, 公钥为有效软链接，但公私钥不匹配时，备份软链接并重新生成公钥
data_path="$WORK/data-pubmm"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
openssl genrsa -out "$data_path/privatekey.pem" 2048 2>/dev/null
openssl genrsa -out "$data_path/other_priv.pem" 2048 2>/dev/null
openssl rsa -in "$data_path/other_priv.pem" -pubout -out "$data_path/other_pub.pem" 2>/dev/null
ln -s "$data_path/other_pub.pem" "$data_path/publickey.pem"
dest_path="$WORK/neople-pubmm"
PUBKEY_OVERWRITE=true run_hook >/dev/null 2>&1
chk "pubmm: 退出码 0" 0 "$?"
chk "pubmm: 重新创建公钥" "yes" "$([ -f "$data_path/publickey.pem" ] && [ ! -L "$data_path/publickey.pem" ] && echo yes || echo no)"
chk "pubmm: 旧公钥软链接已备份" 1 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"
pubmm_bp=$(openssl rsa -in "$data_path/other_priv.pem" -noout -modulus 2>/dev/null)
pubmm_bm=$(openssl rsa -pubin -in "$data_path/other_pub.pem" -noout -modulus 2>/dev/null)
chk "pubmm: 软链接指向的源文件不变" "yes" "$([ "$pubmm_bp" = "$pubmm_bm" ] && echo yes || echo no)"
pubmm_pm=$(openssl rsa -in "$data_path/privatekey.pem" -noout -modulus 2>/dev/null)
pubmm_um=$(openssl rsa -pubin -in "$data_path/publickey.pem" -noout -modulus 2>/dev/null)
chk "pubmm: 新建的公钥与私钥配对" "yes" "$([ "$pubmm_pm" = "$pubmm_um" ] && echo yes || echo no)"

# 私钥与公钥都是真实文件且匹配: 保持不变
data_path="$WORK/data-pubmatch"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
openssl genrsa -out "$data_path/privatekey.pem" 2048 2>/dev/null
openssl rsa -in "$data_path/privatekey.pem" -pubout -out "$data_path/publickey.pem" 2>/dev/null
pubmatch_before=$(md5sum "$data_path/publickey.pem" | cut -d' ' -f1)
dest_path="$WORK/neople-pubmatch"
run_hook >/dev/null 2>&1
chk "pubmatch: 密钥对匹配则保持不变" "$pubmatch_before" "$(md5sum "$data_path/publickey.pem" | cut -d' ' -f1)"
chk "pubmatch: 密钥对匹配则不产生备份文件" 0 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"

# 默认不覆盖: 公私钥不匹配时保留用户自定义公钥, 仅打印告警
data_path="$WORK/data-pubkeep"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
openssl genrsa -out "$data_path/gw_priv.pem" 2048 2>/dev/null
openssl rsa -in "$data_path/gw_priv.pem" -pubout -out "$data_path/publickey.pem" 2>/dev/null
pubkeep_before=$(md5sum "$data_path/publickey.pem" | cut -d' ' -f1)
dest_path="$WORK/neople-pubkeep"
pubkeep_out=$(run_hook 2>&1)
chk "pubkeep: 退出码 0" 0 "$?"
chk "pubkeep: 公钥保持不变" "$pubkeep_before" "$(md5sum "$data_path/publickey.pem" | cut -d' ' -f1)"
chk "pubkeep: 不产生备份文件" 0 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"
chk "pubkeep: 打印公私钥不匹配告警" yes "$(printf '%s' "$pubkeep_out" | grep -q 'publickey.pem does not match privatekey.pem' && echo yes || echo no)"
chk "pubkeep: 用户公钥复制到 game" "$pubkeep_before" "$(md5sum "$dest_path/game/publickey.pem" | cut -d' ' -f1)"

# 默认不覆盖: 公钥为软链接且不匹配时同样保留
data_path="$WORK/data-pubkeepsym"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
openssl genrsa -out "$data_path/gw_priv.pem" 2048 2>/dev/null
openssl rsa -in "$data_path/gw_priv.pem" -pubout -out "$data_path/gw_pub.pem" 2>/dev/null
ln -s "$data_path/gw_pub.pem" "$data_path/publickey.pem"
dest_path="$WORK/neople-pubkeepsym"
run_hook >/dev/null 2>&1
chk "pubkeepsym: 退出码 0" 0 "$?"
chk "pubkeepsym: 软链接公钥保持不变" "$data_path/gw_pub.pem" "$(readlink "$data_path/publickey.pem")"
chk "pubkeepsym: 不产生备份文件" 0 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"

# 默认不覆盖: 公钥软链接无效时, 备份软链接后重新生成
data_path="$WORK/data-pubbroken"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
ln -s "$data_path/no_such_pub.pem" "$data_path/publickey.pem"
dest_path="$WORK/neople-pubbroken"
run_hook >/dev/null 2>&1
chk "pubbroken: 退出码 0" 0 "$?"
chk "pubbroken: 重新生成的公钥为普通文件" yes "$([ -f "$data_path/publickey.pem" ] && [ ! -L "$data_path/publickey.pem" ] && echo yes || echo no)"
chk "pubbroken: 旧软链接已备份" 1 "$(find "$data_path" -name 'publickey.pem.*.bak' | wc -l)"
pubbroken_pm=$(openssl rsa -in "$data_path/privatekey.pem" -noout -modulus 2>/dev/null)
pubbroken_um=$(openssl rsa -pubin -in "$data_path/publickey.pem" -noout -modulus 2>/dev/null)
chk "pubbroken: 生成的公钥与私钥匹配" "yes" "$([ -n "$pubbroken_pm" ] && [ "$pubbroken_pm" = "$pubbroken_um" ] && echo yes || echo no)"

# 默认不覆盖: 公钥缺失时仍自动从私钥生成
data_path="$WORK/data-pubgen"
mkdir -p "$data_path/dp"
echo pvf >"$data_path/Script.pvf"
echo gamebin >"$data_path/df_game_r"
dest_path="$WORK/neople-pubgen"
run_hook >/dev/null 2>&1
chk "pubgen: 退出码 0" 0 "$?"
chk "pubgen: 公钥缺失时仍生成" yes "$([ -f "$data_path/publickey.pem" ] && echo yes || echo no)"
pubgen_pm=$(openssl rsa -in "$data_path/privatekey.pem" -noout -modulus 2>/dev/null)
pubgen_um=$(openssl rsa -pubin -in "$data_path/publickey.pem" -noout -modulus 2>/dev/null)
chk "pubgen: 生成的公钥与私钥匹配" "yes" "$([ -n "$pubgen_pm" ] && [ "$pubgen_pm" = "$pubgen_um" ] && echo yes || echo no)"

sha_of() { sha256sum "$1" | cut -d' ' -f1; }
bak_count() { find "$(dirname "$1")" -maxdepth 1 -name "$(basename "$1").*.bak" | wc -l; }
game_ref="$WORK/data-sync/.game-template"
data_path="$WORK/data-sync"
dest_path="$WORK/neople-sync"
mkdir -p "$data_path/dp"
echo gamebin >"$data_path/df_game_r"
echo pvf >"$data_path/Script.pvf"

# 首次运行
out=$(run_hook 2>&1)
chk "sync: 退出码 0" 0 "$?"
chk "sync: df_game_r 与模板一致" "$(sha_of "$tinit/df_game_r")" "$(sha_of "$game_ref/df_game_r")"
chk "sync: df_game_r 软链接指向 /data" "$data_path/df_game_r" "$(readlink "$dest_path/game/df_game_r")"

# 升级
echo gamebin-v2 >"$tinit/df_game_r"
out=$(run_hook 2>&1)
chk "sync 升级: df_game_r 换成新版本" "gamebin-v2" "$(cat "$data_path/df_game_r")"
chk "sync 升级: df_game_r 不备份" 0 "$(bak_count "$data_path/df_game_r")"
chk "sync 升级: df_game_r 更新" "gamebin-v2" "$(cat "$game_ref/df_game_r")"
chk "sync 升级: df_game_r 可执行" yes "$([ -x "$data_path/df_game_r" ] && echo yes || echo no)"

# 用户修改过的文件保留
echo custom-game >"$data_path/df_game_r"
out=$(run_hook 2>&1)
chk "sync 自定义: df_game_r 保留" "custom-game" "$(cat "$data_path/df_game_r")"
chk "sync 自定义: 提示保留" yes "$(grep -q "keep customized df_game_r" <<<"$out" && echo yes || echo no)"

# 自定义后镜像再次升级: 先备份用户的文件再换成新模板
echo gamebin-v3 >"$tinit/df_game_r"
out=$(run_hook 2>&1)
chk "sync 自定义后升级: df_game_r 换成新版本" "gamebin-v3" "$(cat "$data_path/df_game_r")"
chk "sync 自定义后升级: df_game_r 备份" 1 "$(bak_count "$data_path/df_game_r")"
echo gamebin >"$tinit/df_game_r"

data_path="$WORK/data-noref"
dest_path="$WORK/neople-noref"
mkdir -p "$data_path/dp"
echo old-gamebin >"$data_path/df_game_r"
echo old-pvf >"$data_path/Script.pvf"
out=$(run_hook 2>&1)
chk "noref: df_game_r 换成模板" "gamebin" "$(cat "$data_path/df_game_r")"
chk "noref: df_game_r 旧文件已备份" "old-gamebin" "$(cat "$data_path"/df_game_r.*.bak 2>/dev/null)"
chk "noref: Script.pvf 保持不变" "old-pvf" "$(cat "$data_path/Script.pvf")"
chk "noref: Script.pvf 不备份" 0 "$(bak_count "$data_path/Script.pvf")"
chk "noref: Script.pvf 不创建模板" no "$(exists "$data_path/.game-template/Script.pvf")"

# 首次部署: 持久目录中没有文件时从模板复制
data_path="$WORK/data-fresh"
dest_path="$WORK/neople-fresh"
mkdir -p "$data_path"
out=$(run_hook 2>&1)
chk "fresh: df_game_r 从模板复制" "gamebin" "$(cat "$data_path/df_game_r")"
chk "fresh: Script.pvf 从压缩包解压" "pvf" "$(cat "$data_path/Script.pvf")"

echo "pass=$pass failed=$failed"
[ "$failed" -eq 0 ]
