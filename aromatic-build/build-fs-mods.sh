#!/usr/bin/env bash
# Rebuild the lockdown-gated fs modules from ../aromatic-grub/grub-core/fs/*.c
# for all platforms shipped by build-aromatic.sh, without a full GRUB
# bootstrap (gnulib is missing in the Aromatic source drop).
#
# Why: stock Aromatic (GRUB 2.17 fork) enters grub_lockdown() when UEFI
# Secure Boot is on (kern/efi/init.c). The affs/afs/bfs/cbfs/hfs/jfs/
# minix*/nilfs2/ntfs/reiserfs/romfs/sfs/udf/ufs* GRUB_MOD_INITs then skip
# grub_fs_register(), grub_fs_probe() fails and every NTFS (etc.)
# partition is invisible in grubfm; only unconditional drivers (fat,
# exfat, ext2, xfs, btrfs, f2fs, iso9660...) still work. The patched
# sources register unconditionally, and kern/efi/init.c no longer calls
# grub_lockdown() at all (shim_lock verifier setup is kept). Rebuilt
# .mod files also work with a stock prebuilt kernel.img that still
# enters lockdown, which is how the shipped package is assembled.
#
# Usage: ./build-fs-mods.sh [platform ...]
# Output: fs-mods/<platform>/<mod>.mod
# build-aromatic.sh copies these over the stock modules; the copies in
# grub-aromatic/grub/<platform>/ are also replaced, because ntfs & co.
# are builtin (embedded by grub-mkimage), not just memdisk-optional.
set -euo pipefail
cd "$(dirname "$0")"
SRC=../aromatic-grub
OUT=fs-mods
WORK=build-fs-mods
mkdir -p "$OUT"

# module name -> source file (grub-core/Makefile.core.def)
MODS="affs:affs afs:afs bfs:bfs cbfs:cbfs hfs:hfs jfs:jfs minix:minix minix2:minix2 minix3:minix3 minix_be:minix_be minix2_be:minix2_be minix3_be:minix3_be nilfs2:nilfs2 ntfs:ntfs reiserfs:reiserfs romfs:romfs sfs:sfs udf:udf ufs1:ufs ufs1_be:ufs_be ufs2:ufs2"

build_one() { # $1 platform, $2 cpu, $3 machine-dir, $4 cc, $5 extra cflags, $6 sizeof ptr/long
  local plat=$1 cpu=$2 mach=$3 cc=$4 extra=$5 sz=$6
  echo "== fs mods $plat (cc=$cc)"
  local w=$WORK/$plat
  rm -rf "$w"; mkdir -p "$w/include/grub" "$OUT/$plat"
  ln -sfn "$(cd "$SRC/include/grub/$cpu" && pwd)" "$w/include/grub/cpu"
  ln -sfn "$(cd "$SRC/include/grub/$mach" && pwd)" "$w/include/grub/machine"
  # minimal config.h: only what target headers consult
  cat > "$w/config.h" <<EOF
#define PACKAGE "grub"
#define VERSION "2.17"
#define PACKAGE_STRING "GRUB 2.17"
#define PACKAGE_VERSION "2.17"
#define PACKAGE_NAME "GRUB"
#define GRUB_TARGET_CPU "$cpu"
#define GRUB_PLATFORM "${plat##*-}"
#define GRUB_TARGET_SIZEOF_VOID_P $sz
#define GRUB_TARGET_SIZEOF_LONG $sz
#define HAVE_ASM_USCORE 0
#define GCRYPT_NO_DEPRECATED 1
#define DISK_CACHE_STATS 0
#define BOOT_TIME_STATS 0
#define QUIET_BOOT 1
#define RE_ENABLE_I18N 1
#define _GNU_SOURCE 1
#define GRUB_STACK_PROTECTOR_INIT
EOF
  local machine_macro
  case "$plat" in
    i386-pc)        machine_macro="-DGRUB_MACHINE_PCBIOS=1 -DGRUB_MACHINE=I386_PC" ;;
    i386-multiboot) machine_macro="-DGRUB_MACHINE_MULTIBOOT=1 -DGRUB_MACHINE=I386_MULTIBOOT" ;;
    *-efi)          machine_macro="-DGRUB_MACHINE_EFI=1 -DGRUB_MACHINE=$(echo "$plat" | tr 'a-z-' 'A-Z_')" ;;
  esac
  # compiler builtin headers (stddef/stdbool); relocated cross-gcc
  # (dpkg-deb -x) reports the system path, fall back to searching near cc
  local cc_inc
  cc_inc=$($cc -print-file-name=include)
  if [ ! -f "$cc_inc/stdbool.h" ]; then
    local cc_bin; cc_bin=$(command -v ${cc%% *} || echo ${cc%% *})
    cc_inc=$(dirname "$(find "$(dirname "$cc_bin")/.." -name stdbool.h -path '*include*' 2>/dev/null | head -1)")
    # last resort: host gcc builtin headers (stddef/stdbool/stdarg are
    # driven by target predefined macros, arch-independent enough here)
    [ -f "$cc_inc/stdbool.h" ] || cc_inc=$(gcc -print-file-name=include)
  fi
  for pair in $MODS; do
    local mod=${pair%%:*} file=${pair##*:}
    local stock="grub-aromatic/grub/$plat/$mod.mod"
    [ -f "$stock" ] || { echo "   skip $mod (no stock)"; continue; }
    $cc -c -Os -ffreestanding -fno-stack-protector -fno-builtin \
      -fno-asynchronous-unwind-tables -fno-unwind-tables \
      -nostdinc -isystem "$cc_inc" \
      -Wall -Wno-unused-parameter -Wno-sign-compare \
      -Wno-strict-aliasing -fshort-wchar \
      $extra $machine_macro -DGRUB_FILE="\"fs/$file.c\"" \
      -I"$w" -I"$w/include" -I"$SRC/include" \
      "$SRC/grub-core/fs/$file.c" -o "$w/$mod.o"
    local ld_emul objcopy_bin ld_bin=ld
    case "$plat" in
      i386-*)   ld_emul=elf_i386;    objcopy_bin=objcopy ;;
      x86_64-*) ld_emul=elf_x86_64;  objcopy_bin=objcopy ;;
      arm64-*)  ld_emul=aarch64elf;  objcopy_bin=${AARCH64_OBJCOPY:-aarch64-linux-gnu-objcopy}; ld_bin=${AARCH64_LD:-aarch64-linux-gnu-ld} ;;
    esac
    "$ld_bin" -m "$ld_emul" -r "$w/$mod.o" -o "$w/$mod.mod"
    printf '%s\0' "$mod" > "$w/modname"
    objcopy --dump-section .moddeps="$w/moddeps" "$stock" 2>/dev/null || \
      $objcopy_bin --dump-section .moddeps="$w/moddeps" "$stock"
    $objcopy_bin --add-section .modname="$w/modname" \
                 --add-section .moddeps="$w/moddeps" \
                 "$w/$mod.mod" "$OUT/$plat/$mod.mod"
    echo "   -> $OUT/$plat/$mod.mod ($(stat -c%s "$OUT/$plat/$mod.mod") bytes, stock $(stat -c%s "$stock"))"
  done
}

plats=${*:-"i386-pc i386-multiboot i386-efi x86_64-efi arm64-efi"}
for p in $plats; do
  case "$p" in
    i386-pc)        build_one i386-pc        i386   i386/pc        "gcc -m32" "-m32 -march=i386 -fno-pic -fno-pie -mrtd -mregparm=3" 4 ;;
    i386-multiboot) build_one i386-multiboot i386   i386/multiboot "gcc -m32" "-m32 -march=i386 -fno-pic -fno-pie -mrtd -mregparm=3" 4 ;;
    i386-efi)       build_one i386-efi       i386   i386/efi       "gcc -m32" "-m32 -march=i386 -fno-pic -fno-pie" 4 ;;
    x86_64-efi)     build_one x86_64-efi     x86_64 x86_64/efi     "gcc -m64" "-m64 -mno-red-zone -mcmodel=large -fno-pic -fno-pie" 8 ;;
    arm64-efi)      build_one arm64-efi      arm64  arm64/efi      "${AARCH64_CC:-aarch64-linux-gnu-gcc}" "-mgeneral-regs-only -fno-pic -fno-pie -mcmodel=large" 8 ;;
    *) echo "unknown platform $p" >&2; exit 1 ;;
  esac
done
echo "done: $OUT"
