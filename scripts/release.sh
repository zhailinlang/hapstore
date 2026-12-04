#!/bin/zsh
#
# 发版：构建未签名 HAP → 刷新 manifest 的 app 段 → 打 tag。
#
# 本项目只发未签名版。签名需要用调试 Profile，而调试 Profile 只对白名单里
# 登记过 UDID 的设备生效 —— 别人下载签名版一律装不上（用户真实反馈过）。
# 所以签名版不再发布，用户拿自己的证书重签后安装。
#
# HAP 的构建只在本机做，GitHub 那边只负责存 Release 资产和每天刷新快照。
#
# 用法：
#   ./scripts/release.sh                 # 只在本机准备好：构建 + 写 manifest + 打本地 tag
#   ./scripts/release.sh --push          # 额外 push 分支与 tag，并用 gh 建 Release
#
# --push 需要：gh 已登录（gh auth status），且当前分支干净。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT/out"
DO_PUSH=0
NOTES="${NOTES:-}"

for a in "$@"; do
  case "$a" in
    --push) DO_PUSH=1 ;;
    --notes=*) NOTES="${a#--notes=}" ;;
    *) echo "未知参数：$a" >&2; exit 1 ;;
  esac
done

APP_JSON5="$ROOT/app/AppScope/app.json5"
VERSION="$(python3 -c "
import re,sys
s=open('$APP_JSON5',encoding='utf-8').read()
print(re.search(r'\"versionName\"\s*:\s*\"([^\"]+)\"', s).group(1))
")"
CODE="$(python3 -c "
import re,sys
s=open('$APP_JSON5',encoding='utf-8').read()
print(re.search(r'\"versionCode\"\s*:\s*(\d+)', s).group(1))
")"
TAG="v$VERSION"

echo "准备发布 $TAG（versionCode $CODE）"

# 1) 内置快照是不是最新的：data/apps.json 与 rawfile 不一致就提醒（不阻断，
#    因为 Actions 每天会刷新远端快照，内置快照只是离线兜底）
if [[ -f "$ROOT/data/apps.json" ]]; then
  if ! cmp -s "$ROOT/data/apps.json" "$ROOT/app/entry/src/main/resources/rawfile/apps.json"; then
    echo "提示：内置快照与 data/apps.json 不一致，如需带上最新快照请先跑 ./scripts/sync-rawfile.sh"
  fi
fi

# 2) 构建
"$ROOT/scripts/build.sh"

# 3) 产物归档到 out/：只归档未签名版（签名版已不再发布）
mkdir -p "$OUT_DIR"
UNSIGNED_SRC="$(find "$ROOT/app/entry/build" -name 'entry-default-unsigned.hap' | head -1)"
[[ -z "$UNSIGNED_SRC" ]] && { echo "未找到未签名产物 entry-default-unsigned.hap" >&2; exit 1; }

UNSIGNED_OUT="$OUT_DIR/HapStore-$TAG-unsigned.hap"
cp "$UNSIGNED_SRC" "$UNSIGNED_OUT"
echo "未签名版已归档：$UNSIGNED_OUT"
echo "  sha256: $(shasum -a 256 "$UNSIGNED_OUT" | cut -d' ' -f1)"

UPLOADS=("$UNSIGNED_OUT")

# 4) 刷新 manifest 的 app 段（downloadUrl 指向未签名版）
# 注意：zsh 不会自动拆分不带引号的参数展开，可选参数必须拼成数组再展开，
# 否则 "--asset /path" 会被当成一个 argv 元素传进去。
: "${PYTHON:=python3}"
MANIFEST_ARGS=(--set-app-version "$VERSION" --asset "$UNSIGNED_OUT")
MANIFEST_ARGS+=(--notes "${NOTES:-HapStore $TAG}")
"$PYTHON" "$ROOT/sync/manifest.py" "${MANIFEST_ARGS[@]}"

# 5) 提交并打 tag
cd "$ROOT"
git add app/AppScope/app.json5 data/manifest.json
if git diff --cached --quiet; then
  echo "没有需要提交的版本改动"
else
  git commit -m "release: $TAG"
fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "tag $TAG 已存在，跳过创建"
else
  git tag -a "$TAG" -m "HapStore $TAG"
  echo "已打 tag：$TAG"
fi

# Release 页面正文。没传 --notes 就用默认文案。
if [[ -z "$NOTES" ]]; then
  NOTES="HapStore $TAG

**HapStore-$TAG-unsigned.hap** —— 未签名版，需自行签名后安装。

鸿蒙要求 HAP 必须签名才能安装，而签名用的调试 Profile 只对白名单内登记过
UDID 的设备生效，所以本项目不提供签名版。请用自己的证书重签：

\`\`\`bash
# 1) 把 unsigned 包解包重签，或直接用 DevEco Studio 打开工程构建
# 2) 装机
hdc install HapStore-$TAG-unsigned-signed.hap
\`\`\`

在 DevEco Studio 里配置好自动签名后，直接编译运行即可，无需手动重签。"
fi

if [[ $DO_PUSH -eq 0 ]]; then
  cat <<TIP

本机准备完毕。确认无误后执行：

  git push origin HEAD && git push origin $TAG
  gh release create $TAG "${UPLOADS[@]}" --title "HapStore $TAG" --notes "$NOTES"
  gh release upload snapshot-latest "$ROOT/data/apps.json" --clobber   # 可选：顺手刷新快照资产

或者直接跑：./scripts/release.sh --push
TIP
  exit 0
fi

# 6) 推送 + 建 Release
command -v gh >/dev/null || { echo "未安装 gh（brew install gh）" >&2; exit 1; }
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git push origin "HEAD:$BRANCH"
git push origin "$TAG"

# 滚动 tag 必须标 pre-release，否则会抢走 /releases/latest
gh release view snapshot-latest >/dev/null 2>&1 \
  || gh release create snapshot-latest --prerelease --title "快照（滚动更新）" \
       --notes "由 GitHub Actions 每 12 小时刷新，请勿手动下载此处的旧文件。"

if [[ -f "$ROOT/data/apps.json" ]]; then
  gh release upload snapshot-latest "$ROOT/data/apps.json" "$ROOT/data/manifest.json" --clobber
fi

gh release create "$TAG" "${UPLOADS[@]}" --title "HapStore $TAG" --notes "$NOTES"
# 注意用两档替换：BSD sed（macOS）不支持 +? 这类懒惰量词
REPO_SLUG="$(git remote get-url origin 2>/dev/null | sed -E 's#^.*github\.com[:/]##; s#\.git$##')"
echo "发布完成：$TAG"
if [[ -n "$REPO_SLUG" ]]; then
  echo "  https://github.com/$REPO_SLUG/releases/tag/$TAG"
fi
