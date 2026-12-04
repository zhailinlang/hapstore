#!/bin/zsh
#
# 构建未签名 HAP。
#
# 本项目不再提供签名版：签名用的是调试 Profile，只对 Profile 里白名单 UDID 的设备生效，
# 其他设备一律装不上（用户反馈「下载了签名版装不了」就是这个原因）。
# 现在只产出 unsigned 包，用户拿自己的证书重签后安装。
#
# 环境变量 JAVA_HOME / DEVECO_SDK_HOME / HVIGORW 都可覆盖，默认指向 DevEco Studio 内置版本。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/app"

: "${JAVA_HOME:=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home}"
: "${DEVECO_SDK_HOME:=/Applications/DevEco-Studio.app/Contents/sdk}"
: "${HVIGORW:=/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw}"

export JAVA_HOME DEVECO_SDK_HOME
export PATH="$JAVA_HOME/bin:$PATH"

cd "$APP_DIR"

# 用无签名 profile 构建：build-profile.json5 是签名配置（含明文口令，不进 git），
# 只在需要本地自测装机时才用。发版一律走无签名这份。
cp "$APP_DIR/build-profile.nosign.json5" "$APP_DIR/build-profile.json5"

# macOS 的 com.apple.provenance 扩展属性会让 restool 删不掉 build/ 里的中间产物
# （报 Failed to delete ... Operation not permitted）。删扩展属性，删不掉就算了，
# 真正要命的是上一次的 build/ 残留 —— 那部分下面会先整个清掉。
if xattr -r -d com.apple.provenance "$APP_DIR" 2>/dev/null; then
  :
else
  echo "提示：部分文件的 com.apple.provenance 属性无法清除，若构建报 delete 失败请执行 rm -rf app/entry/build app/.hvigor"
fi

# hvigor 缓存残留旧绝对路径 / 上次失败的中间产物，都会让构建莫名其妙失败
rm -rf "$APP_DIR/entry/build" "$APP_DIR/.hvigor"

"$HVIGORW" assembleHap --mode module -p product=default --no-daemon

# 产物校验：必须是 unsigned（签名版已不再提供）
HAP="$(find "$APP_DIR/entry/build" -name 'entry-default-unsigned.hap' | head -1)"
if [[ -z "$HAP" ]]; then
  echo "未找到未签名产物 entry-default-unsigned.hap" >&2
  exit 1
fi

human() { du -h "$1" | cut -f1 | tr -d ' '; }
echo "构建成功："
echo "  unsigned: $HAP（$(human "$HAP")）"

