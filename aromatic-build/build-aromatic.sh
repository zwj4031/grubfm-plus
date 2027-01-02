#!/usr/bin/env bash
# Build grubfm-aromatic full set: Aromatic05/grub modules + our boot/grubfm scripts.
# grubfm boot/arch/lang + grub-mkimage vendored in ../grubfm (from
# a1ive/grub2-filemanager; Aromatic's own mkimage needs libdevmapper).
set -euo pipefail
cd "$(dirname "$0")"
ROOT=..
# Single-line repo: grubfm scripts/arch/lang vendored in ../grubfm.
FM=$ROOT/grubfm
AGRUB=grub-aromatic/grub
MKIMAGE=$FM/grub/grub-mkimage
OUT=out
rm -rf build "$OUT"
mkdir -p build "$OUT"

# --- Ventoy runtime (/ventoy) -------------------------------------------
# Downloaded from official Ventoy release, extracted from ventoy.disk.img
# (the VTOYEFI partition image) and shipped in the package + ISOs, so the
# ventoy boot entry works without manual runtime hunting.
# Overrides: VENTOY_VERSION, VENTOY_RUNTIME_DIR (pre-extracted /ventoy dir).
VENTOY_VERSION=${VENTOY_VERSION:-1.1.19}
RUNTIME_DIR=${VENTOY_RUNTIME_DIR:-runtime/ventoy}
fetch_ventoy_runtime() {
  if [ -f "$RUNTIME_DIR/ventoy.cpio" ]; then
    echo "== ventoy runtime: reuse $RUNTIME_DIR"
    return
  fi
  if [ -f "$ROOT/ventoy-rt/runtime/ventoy/ventoy.cpio" ]; then
    echo "== ventoy runtime: reuse $ROOT/ventoy-rt/runtime/ventoy"
    mkdir -p "$(dirname "$RUNTIME_DIR")"
    cp -r "$ROOT/ventoy-rt/runtime/ventoy" "$RUNTIME_DIR"
    return
  fi
  echo "== ventoy runtime: download Ventoy $VENTOY_VERSION"
  local tmp=build/ventoy-dl
  mkdir -p "$tmp"
  local url="https://github.com/ventoy/Ventoy/releases/download/v${VENTOY_VERSION}/ventoy-${VENTOY_VERSION}-linux.tar.gz"
  if command -v curl >/dev/null; then
    curl -fL "$url" -o "$tmp/ventoy.tar.gz"
  else
    wget -O "$tmp/ventoy.tar.gz" "$url"
  fi
  tar xzf "$tmp/ventoy.tar.gz" -C "$tmp" \
    "./ventoy-${VENTOY_VERSION}/ventoy/ventoy.disk.img.xz"
  xz -dk "$tmp/ventoy-${VENTOY_VERSION}/ventoy/ventoy.disk.img.xz"
  mkdir -p "$(dirname "$RUNTIME_DIR")"
  mcopy -s -i "$tmp/ventoy-${VENTOY_VERSION}/ventoy/ventoy.disk.img" \
    ::/ventoy "$(dirname "$RUNTIME_DIR")/"
  rm -rf "$tmp"
  test -f "$RUNTIME_DIR/ventoy.cpio"
}
fetch_ventoy_runtime
# Official OpenWrt dm plugin bundled in runtime (no user supply).
../tools/fetch-ventoy-openwrt-plugin.sh "$RUNTIME_DIR"
# Patch ventoy hook for ordinary (non-Ventoy-layout) disks (see orig).
python3 ../tools/patch-ventoy-hook.py "$RUNTIME_DIR/ventoy.cpio"
# Remove the consumer's official-device check ("NOT a standard Ventoy
# device" exit): grubfm boots from ordinary partitions by design.
python3 ../tools/patch-ventoy-consumer.py "$RUNTIME_DIR"
# decompressed geom_ventoy ko for FreeBSD 14.x (OPNsense/pfSense): GRUB
# kfreebsd_module_elf on the .ko.xz in ventoy_unix.cpio is pathologically
# slow (xz re-decompress on every seek), ship it plain next to runtime.
if [ ! -f "$RUNTIME_DIR/geom_ventoy-14.ko" ] && [ -f "$RUNTIME_DIR/ventoy_unix.cpio" ]; then
  mkdir -p build/vunix
  # RUNTIME_DIR may be absolute (CI): resolve before cd
  case "$RUNTIME_DIR" in /*) VUNIX="$RUNTIME_DIR/ventoy_unix.cpio";; *) VUNIX="$PWD/$RUNTIME_DIR/ventoy_unix.cpio";; esac
  (cd build/vunix && cpio -idm --quiet < "$VUNIX" \
     'ventoy_unix/FreeBSD/geom_ventoy_ko/14.x/64/geom_ventoy.ko.xz' 2>/dev/null || true)
  ko=build/vunix/ventoy_unix/FreeBSD/geom_ventoy_ko/14.x/64/geom_ventoy.ko.xz
  if [ -f "$ko" ]; then xz -dc "$ko" > "$RUNTIME_DIR/geom_ventoy-14.ko"; fi
  rm -rf build/vunix
fi
# Ship the real runtime as out/ventoy too (Release ventoy.zip): unzip to
# the image partition root; boot entry prefers real-partition runtime.
mkdir -p "$OUT/ventoy"
cp -r "$RUNTIME_DIR"/. "$OUT/ventoy/"
cat > "$OUT/ventoy/README.txt" <<'EOF'
Ventoy runtime (official Ventoy 1.1.19, hook + consumer patched for ordinary disks)
is embedded in each grubfm binary's memdisk (/boot/ventoy) AND shipped
here as a real ventoy/ folder. Unzip ventoy.zip to the ROOT of the
partition holding your ISO/WIM/IMG so it becomes /ventoy/ventoy.cpio
etc. -- the ventoy boot entry prefers this real-partition runtime
(memdisk is only a fallback; EFI chainload from memdisk can fail with
"no server specified"). For Windows WIM/VHDX boot you still need
Microsoft boot plugins (bootmgr / BCD) in the same /ventoy folder,
same as official Ventoy.
EOF
test -f "$OUT/ventoy/ventoy.cpio"

# --- self-built ventoy.mod (grubfm vlnk patch, see build-ventoy-mod.sh) --
# Stock Aromatic ventoy.mod never emits hint.ventoy.0.vlnk=1 in the unix
# flow, so geom_ventoy rejects non-official disks (OPNsense mountroot
# error 19). Rebuild from source and override per platform below; if the
# rebuild fails (e.g. no aarch64 cross gcc), warn loudly and keep stock.
if [ -d ../aromatic-grub/grub-core/ventoy ]; then
  ./build-ventoy-mod.sh || echo "WARNING: ventoy.mod rebuild failed, stock modules will be used (OPNsense Legacy broken)"
fi
# Hard gate: i386-pc ventoy.mod must contain the Legacy BIOS (ipxe.krn)
# chain; stock/stale module would silently ship "requires EFI" on BIOS.
grep -a -q "ipxe.krn" ventoy-mods/i386-pc/ventoy.mod || { echo "ERROR: ventoy-mods/i386-pc/ventoy.mod lacks Legacy ipxe.krn chain"; exit 1; }
# fs modules: stock ntfs/affs/bfs/... skip grub_fs_register() under
# Secure Boot lockdown, hiding NTFS partitions. Rebuild patched ones
# (build-fs-mods.sh); fs-mods/ copies in the repo are the fallback and
# grub-aromatic/grub/<plat>/ stock copies are already replaced, since
# ntfs & co. are builtin (embedded by grub-mkimage).
if [ -d ../aromatic-grub/grub-core/fs ]; then
  ./build-fs-mods.sh || echo "WARNING: fs mods rebuild failed, using fs-mods/ copies from repo"
fi
# kernel.img: stock kernel still enters lockdown + registers the
# shim_lock verifier under Secure Boot (kern/efi/init.c), breaking
# PE/WIM chainload when booted without shim. Rebuild from vendored
# source (build-kernel.sh, includes a hard gate on grub_efi_init
# references) and replace the prebuilt kernel in every platform dir
# before grub-mkimage embeds it. No stock fallback: if this fails,
# the build fails, rather than silently shipping a lockdown kernel.
# Only EFI platforms: lockdown/shim registration is EFI-init only, and
# the self-built i386-pc kernel reboots on large loopback -m copies
# (SeaBIOS-verified 2027-01-02); pc/multiboot keep the stock kernel.
./build-kernel.sh i386-efi x86_64-efi arm64-efi
for p in i386-efi x86_64-efi arm64-efi; do
  cp "kernel-mods/$p/kernel.img" "grub-aromatic/grub/$p/kernel.img"
  echo "   kernel.img: self-built, no lockdown/shim verifier ($p)"
done
override_fs_mods() { # $1 platform, $2 dest dir
  if [ -d "fs-mods/$1" ]; then
    cp fs-mods/$1/*.mod "$2/" 2>/dev/null || true
    echo "   fs mods: lockdown-free ($1)"
  fi
}
override_ventoy_mod() { # $1 platform, $2 dest dir
  if [ -f "ventoy-mods/$1/ventoy.mod" ]; then
    cp "ventoy-mods/$1/ventoy.mod" "$2/"
    echo "   ventoy.mod: self-built ($1)"
  else
    echo "   WARNING: ventoy.mod stock ($1), vlnk patch missing"
  fi
}

# Boot tree: sync scripts/hooks from the vendored grubfm tree
# (../grubfm/boot, canonical copy; overlay below is Aromatic-only).
# Aromatic overlays: zh lang, marker, ventoy.cfg.
mkdir -p build/boot
cp -r "$FM/boot/grubfm" build/boot/
cp boot/grubfm/lang.sh boot/grubfm/vtoy-aromatic.marker build/boot/grubfm/
cp boot/grubfm/rules/ventoy.cfg build/boot/grubfm/rules/ 2>/dev/null || true
rm -rf build/boot/grubfm/x86_64-efi
# Embed Ventoy runtime into the memdisk at /boot/ventoy so the ventoy
# boot entry works without an external ventoy folder on any partition.
cp -r "$RUNTIME_DIR" build/boot/ventoy
# locale: grub .mo + fm translations (zh_CN), else zh.gmo not found noise
mkdir -p build/boot/grubfm/locale/fm
cp grub-aromatic/grub/locale/*.mo build/boot/grubfm/locale/ 2>/dev/null || cp $FM/grub/locale/*.mo build/boot/grubfm/locale/
for po in $FM/lang/*/fm.po; do d=$(basename $(dirname $po)); msgfmt $po -o build/boot/grubfm/locale/fm/$d.mo 2>/dev/null || true; done
cp $FM/lang/zh_CN/lang.sh build/boot/grubfm/


# Prune embedded Ventoy runtime per arch (see orig build.sh): drop mips64
# and other-arch cpio/consumer sets; common runtime files stay everywhere.
reset_ventoy() { # $1 = x64|ia32|aa64|x86
  rm -rf build/boot/ventoy
  cp -r "$RUNTIME_DIR" build/boot/ventoy
  local v=build/boot/ventoy
  rm -f $v/ventoy_mips64.cpio
  case "$1" in
    x64)
      rm -f $v/ventoy_arm64.cpio $v/ventoy_aa64.efi $v/udf_aa64.efi \
            $v/iso9660_aa64.efi $v/vtoyutil_aa64.efi $v/ventoy_ia32.efi \
            $v/udf_ia32.efi $v/iso9660_ia32.efi $v/vtoyutil_ia32.efi ;;
    ia32)
      rm -f $v/ventoy_arm64.cpio $v/ventoy_aa64.efi $v/udf_aa64.efi \
            $v/iso9660_aa64.efi $v/vtoyutil_aa64.efi $v/ventoy_x64.efi \
            $v/udf_x64.efi $v/iso9660_x64.efi $v/vtoyutil_x64.efi ;;
    aa64)
      rm -f $v/ventoy_x86.cpio $v/ventoy_x64.efi $v/udf_x64.efi \
            $v/iso9660_x64.efi $v/vtoyutil_x64.efi $v/ventoy_ia32.efi \
            $v/udf_ia32.efi $v/iso9660_ia32.efi $v/vtoyutil_ia32.efi \
            $v/vtoyjump32.exe $v/vtoyjump64.exe ;;
    x86)
      rm -f $v/ventoy_arm64.cpio $v/ventoy_aa64.efi $v/udf_aa64.efi \
            $v/iso9660_aa64.efi $v/vtoyutil_aa64.efi ;;
  esac
}

pack_memdisk() { # $1 = output xz path
  (cd build && find ./boot | cpio -o -H newc --quiet | xz -9 -e > "$1")
}

build_efi() { # $1 arch dir, $2 platform, $3 output efi
  local arch=$1 plat=$2 out=$3
  echo "== $plat"
  reset_ventoy "$arch"
  mkdir -p "build/boot/grubfm/$plat"
  for m in $(cat "$FM/arch/$arch/optional.lst") ventoy gcry_keccak gcry_hwfeatures pubkey; do
    cp "$AGRUB/$plat/$m.mod" "build/boot/grubfm/$plat/"
  done
  override_ventoy_mod "$plat" "build/boot/grubfm/$plat"
  override_fs_mods "$plat" "build/boot/grubfm/$plat"
  cp "$FM/arch/$arch"/*.xz build/boot/grubfm/
  pack_memdisk ../memdisk.xz.tmp
  mv memdisk.xz.tmp build/memdisk.xz
  rm -rf "build/boot/grubfm/$plat" build/boot/grubfm/*.xz
  # explorer/install/wimboot xz were only for memdisk; restore hook xz removed by glob
  cp $FM/boot/grubfm/batocera-hook.xz $FM/boot/grubfm/openwrt-hook.xz build/boot/grubfm/ 2>/dev/null || true
  local modules
  modules=$(cat "$FM/arch/$arch/builtin.lst" | tr " " "\n" | grep -vx part_apple | tr "\n" " ")
  "$MKIMAGE" -m ./build/memdisk.xz -d "$AGRUB/$plat" -p "(memdisk)/boot/grubfm" \
    -c config.cfg -o "$OUT/$out" -O "$plat" $modules
  rm build/memdisk.xz
}

build_efi x64  x86_64-efi grubfmx64.efi
build_efi ia32 i386-efi   grubfmia32.efi
build_efi aa64 arm64-efi  grubfmaa64.efi

echo "== i386-multiboot (elf)"
reset_ventoy x86
mkdir -p build/boot/grubfm/i386-multiboot
for m in $(cat "$FM/arch/multiboot/optional.lst") ventoy gcry_keccak gcry_hwfeatures pubkey; do
  cp "$AGRUB/i386-multiboot/$m.mod" build/boot/grubfm/i386-multiboot/
done
override_ventoy_mod i386-multiboot build/boot/grubfm/i386-multiboot
override_fs_mods i386-multiboot build/boot/grubfm/i386-multiboot
cp "$FM/arch/multiboot"/*.xz build/boot/grubfm/
cp "$FM/arch/multiboot/memdisk" "$FM/arch/multiboot/grub.exe" build/boot/grubfm/
# Raw (uncompressed) memdisk for the elf: Aromatic disk_pipeline
# loopback -m copies compressed bytes and xzio seek re-decompresses
# from the start on every file lookup, so an xz memdisk/fm.loop makes
# BIOS boot take minutes then reboot (SeaBIOS 2027-01-02).  EFI keeps
# xz (embedded memdisk path, SB-verified); pc/elf go raw.
(cd build && find ./boot | cpio -o -H newc --quiet > ./memdisk.cpio)
rm -rf build/boot/grubfm/i386-multiboot build/boot/grubfm/*.xz \
       build/boot/grubfm/memdisk build/boot/grubfm/grub.exe
cp $FM/boot/grubfm/batocera-hook.xz $FM/boot/grubfm/openwrt-hook.xz build/boot/grubfm/ 2>/dev/null || true
# Aromatic i386-multiboot lacks biosdisk/chain/ntldr/vbe: drop from builtin list
modules=$(cat "$FM/arch/multiboot/builtin.lst" | tr ' ' '\n' | grep -vx -e part_apple -e biosdisk -e chain -e ntldr -e vbe | tr '\n' ' ')
"$MKIMAGE" -m ./build/memdisk.cpio -d "$AGRUB/i386-multiboot" -p "(memdisk)/boot/grubfm" \
  -c config.cfg -o "$OUT/grubfm.elf" -O i386-multiboot $modules
rm build/memdisk.cpio

echo "== i386-pc (pc iso)"
reset_ventoy x86
# Aromatic ships no cdboot.img; reuse vendored cdboot.img (El Torito loader for core.img)
builtin=$(cat "$FM/arch/legacy/builtin.lst")
mkdir -p build/boot/grubfm/i386-pc
for m in $(cat "$FM/arch/legacy/insmod.lst") $(cat "$FM/arch/legacy/optional.lst") ventoy drivemap gcry_keccak gcry_hwfeatures pubkey; do
  cp "$AGRUB/i386-pc/$m.mod" build/boot/grubfm/i386-pc/
done
override_ventoy_mod i386-pc build/boot/grubfm/i386-pc
override_fs_mods i386-pc build/boot/grubfm/i386-pc
cp "$FM/arch/legacy/insmod.lst" build/boot/grubfm/
cp "$FM/arch/multiboot"/*.xz build/boot/grubfm/
cp "$FM/arch/multiboot/memdisk" "$FM/arch/multiboot/grub.exe" build/boot/grubfm/
(cd build && find ./boot | cpio -o -H newc --quiet > ./fm.loop)
rm -rf build/boot
"$MKIMAGE" -d "$AGRUB/i386-pc" -p "(memdisk)/boot/grubfm" \
  -c "$FM/arch/legacy/config.cfg" -o ./build/core.img -O i386-pc $builtin
cat "$FM/grub/i386-pc/cdboot.img" build/core.img > build/fmldr
rm build/core.img
touch build/ventoy.dat
xorriso -as mkisofs -l -R -hide-joliet boot.catalog -b fmldr -no-emul-boot \
  -allow-lowercase -boot-load-size 4 -boot-info-table -o "$OUT/grubfm_pc.iso" build
# fm.loop/fmldr kept for iso/multiarch BIOS side below

echo "== iso + multiarch iso (BIOS side = pc core + raw fm.loop)"
# Not the preloader+elf path: Aromatic i386-multiboot has no biosdisk,
# so the elf GUI shows NO DISK under Legacy BIOS and cannot boot PE
# from a disk.  Reuse the pc iso contents (fmldr+fm.loop still in
# build/ from the pc iso step above; do not delete them there).
touch build/ventoy.dat
xorriso -as mkisofs -l -R -hide-joliet boot.catalog -b fmldr -no-emul-boot \
  -allow-lowercase -boot-load-size 4 -boot-info-table -o "$OUT/grubfm.iso" build

efi_bytes=$(( $(stat -c%s "$OUT/grubfmx64.efi") + $(stat -c%s "$OUT/grubfmia32.efi") ))
efi_mb=$(( efi_bytes / 1048576 + 4 ))
dd if=/dev/zero of=build/efi.img bs=1M count=$efi_mb 2>/dev/null
mkfs.vfat build/efi.img >/dev/null
mmd -i build/efi.img ::EFI ::EFI/BOOT
mcopy -i build/efi.img "$OUT/grubfmx64.efi" ::EFI/BOOT/BOOTX64.EFI
mcopy -i build/efi.img "$OUT/grubfmia32.efi" ::EFI/BOOT/BOOTIA32.EFI
xorriso -as mkisofs -l -R -hide-joliet boot.catalog -b fmldr -no-emul-boot \
  -allow-lowercase -boot-load-size 4 -boot-info-table \
  -eltorito-alt-boot -e efi.img -no-emul-boot -o "$OUT/grubfm_multiarch.iso" build

rm -rf build
cp README-AROMATIC.md "$OUT/"
ls -lh "$OUT"
