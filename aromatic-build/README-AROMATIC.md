# grubfm-aromatic v5

Aromatic05/grub (GRUB 2.17 fork, ventoy command + extras/grubfm + WriteFS + Lua)
modules + grub2-filemanager boot scripts. Original a1ive grubfm v15 is a
separate package; this is the new-engine build.

## Contents

- `grubfmx64.efi` / `grubfmia32.efi` / `grubfmaa64.efi` - UEFI builds
- `grubfm.elf` - i386-multiboot
- `grubfm.iso` / `grubfm_pc.iso` / `grubfm_multiarch.iso`
- `ventoy/` - official Ventoy runtime (1.1.19, extracted from
  `ventoy.disk.img`). It is embedded in the memdisk at `/boot/ventoy`
  inside every .efi/.elf/ISO, so no external ventoy folder is needed;
  a `/ventoy` folder at a partition root is only a fallback.
  Includes `geom_ventoy-14.ko` (decompressed FreeBSD 14.x ko; pfSense ko panics on OPNsense kernel).

## Boot behaviour

iso/img/wim/vhd/vhdx default to the ventoy engine, legacy grubfm rules are
the fallback menu entries. If no runtime is found, it falls back to the
legacy rules automatically.

Verified (QEMU): Alpine ISO via ventoy (FAT32, re-verified v4 with
self-built ventoy.mod), Manjaro ISO via ventoy (NTFS, --check + boot
menu), Batocera/OpenWrt img via legacy hooks, OPNsense 25.7 dvd ISO via
Legacy unix flow (v4, below).

### OPNsense / FreeBSD-family dvd ISO

OPNsense 25.7 dvd ISO has no `\EFI\BOOT\BOOTX64.EFI` (BIOS El Torito only,
`/boot/loader.efi` only), so on UEFI this build detects FreeBSD-family
ISOs and skips the ventoy command (it crashes with "No bootfile found
for UEFI"), falling back to the legacy menu. Use Legacy BIOS boot for
these ISOs.

On Legacy BIOS it uses the official Ventoy unix flow (geom_ventoy
override + ipxe.krn virtual CD). v4 fixes the mountroot error 19 that
blocked v3: `geom_ventoy.ko` taste() memcmps the official Ventoy MBR
template unless `hint.ventoy.0.vlnk=1`, and grubfm disks are not
official Ventoy disks, so the geom device was never created. The stock
Aromatic `ventoy.mod` only emits that hint for registered vlnk boots,
which grubfm never registers. v4 rebuilds `ventoy.mod` from source
(`build-ventoy-mod.sh`, all five platforms) with the hint emitted
unconditionally in both the loader.conf and kFreeBSD paths.

QEMU-verified 2026-12-31 (Legacy, MBR test disk, ISO on msdos2,
runtime on msdos1): FreeBSD 14.3 kernel boots, filesystems mount,
configuration importer runs, live system configures interfaces and
firewall - no mountroot error 19. Note the ko must be the FreeBSD
14.x build; the pfSense 14.x ko panics in M_VENTOY on the OPNsense
kernel (handled by distro detection in `rules/ventoy.sh`).

## Building from source

`build-aromatic.sh` builds the full set. It downloads the official Ventoy
release automatically (override with `VENTOY_VERSION`), extracts
`ventoy.disk.img`, pulls `/ventoy` out of it and lays it into the package
and ISOs - no manual steps. Set `VENTOY_RUNTIME_DIR` to reuse a
pre-extracted runtime directory instead of downloading.

It also rebuilds `ventoy.mod` from `../aromatic-grub/grub-core/ventoy/`
via `build-ventoy-mod.sh` (i386-pc, i386-multiboot, i386-efi,
x86_64-efi, arm64-efi) and overrides the stock modules. arm64 needs an
aarch64 cross gcc (`aarch64-linux-gnu-gcc`, override with `AARCH64_CC`);
if the rebuild fails it warns loudly and falls back to stock modules
(OPNsense Legacy then stays broken).

It also rebuilds `kernel.img` for all five platforms from
`../aromatic-grub/grub-core/kern/` via `build-kernel.sh` and replaces
the prebuilt stock kernel before `grub-mkimage` runs. The stock
kernel enters `grub_lockdown()` and registers the shim_lock verifier
when UEFI Secure Boot is on, which hides non-FAT filesystems and
fails verified reads with 'shim protocol not found' when booted
without shim; the vendored `kern/efi/init.c` removes both, and
`build-kernel.sh` hard-fails if `grub_efi_init` ever references them
again. Unlike ventoy.mod there is no stock fallback: a failed kernel
rebuild fails the whole build. Needs gcc with `-m32` support
(gcc-multilib) plus the aarch64 cross gcc above.

## v6: ventoy command img/wim/vhd/vhdx

Same change as original-line v16 (see README-VENTOY.md): ventoy command
now handles iso/wim/raw img/vhd/vdi/vtoy/vhdx. wim needs official
ventoy_wimboot.img in /ventoy/ on a partition; vhdx needs official
ventoy_vhdboot.img in /ventoy/ (works on this Aromatic line, QEMU
2026-12-31 reached Windows Boot Manager). OpenWrt/Batocera Linux img
cannot raw-chain (EFI virtual disk gone after kernel takeover) and the
official cpio/dm hook hung in QEMU, so those use grubfm's proven hook.

## v9: exFAT OpenWrt dm + startup-noise fixes (2026-12-31)

- Startup `variable 'prefix' isn't set` fixed: bsd.mod init calls
  grub_dl_load("gzio") before prefix exists and does not clear errno;
  gzio is now a moddep of bsd so it is embedded/loaded first.
- `grub_partition_msdos_iterate: no signature` scan noise fixed in
  search.mod: quiet search drains partition-probe error stack and
  returns test-failure on not-found; missing SecureBoot EFI variable
  likewise no longer prints. init.sh/func.sh searches also wrapped.
- exFAT chunk list fixed (generic extent probe instead of FAT-chain
  getter); official `ventoy_openwrt.xz` plugin v1.4 bundled in runtime
  and appended as named newc initrd entry; dm availability checked
  before chunk probing with clean legacy fallback. The official plugin
  has no dm-mod for kernel 4.19.66, so the 2019 r1445 image uses the
  legacy hook.
- Aromatic boot tree now always syncs from the original line at build
  time (legacy OpenWrt selfmod/exfat-fuse hook had drifted and failed
  on exFAT hosts, root pointed at host sda1 with F2FS magic spam).
- MBR OpenWrt img root-parentheses bug fixed in ventoy_compat.
- QEMU verified: UEFI multiarch ISO menu with no error lines; OpenWrt
  19.07.7 padded img on exFAT via dm to console; legacy exFAT hook
  boots OpenWrt 23.05.5; Alpine ISO on exFAT via Ventoy.
