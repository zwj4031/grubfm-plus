# OpenWrt .img boot support

Boot an OpenWrt x86_64 combined(-efi) disk image directly from a
file, without writing it to a disk: select the `.img` in
grub2-filemanager and choose **Boot OpenWrt Image (img)**
(or the failsafe entry).

## Why a hook is needed

A stock OpenWrt combined image is GPT: partition 1 is a FAT16
"kernel" partition (`/boot/vmlinuz`, `/boot/grub/grub.cfg`,
`/efi/boot/bootx64.efi`), partition 2 is the rootfs (squashfs or
ext4). Its GRUB boots with
`root=PARTUUID=<partition 2> ... noinitrd`, i.e. the kernel
mounts partition 2 of the disk the image was written to. When
the image is only a file on a host partition, that PARTUUID is
not a block device, so chainloading the image's GRUB or reusing
its command line cannot find the rootfs.

## How it works

- `boot/grubfm/rules/img/openwrt_test.sh` detects the image:
  `/boot/vmlinuz` + `/boot/grub/grub.cfg` on one partition and
  `/etc/openwrt_release` on the next.
- `boot/grubfm/rules/img/openwrt.sh` loads the kernel from
  partition 1 via loopback, passes the image path, host
  UUID/label and the two partitions' offsets as `grubfm_*`
  kernel parameters, and loads `boot/grubfm/openwrt-hook.cpio`
  as initrd (no `noinitrd`).
- The hook cpio is a complete tiny initramfs (OpenWrt ships
  none): static busybox + `loopsetup` helper +
  `boot/grubfm/openwrt-init.sh` as `/init`. It mounts the host
  partition, loop-binds the rootfs partition as `/dev/loop0`
  (kernel partition as `/dev/loop1`), mounts the rootfs
  (squashfs read-only, ext4/f2fs read-write) and `switch_root`s
  into OpenWrt's `/sbin/init`. OpenWrt's own preinit
  `mount_root` then creates the squashfs overlay
  (`rootfs_data`) inside the image partition exactly as on a
  real disk, so configuration and package writes persist in the
  `.img` file. No host partition table is modified and the image
  does not need to be contiguous.
- Regenerate the hook after editing `openwrt-init.sh` with
  `sh tools/make_openwrt_hook.sh` (`build.sh` does this too).

## Limitations (read before use)

- **Host filesystem must be ext2/3/4 or f2fs.** The stock
  OpenWrt x86_64 kernel has ext4/f2fs/squashfs/overlay/loop
  built in, but vfat is only a module inside the rootfs and
  there is no exFAT, NTFS or FUSE at all, so the hook cannot
  mount a FAT/exFAT/NTFS host partition and stops with an error
  (unlike the Batocera hook, whose kernel has FUSE). Put the
  image on an ext4 partition.
- **Do not run sysupgrade** from an image booted this way: it
  expects to rewrite a real disk. Upgrade by replacing the
  `.img` file instead (keep a copy of the old one; the overlay
  with your configuration lives inside it).
- The kernel partition is bound as `/dev/loop1` but not mounted
  on `/boot` (vfat is loaded later by OpenWrt); nothing in a
  normal boot needs it.
- x86_64 only for now (the hook busybox/loopsetup are x86_64),
  matching the combined-efi x86/64 image this was built for.
- Rootfs partition size is whatever the image has (104 MiB in
  the official image); enlarge the image file's partition 2
  offline if you need more overlay space.

## Tested

QEMU + OVMF, host disk GPT (ESP + ext4 data partition holding
the image file), official OpenWrt 25.12.7 x86/64
`squashfs-combined-efi` and `ext4-combined-efi` images: detection,
hook, console login prompt and shell verified; see the test
logs referenced in the change report. FAT32 host verified to
stop with the documented error.
