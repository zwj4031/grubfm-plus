# Boot an OpenWrt x86_64 combined(-efi) disk image (.img) from file.
#
# Stock OpenWrt boots with root=PARTUUID=<rootfs partition> and
# noinitrd: the kernel mounts partition 2 of the disk it was
# written to.  When the image is just a file on a host partition
# that PARTUUID does not exist as a block device, so chainloading
# the image's own GRUB or passing its stock command line cannot
# find the rootfs.
#
# Instead the kernel is loaded from partition 1 inside the image
# via loopback, together with a small self-contained initramfs
# built at boot time with mkinitrd -a (static busybox + loopsetup
# + openwrt-init.sh as /init + host-filesystem modules).  The hook mounts the host partition, loop-mounts the
# image's rootfs partition as /dev/loop0 and switch_roots into it;
# OpenWrt's own preinit/mount_root then sets up the squashfs
# overlay (rootfs_data) inside the image exactly as on a real
# disk, so configuration writes persist in the .img file.
#
# Host partitions: ext2/3/4 and f2fs are built into the stock
# kernel; FAT/exFAT/NTFS work via bundled kernel modules
# (OpenWrt 25.12.7 / kernel 6.12.122) loaded by the hook, with
# static ntfs-3g/exfat-fuse as FUSE fallback.
#
# Set openwrt_failsafe=1 before sourcing this for the failsafe
# entry (see openwrt_failsafe.sh).

source ${prefix}/func.sh;

loopback -d loop;
if ! loopback loop "${grubfm_file}";
then
  echo $"ERROR: cannot loopback ${grubfm_file}";
  sleep 3;
  return;
fi;

# Locate the kernel partition and the rootfs partition after it:
# /boot/vmlinuz + /boot/grub/grub.cfg on one partition and
# /etc/openwrt_release on the next (squashfs or ext4 rootfs).
unset openwrt_part;
unset openwrt_rootpart;
for openwrt_table in gpt msdos;
do
  for openwrt_num in 1 2 3;
  do
    if [ -z "${openwrt_part}" ];
    then
      if [ "${openwrt_num}" = "1" ];
      then
        set openwrt_next=2;
      elif [ "${openwrt_num}" = "2" ];
      then
        set openwrt_next=3;
      else
        set openwrt_next=4;
      fi;
      if [ -f "(loop,${openwrt_table}${openwrt_num})/boot/vmlinuz" -a \
           -f "(loop,${openwrt_table}${openwrt_num})/boot/grub/grub.cfg" -a \
           -f "(loop,${openwrt_table}${openwrt_next})/etc/openwrt_release" ];
      then
        set openwrt_part="${openwrt_table}${openwrt_num}";
        set openwrt_rootpart="${openwrt_table}${openwrt_next}";
      fi;
    fi;
  done;
done;
if [ -z "${openwrt_part}" ];
then
  echo $"ERROR: not an OpenWrt combined image (no /boot/vmlinuz + rootfs /etc/openwrt_release)";
  sleep 3;
  loopback -d loop;
  return;
fi;

# Partition start/length inside the image, in 512-byte sectors,
# from: stat -f "(loop,gpt1)"
#   -> "fat [kernel] loop <sectors> gpt 1 <start> <length> ..."
stat --set=openwrt_stat -f -q "(loop,${openwrt_part})";
regexp --set=1:openwrt_start --set=2:openwrt_length \
  '[a-z]+ [0-9]+ ([0-9]+) ([0-9]+)' "${openwrt_stat}";
expr -u --set=openwrt_p1off "${openwrt_start} * 512";
expr -u --set=openwrt_p1len "${openwrt_length} * 512";
stat --set=openwrt_stat -f -q "(loop,${openwrt_rootpart})";
regexp --set=1:openwrt_start --set=2:openwrt_length \
  '[a-z]+ [0-9]+ ([0-9]+) ([0-9]+)' "${openwrt_stat}";
expr -u --set=openwrt_p2off "${openwrt_start} * 512";
expr -u --set=openwrt_p2len "${openwrt_length} * 512";

if [ "${openwrt_p1len}" = "0" -o "${openwrt_p2len}" = "0" ];
then
  echo $"ERROR: cannot determine OpenWrt partition offsets in image";
  sleep 3;
  loopback -d loop;
  return;
fi;

# Host partition holding the image file, for the hook.
probe --set=openwrt_host_uuid -u -q "(${grubfm_device})";
probe --set=openwrt_host_label -l -q "(${grubfm_device})";
export openwrt_img="${grubfm_path}";
export openwrt_host_label;
lua ${prefix}/rules/img/openwrt_encode.lua;

set openwrt_extra="";
if [ "${openwrt_failsafe}" = "1" ];
then
  set openwrt_extra="failsafe=true";
fi;

echo $"Booting OpenWrt from ${grubfm_file} ...";
# root=/dev/loop0 is what the hook loop-mounts the rootfs as;
# OpenWrt's mount_root uses it to find the rootfs_data overlay.
# Never pass the image's stock root=PARTUUID=.../noinitrd (old
# images boot that way in VMware): noinitrd makes the kernel skip
# this hook initramfs entirely.  Drop any inherited extra cmdline
# and pin rdinit=/init.
unset openwrt_cmdline;
linux (loop,${openwrt_part})/boot/vmlinuz \
  root=/dev/loop0 rootwait rdinit=/init \
  console=tty1 console=ttyS0,115200n8 \
  grubfm_img=${openwrt_img} \
  grubfm_host_uuid=${openwrt_host_uuid} \
  grubfm_host_label=${openwrt_host_label} \
  grubfm_p1off=${openwrt_p1off} grubfm_p1len=${openwrt_p1len} \
  grubfm_p2off=${openwrt_p2off} grubfm_p2len=${openwrt_p2len} \
  ${openwrt_extra};
loopback -d hook;
loopback hook ${prefix}/openwrt-hook.xz;
mkinitrd -c md_initrd ${prefix}/openwrt-hook.xz;
mkinitrd -a md_initrd (hook)/init init;
mkinitrd -a md_initrd (hook)/bin/busybox bin/busybox;
mkinitrd -a md_initrd (hook)/bin/sh bin/sh;
mkinitrd -a md_initrd (hook)/grubfm-loopsetup grubfm-loopsetup;
mkinitrd -a md_initrd (hook)/grubfm-insmod grubfm-insmod;
mkinitrd -a md_initrd (hook)/grubfm-ntfs-3g grubfm-ntfs-3g;
mkinitrd -a md_initrd (hook)/grubfm-exfat-fuse grubfm-exfat-fuse;
for openwrt_ko in nls_utf8 nls_cp437 nls_iso8859-1 fat msdos vfat exfat ntfs3 fuse;
do
  mkinitrd -a md_initrd (hook)/modules/${openwrt_ko}.ko modules/${openwrt_ko}.ko;
done;
mkinitrd -a md_initrd (hook)/modules/fuse-5.15.167.ko modules/fuse-5.15.167.ko;
# Modules from the image's own rootfs match its kernel exactly
# (old images: fuse.ko + static ntfs-3g gives NTFS host support
# with no bundled per-version modules).
export openwrt_rootpart;
lua ${prefix}/rules/img/openwrt_selfmod.lua;
initrd (md_initrd);
boot;
