#!/usr/bin/env bash
# Fetch official ventoy_openwrt.xz plugin (dm-mod/dax per OpenWrt kernel)
# into $1 (runtime dir). Bundled in memdisk so users do not have to
# supply it; wim bootmgr/BCD remain user-supplied (Microsoft files).
set -euo pipefail
DEST=${1:?usage: fetch-ventoy-openwrt-plugin.sh <runtime-dir>}
VER=${VENTOY_OPENWRT_PLUGIN_VERSION:-v1.4}
SHA256=490241b5dc40e7e326e51d524c75706eae4db8bf7cfaed0618e63677deb2b223
mkdir -p "$DEST"
if [ -f "$DEST/ventoy_openwrt.xz" ] && \
   echo "$SHA256  $DEST/ventoy_openwrt.xz" | sha256sum -c - >/dev/null 2>&1; then
  echo "== ventoy_openwrt.xz plugin: reuse $DEST"
  exit 0
fi
echo "== ventoy_openwrt.xz plugin: download $VER"
curl -fL "https://github.com/ventoy/OpenWrtPlugin/releases/download/${VER}/ventoy_openwrt.xz" \
  -o "$DEST/ventoy_openwrt.xz.tmp"
echo "$SHA256  $DEST/ventoy_openwrt.xz.tmp" | sha256sum -c -
mv "$DEST/ventoy_openwrt.xz.tmp" "$DEST/ventoy_openwrt.xz"
