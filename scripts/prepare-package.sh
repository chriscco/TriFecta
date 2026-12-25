#!/usr/bin/env bash
set -euo pipefail

app="$1/Build/Products/Release/Squirrel.app"
contents="$app/Contents"
mkdir -p package "$1/installer-scripts"
cp scripts/preinstall scripts/postinstall "$1/installer-scripts/"
ditto settings/dist/TriFectaSettings.app "$contents/MacOS/TriFectaSettings.app"
if [ -d settings/dist/TriFectaPet.app ]; then
    ditto settings/dist/TriFectaPet.app "$contents/MacOS/TriFectaPet.app"
fi
if [ -f THIRD_PARTY_NOTICES.md ]; then
    cp THIRD_PARTY_NOTICES.md "$contents/Resources/THIRD_PARTY_NOTICES.md"
fi
# Xcode 列出基础方案；八股文语言模型不在仓库中，需由 plum 下载到 plum/output。
model_dir="plum/output"
for file in grammar.yaml zh-hant-t-essay-bgc.gram zh-hant-t-essay-bgw.gram; do
    if [ ! -f "$model_dir/$file" ]; then
        echo "Missing language model file: $model_dir/$file" >&2
        echo "Run 'make octagram-data' or './action-build.sh package' before packaging." >&2
        exit 1
    fi
done
ditto "$model_dir" "$contents/SharedSupport"
codesign --force --sign - --entitlements resources/Squirrel.entitlements "$app"
