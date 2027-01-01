# Batocera .img support

This fork adds booting a Batocera disk image (the usual "lazy pack"
`.img`, containing a FAT32 `BATOCERA` boot partition and an ext4
`SHARE` userdata partition) directly from file, the way Ventoy
does, plus detection of an already-written Batocera partition in
the OS detection menu.

## Usage

1. Put the `.img` file on any partition GRUB2 File Manager can
   read (FAT32 / exFAT / NTFS / ext4 ...). It does not need to be
   contiguous and the host disk may be MBR or GPT.
2. Boot `grubfmx64.efi` (or the ISO), browse to the `.img` file.
3. Choose **Boot Batocera Image (img)**, or the **verbose** entry
   if it does not come up and you want to see where it stops.

Game saves and settings are written back into the `.img` file:
`/userdata` is the image's second partition, loop-mounted
read-write. Shut Batocera down cleanly; do not just cut power,
the host filesystem and the image file need their final sync.

## How it works

Batocera's initramfs `/init` can only mount a real block device
(`dev=` / `label=` / `uuid=`) as the boot partition, and its share
logic assumes userdata is the next partition after the boot
partition. A plain `map` of the image disappears once the Linux
kernel takes over, which is why stock GRUB2 File Manager cannot
boot these images.

Instead, `boot/grubfm/rules/img/batocera.sh`:

- auto-detects the Batocera boot partition: scans partitions
  1-4 of both MBR and GPT (plus a bare-filesystem image) for
  `boot/linux` + `boot/initrd.gz` and a Batocera marker
  (`batocera-boot.conf`, or the `boot/batocera` squashfs), and
  takes the next partition as the share partition,
- loads `/boot/linux` and `/boot/initrd.gz` from that partition,
- appends a small hook cpio (`boot/grubfm/batocera-hook.cpio`,
  source: `boot/grubfm/batocera-init.sh`) to Batocera's initrd
  and starts it first via `rdinit=/grubfm-batocera-init`.

The hook mounts the host partition, loop-mounts image partition 1
as `/dev/loop0` and partition 2 as `/dev/loop1`, then execs
Batocera's original `/init` untouched.  Old Batocera (v29 era,
busybox 1.24.2) mount cannot do `loop,offset=`, and its ash has
no bash substitution, no `printf` and no arithmetic expansion;
the hook therefore avoids all three and binds the loop devices
with a tiny static helper (`tools/batocera-loopsetup.c`, shipped
in the hook cpio per architecture), falling back to
`mount -o loop,offset=` where no helper matches. Batocera finds its boot
partition by uuid/label and its share partition as loop0+1.
No host partition table is modified.

Regenerate the hook after editing it with
`tools/make_batocera_hook.sh` (`build.sh` does this automatically).

## Verified versions

Official x86_64 images booted for real in QEMU/OVMF (image file on
an ext4 host partition, hook mount + switch_root + system services
verified; the EmulationStation frontend was not verified, it does
not come up on QEMU's virtual GPU):

| Batocera | Kernel | initramfs busybox | Result |
|---|---|---|---|
| 29 | 5.8.18 | 1.24.2 (16 applets) | boots |
| 30 | 5.10.15 | 1.24.2 (16 applets) | boots |
| 32 | 5.12.13 | 1.24.2 (16 applets) | boots |
| 35 | 5.18.19 | 1.34.1 (70 applets) | boots |
| 38 | 6.4.16 | 1.35.0 (70 applets) | boots |
| 40 | 6.9.10 | 1.36.1 (72 applets) | boots |
| 42 | 6.15.11 | 1.36.1 (82 applets) | boots |

All of them share the same layout (GPT, p1 FAT32 `BATOCERA`,
p2 ext4 userdata) and none of their busybox ash builds support
bash `${var//pat/rep}` substitution; the old ones (up to v32)
also lack arithmetic expansion and `mount -o loop,offset=`.
The hook probes its loopsetup helper by execution instead of
assuming `uname`/`mdev` exist, so it does not depend on the
Batocera version. Versions not in the table (31, 33, 34, 36, 37,
39, 41, 43, 44, pre-29 and non-x86_64 builds) were not tested;
the auto-detection is version-agnostic, but that is not a
guarantee.

## Limits

- The host partition filesystem must be mountable by Batocera's
  kernel. Current x86_64 builds have FAT32, exFAT, NTFS3 and ext4
  built in. Very old Batocera versions may lack exFAT/NTFS3; put
  the image on FAT32 or ext4 for those.
- An NTFS host partition must be cleanly shut down from Windows
  (no hibernation / fast startup, no dirty flag). NTFS3 mounts a
  dirty volume read-only; the boot hook prints a warning in that
  case and saves will not persist.
- A fresh official image with `autoresize=true` in
  `batocera-boot.conf` cannot grow its share partition beyond the
  image file (same as under Ventoy). Lazy packs have normally
  already been expanded and had the trigger removed. To use a
  fresh image, enlarge the file and its second partition first,
  or comment out `autoresize`.
- `.img.gz` is not supported; decompress it to `.img` first.
- Secure Boot must be off (or the GRUB2 File Manager EFI binary
  enrolled), same as for stock GRUB2 File Manager.
