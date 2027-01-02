#!/usr/bin/env bash
# Rebuild kernel.img from ../aromatic-grub/grub-core/kern et al. for all
# platforms shipped by build-aromatic.sh, without a full GRUB bootstrap
# (gnulib/autotools are missing in the Aromatic source drop; gnulib is
# only needed for host utilities, not for the freestanding kernel).
#
# Why: the prebuilt stock kernel.img in grub-aromatic/grub/<platform>/
# still runs, in grub_efi_init() (kern/efi/init.c), when UEFI Secure
# Boot is on:
#     grub_lockdown(); grub_shim_lock_verifier_setup();
# Lockdown hides non-FAT filesystems, and the shim_lock verifier fails
# every verified read with 'shim protocol not found' when booted
# directly without shim in the chain, breaking PE/WIM chainload under
# Secure Boot. The vendored kern/efi/init.c removes both calls; this
# script makes that patch actually reach the shipped binaries.
# grub_lockdown/grub_shim_lock_verifier_setup stay defined (modules
# reference grub_is_lockdown & co.); only the init-time registration
# is gone. A hard gate below fails the build if grub_efi_init again
# references either function, so a stock kernel can never silently
# ship. There is deliberately NO fallback to the stock kernel.img.
#
# Source lists mirror grub-core/Makefile.core.def (kernel) with the
# platform groups from gentpl.py of Aromatic05/grub @ 7ae48ce (the
# commit the stock modules were built from, GRUB 2.17). symlist.c is
# generated with the vendored gensymlist.sh over the same
# KERNEL_HEADER_FILES list as grub-core/Makefile.am.
#
# Usage: ./build-kernel.sh [platform ...]
#   platforms: i386-pc i386-multiboot i386-efi x86_64-efi arm64-efi
# Output: kernel-mods/<platform>/kernel.img
# build-aromatic.sh copies these over grub-aromatic/grub/<platform>/
# before grub-mkimage embeds the kernel.
set -euo pipefail
cd "$(dirname "$0")"
SRC=$(cd ../aromatic-grub && pwd)
OUT=kernel-mods
WORK=build-kernel
mkdir -p "$OUT"

# common + noemu (Makefile.core.def kernel)
COMMON_SRCS="kern/buffer.c kern/command.c kern/corecmd.c kern/device.c
kern/disk.c kern/dl.c kern/env.c kern/err.c kern/file.c io/fileview.c
io/disk_pipeline.c io/disk_overlay.c io/disk_source.c lib/crc.c
kern/memfile.c kern/fs.c kern/writefs.c kern/bind.c kern/list.c
kern/main.c kern/misc.c kern/parser.c kern/partition.c
kern/rescue_parser.c kern/rescue_reader.c kern/term.c kern/verifiers.c
kern/compiler-rt.c kern/mm.c kern/time.c kern/generic/millisleep.c
kern/grubfm_alias.c"
# efi group
EFI_SRCS="disk/efi/efidisk.c kern/efi/efi.c kern/efi/debug.c
kern/efi/init.c kern/efi/mm.c term/efi/console.c kern/acpi.c
kern/efi/acpi.c kern/efi/sb.c kern/lockdown.c"

# KERNEL_HEADER_FILES base list (grub-core/Makefile.am, non-conditional
# part + compiler-rt.h from the non-emu branch), relative to include/
BASE_HEADERS="grub/cache.h grub/command.h grub/device.h grub/disk.h
grub/disk_pipeline.h grub/lib/crc.h grub/dl.h grub/efi/sb.h grub/env.h
grub/env_private.h grub/err.h grub/file.h grub/fileview.h grub/fs.h
grub/writefs.h grub/tls.h grub/http.h grub/bind.h grub/i18n.h
grub/kernel.h grub/list.h grub/lockdown.h grub/misc.h grub/memfile.h
grub/compiler-rt.h grub/mm.h grub/parser.h grub/partition.h
grub/key_protector.h grub/stack_protector.h grub/term.h grub/time.h
grub/verify.h grub/mm_private.h grub/net.h grub/memory.h"

build_one() { # $1 platform, $2 cpu, $3 machine-dir, $4 cc, $5 extra cflags, $6 sizeof ptr/long, $7 platform srcs, $8 platform headers
  local plat=$1 cpu=$2 mach=$3 cc=$4 extra=$5 sz=$6 plat_srcs=$7 plat_headers=$8
  echo "== kernel.img $plat (cc=$cc)"
  local w=$WORK/$plat wabs=$PWD/$WORK/$plat
  rm -rf "$w"; mkdir -p "$w/include/grub" "$w/grub-core" "$w/obj" "$OUT/$plat"
  ln -sfn "$(cd "$SRC/include/grub/$cpu" && pwd)" "$w/include/grub/cpu"
  ln -sfn "$(cd "$SRC/include/grub/$mach" && pwd)" "$w/include/grub/machine"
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
#define BSS_START_SYMBOL __bss_start
#define END_SYMBOL _end
EOF
  echo '/* grubfm kernel build: nothing needed from config-util.h */' > "$w/config-util.h"
  local machine_macro
  case "$plat" in
    i386-pc)        machine_macro="-DGRUB_MACHINE_PCBIOS=1 -DGRUB_MACHINE=I386_PC" ;;
    i386-multiboot) machine_macro="-DGRUB_MACHINE_MULTIBOOT=1 -DGRUB_MACHINE=I386_MULTIBOOT" ;;
    *-efi)          machine_macro="-DGRUB_MACHINE_EFI=1 -DGRUB_MACHINE=$(echo "$plat" | tr 'a-z-' 'A-Z_')" ;;
  esac
  local cc_inc
  cc_inc=$($cc -print-file-name=include)
  if [ ! -f "$cc_inc/stdbool.h" ]; then
    local cc_bin; cc_bin=$(command -v ${cc%% *} || echo ${cc%% *})
    cc_inc=$(dirname "$(find "$(dirname "$cc_bin")/.." -name stdbool.h -path '*include*' 2>/dev/null | head -1)")
    [ -f "$cc_inc/stdbool.h" ] || cc_inc=$(gcc -print-file-name=include)
  fi
  local cflags="-Os -std=gnu99 -fno-common -ffreestanding -fno-stack-protector
    -fno-builtin -fno-asynchronous-unwind-tables -fno-unwind-tables
    -nostdinc -isystem $cc_inc -Wall -Wno-unused-parameter
    -Wno-sign-compare -Wno-strict-aliasing -DGRUB_KERNEL=1 $extra $machine_macro
    -I$w -I$w/include -I$SRC/include"
  local objs="" s o
  # startup.S first in $plat_srcs: i386-pc .code16 code needs 16-bit relocs
  for s in $plat_srcs $COMMON_SRCS; do
    o="$w/obj/$(echo "$s" | tr / _).o"
    local asmflag=""; case "$s" in *.S) asmflag=-DASM_FILE=1 ;; esac
    $cc -c $cflags $asmflag -DGRUB_FILE="\"$s\"" "$SRC/grub-core/$s" -o "$o"
    objs="$objs $o"
  done
  local headers="" h
  for h in $BASE_HEADERS $plat_headers; do headers="$headers $h"; done
  {
    echo "#include <config.h>"
    for h in $headers; do echo "#include <$h>"; done
  } > "$w/grub-core/symlist.h"
  $cc -E $cflags -DGRUB_SYMBOL_GENERATOR=1 "$w/grub-core/symlist.h" > "$w/symlist.p"
  (cd "$w/grub-core" && cat "$wabs/symlist.p" | sh "$SRC/grub-core/gensymlist.sh" \
     config.h $headers > symlist.c)
  $cc -c $cflags -DGRUB_FILE='"symlist.c"' "$w/grub-core/symlist.c" -o "$w/obj/symlist.o"
  objs="$objs $w/obj/symlist.o"

  local ld_emul strip_bin objdump_bin ld_bin=ld
  case "$plat" in
    i386-*)   ld_emul=elf_i386;    strip_bin=strip; objdump_bin=objdump ;;
    x86_64-*) ld_emul=elf_x86_64;  strip_bin=strip; objdump_bin=objdump ;;
    arm64-*)  ld_emul=aarch64elf;  strip_bin=${AARCH64_STRIP:-aarch64-linux-gnu-strip}
              objdump_bin=${AARCH64_OBJDUMP:-aarch64-linux-gnu-objdump}
              ld_bin=${AARCH64_LD:-aarch64-linux-gnu-ld} ;;
  esac
  case "$plat" in
    *-efi)
      "$ld_bin" -m "$ld_emul" -r $objs -o "$OUT/$plat/kernel.img"
      local stripflags="--strip-unneeded -K start -R .note -R .comment -R .note.gnu.gold-version"
      [ "$plat" = arm64-efi ] && stripflags="$stripflags -R .eh_frame"
      "$strip_bin" $stripflags "$OUT/$plat/kernel.img"
      local refs
      refs=$("$objdump_bin" -dr "$OUT/$plat/kernel.img" --disassemble=grub_efi_init \
             | grep -E 'grub_lockdown|grub_shim_lock_verifier_setup|grub_efi_get_secureboot' || true)
      if [ -n "$refs" ]; then
        echo "ERROR: $plat grub_efi_init still references lockdown/shim verifier:" >&2
        echo "$refs" >&2
        exit 1
      fi
      echo "   gate ok: grub_efi_init has no lockdown/shim-verifier reference ($plat)"
      ;;
    i386-pc)
      "$ld_bin" -m "$ld_emul" -N -T "$SRC/conf/i386-pc-kernel.lds" \
        --defsym=_grub_text_base=0x9000 $objs -o "$OUT/$plat/kernel.img"
      "$strip_bin" "$OUT/$plat/kernel.img"
      ;;
    i386-multiboot)
      "$ld_bin" -m "$ld_emul" -N -Ttext=0x9000 \
        $objs -o "$OUT/$plat/kernel.img"
      "$strip_bin" "$OUT/$plat/kernel.img"
      ;;
  esac
  local stock="grub-aromatic/grub/$plat/kernel.img"
  echo "   -> $OUT/$plat/kernel.img ($(stat -c%s "$OUT/$plat/kernel.img") bytes, stock $(stat -c%s "$stock"))"
}

X86_NOSSE="-mno-mmx -mno-sse -mno-sse2 -mno-sse3 -mno-3dnow -Wa,-mx86-used-note=no"
EFI_X86_HEADERS="grub/machine/kernel.h grub/efi/efi.h grub/efi/disk.h grub/i386/tsc.h grub/acpi.h grub/pci.h grub/i386/pmtimer.h"

plats=${*:-"i386-pc i386-multiboot i386-efi x86_64-efi arm64-efi"}
for p in $plats; do
  case "$p" in
    i386-pc)
      build_one i386-pc i386 i386/pc "gcc -m32" \
        "-m32 -march=i386 -fno-pic -fno-pie -mrtd -mregparm=3 $X86_NOSSE" 4 \
        "kern/i386/pc/startup.S kern/i386/dl.c kern/i386/tsc.c kern/i386/tsc_pit.c kern/i386/pc/init.c kern/i386/pc/mmap.c term/i386/pc/console.c" \
        "grub/machine/kernel.h grub/machine/pxe.h grub/machine/int.h grub/i386/tsc.h" ;;
    i386-multiboot)
      build_one i386-multiboot i386 i386/multiboot "gcc -m32" \
        "-m32 -march=i386 -fno-pic -fno-pie -mrtd -mregparm=3 $X86_NOSSE" 4 \
        "kern/i386/coreboot/startup.S kern/i386/dl.c kern/i386/tsc.c kern/i386/tsc_pit.c kern/i386/coreboot/init.c term/i386/pc/vga_text.c kern/i386/pc/acpi.c kern/acpi.c kern/i386/multiboot_mmap.c" \
        "grub/machine/kernel.h grub/i386/tsc.h grub/acpi.h grub/i386/multiboot_info.h" ;;
    i386-efi)
      build_one i386-efi i386 i386/efi "gcc -m32" \
        "-m32 -march=i386 -fno-pic -fno-pie -fshort-wchar $X86_NOSSE" 4 \
        "kern/i386/efi/startup.S $EFI_SRCS kern/i386/dl.c kern/i386/tsc.c kern/i386/tsc_pit.c kern/i386/efi/tsc.c kern/i386/tsc_pmtimer.c kern/i386/efi/init.c bus/pci.c" \
        "$EFI_X86_HEADERS" ;;
    x86_64-efi)
      build_one x86_64-efi x86_64 x86_64/efi "gcc -m64" \
        "-m64 -mno-red-zone -mcmodel=large -fno-pic -fno-pie -fshort-wchar $X86_NOSSE" 8 \
        "kern/x86_64/efi/startup.S $EFI_SRCS kern/x86_64/dl.c kern/i386/tsc.c kern/i386/tsc_pit.c kern/i386/efi/tsc.c kern/i386/tsc_pmtimer.c kern/i386/efi/init.c bus/pci.c" \
        "$EFI_X86_HEADERS" ;;
    arm64-efi)
      build_one arm64-efi arm64 arm64/efi "${AARCH64_CC:-aarch64-linux-gnu-gcc}" \
        "-mgeneral-regs-only -fno-pic -fno-pie -mcmodel=large -fshort-wchar" 8 \
        "kern/arm64/efi/startup.S $EFI_SRCS kern/arm64/cache.c kern/arm64/cache_flush.S kern/arm64/dl.c kern/arm64/dl_helper.c kern/arm64/efi/init.c kern/efi/fdt.c" \
        "grub/efi/efi.h grub/efi/disk.h grub/acpi.h" ;;
    *) echo "unknown platform $p" >&2; exit 1 ;;
  esac
done
echo "done: $OUT"
