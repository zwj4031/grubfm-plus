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
else
  echo "== ventoy_openwrt.xz plugin: download $VER"
  curl -fL "https://github.com/ventoy/OpenWrtPlugin/releases/download/${VER}/ventoy_openwrt.xz" \
    -o "$DEST/ventoy_openwrt.xz.tmp"
  echo "$SHA256  $DEST/ventoy_openwrt.xz.tmp" | sha256sum -c -
  mv "$DEST/ventoy_openwrt.xz.tmp" "$DEST/ventoy_openwrt.xz"
fi
# Official squashfs preprocessing helper (last shipped in plugin v1.3;
# plain shell script, redistributable). Lets users convert
# combined-squashfs.img(.gz) for ventoy dm boot.
SQ_SHA256=ee982cbebeef99f9b02ea223bc30b553c32a7361793a235dda0b86e5050bc0dd
if ! { [ -f "$DEST/ventoy_openwrt_squashfs.sh" ] && \
       echo "$SQ_SHA256  $DEST/ventoy_openwrt_squashfs.sh" | sha256sum -c - >/dev/null 2>&1; }; then
  echo "== ventoy_openwrt_squashfs.sh: download v1.3"
  curl -fL "https://github.com/ventoy/OpenWrtPlugin/releases/download/v1.3/ventoy_openwrt_squashfs.sh" \
    -o "$DEST/ventoy_openwrt_squashfs.sh.tmp"
  echo "$SQ_SHA256  $DEST/ventoy_openwrt_squashfs.sh.tmp" | sha256sum -c -
  mv "$DEST/ventoy_openwrt_squashfs.sh.tmp" "$DEST/ventoy_openwrt_squashfs.sh"
fi
