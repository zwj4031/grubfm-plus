# Ventoy command on original grubfm (v15)

Original a1ive grubfm (GRUB 2.11-20230315) now ships a `ventoy` command,
rebuilt from Aromatic05/grub ventoy sources against the original GRUB
headers. iso/img/wim/vhd/vhdx menus default to "Boot via Ventoy",
old methods remain as fallback entries. Official Ventoy runtime
(1.1.19) is embedded in the memdisk at `/boot/ventoy` inside every
.efi/.elf/ISO, so no external ventoy folder is needed anywhere.
A `/ventoy` folder at a partition root is only a fallback if the
embedded copy is missing. The package also ships `ventoy/` for
reference.

## How it was ported

- Aromatic fork symbols missing in original GRUB, shimmed in
  `orig-ventoy/src/ventoy_orig_shim.c` (source package):
  grub_fat/ext/btrfs_get_file_chunk (generic blocklist read-hook probe,
  file->blocklist=1), grub_disk_blockmap_probe_hook,
  fshelp/hashsum/linux hook registrars (no-op: original modules have
  no hook consumers, so casefold/hashsum-result/linux-args observers
  never fire), grub_udf_get_* offset getters (return 0, Windows-UDF
  patch offset path disabled).
- ventoy_compat read hook adapted to original void hook signature;
  chunk sectors are disk-absolute 512B units, partition start is not
  added twice.
- GRUB_FILE_FILTER_EXTENSION does not exist; wrapper borrows the
  LZOPIO filter slot and chains any previous occupant.
- i386-multiboot tree has no font/video modules: those four symbols
  are stubbed in that build only, moddeps trimmed accordingly.
- Build: `orig-ventoy/build-ventoy-mod-orig.sh` (five platforms:
  i386-pc, i386-multiboot, i386-efi, x86_64-efi, arm64-efi).
  `build.sh` auto-fetches the Ventoy runtime (VENTOY_VERSION /
  VENTOY_RUNTIME_DIR overrides) and places it in the ISOs.

## Verified (QEMU, 2026-12-31)

- Alpine 3.25.1 ISO on FAT32, UEFI: `ventoy --check` passes
  ("Linux ISO readable; extents valid"), boots to "Booting Linux lts"
  (TCG slow, same point as Aromatic v4 regression).
- OPNsense 25.7 dvd ISO, Legacy BIOS unix flow: insmod ventoy rc=0,
  vt_img_sector/replace_ko/replace_conf/chain_data rc=0, FreeBSD
  kernel reaches configuration importer, no mountroot error 19.
  UEFI still cannot boot OPNsense (ISO has no EFI bootfile), menu
  falls back to legacy entries as in Aromatic line.

## Known limits

- btrfs-hosted images: original btrfs driver does not pass the read
  hook, chunk list comes back empty (Aromatic native getter not
  ported). FAT/exFAT/ext/NTFS chunk probing uses the read hook.
- 4K-native disks: chunk disk sectors are reported in 512B units.
- Linux-args hook observers (ventoy boot options via linux command)
  do not fire; main ventoy chainload path unaffected.

## v16: ventoy command img/wim/vhd/vhdx

The one-command `ventoy` was ISO-only (hard-coded extension check in
ventoy_boot.c). Now: `.iso` as before; `.wim` via official wimboot flow
(needs official `ventoy_wimboot.img` plugin in `/ventoy/` on a partition -
contains Microsoft bootmgr/BCD, not bundled); `.img/.vhd/.vdi/.vtoy` via
raw virtual-disk chain (sector512 consumer); `.vhdx` via vhdboot template
(needs official `ventoy_vhdboot.img` in `/ventoy/`; Aromatic line only -
original-line GRUB chainloader aborts "unaligned pointer", QEMU
2026-12-31, so grubfm falls back to legacy boot there).

Linux `.img` (OpenWrt/Batocera) cannot raw-chain: the EFI virtual disk
disappears once the Linux kernel takes over and root=PARTUUID is never
found. Official Ventoy uses a cpio/device-mapper hook for these; in QEMU
that hook hung after dm init (OpenWrt 25.12.7 squashfs+ext4, both lines,
2026-12-31), so the ventoy menu entry for OpenWrt/Batocera img explains
this and uses grubfm's own proven hook instead of hanging.

QEMU verified 2026-12-31: wim+plugin reaches Windows Boot Manager
(test.wim is not a real WinPE, bootmgr error expected); wim without
plugin gives a clear error and falls back; vhdx+plugin reaches Windows
Boot Manager on Aromatic; OpenWrt img boots to console via fallback hook.

## v19: exFAT OpenWrt dm + startup-noise fixes (2026-12-31)

- exFAT-hosted files no longer use the FAT-chain chunk getter (exFAT
  contiguous files have no FAT chain; this produced "Unsupported chunk
  list"). exFAT uses the generic read-hook extent probe.
- Official open-source `ventoy_openwrt.xz` plugin v1.4 is bundled in the
  embedded runtime (SHA256 verified at build time by
  `tools/fetch-ventoy-openwrt-plugin.sh`); a copy in `/ventoy/` on the
  image partition still overrides it. The plugin is appended to the
  initrd as a named newc entry so the hook can actually extract it.
- dm availability (exact-kernel dm-mod.ko in img or plugin) is checked
  before chunk probing; unsupported kernels/images fall back to the
  legacy grubfm hook with a plain message instead of raw errors.
  Note: the official plugin has no dm-mod for kernel 4.19.66 (2019
  SNAPSHOT r1445), so that image uses the legacy hook.
- MBR OpenWrt img configfile boot fixed: Ventoy root hook stored root
  with parentheses, breaking relative kernel paths.
- Startup noise: init.sh/func.sh `search` scans are wrapped so probing
  memdisk/CD (no MBR signature) no longer prints
  `grub_partition_msdos_iterate: no signature`.
- QEMU verified: OpenWrt 19.07.7 padded img on exFAT host boots via dm
  to console (both lines); legacy hook on exFAT boots OpenWrt 23.05.5;
  Alpine ISO on exFAT via Ventoy; UEFI menu without prefix/msdos errors.
