# Alpine Linux (standard/extended/virt ISO). Diskless boot installs
# alpine-base from the apks repository on the boot media and loads
# kernel modules from /boot/modloop-* there, so the stock initramfs
# init must see the ISO contents mounted under /media. When the ISO is
# just a file on a host partition it cannot, therefore the first entry
# patches the initramfs (same mkinitrd trick as proxmox.sh): the stock
# /init is renamed to /alpi (mkinitrd rename needs a same-length name) and distro/init/alpine becomes /init;
# it mounts the host partition (grubfm_uuid) and loop-mounts the ISO
# file (grubfm_iso) at /media/cdrom, then execs the stock init.
# Note: the Alpine initramfs only carries ext4/vfat (and storage)
# drivers, so the ISO file must sit on an ext*/FAT partition for this
# entry; on NTFS/exFAT use the unpatched entry with a network repo, or
# the Map ISO option. alpine_repo points at the repository inside the
# loop-mounted ISO, and ip=none makes the stock init pass
# --allow-not-found to nlplug-findfs (it skips already-mounted devices,
# so it would otherwise fail to find the boot media and abort).
set icon="gnu-linux";
if test -f (loop)/boot/vmlinuz-lts;
then
  set alpine_flavor="lts";
elif test -f (loop)/boot/vmlinuz-virt;
then
  set alpine_flavor="virt";
elif test -f (loop)/boot/vmlinuz-edge;
then
  set alpine_flavor="edge";
else
  set alpine_flavor="lts";
fi;
set vmlinuz_img="(loop)/boot/vmlinuz-${alpine_flavor}";
set initrd_img="(loop)/boot/initramfs-${alpine_flavor}";

menuentry $"Alpine Linux" --class $icon {
    set kcmdline="modules=loop,squashfs,sd-mod,usb-storage quiet alpine_repo=/media/cdrom/apks ip=none";
    linux $vmlinuz_img $kcmdline $linux_extra;
    echo $"Loading initial ramdisk ...";
    mkinitrd -c md_initrd "${initrd_img}";
    echo $"Patching initial ramdisk ...";
    mkinitrd -r md_initrd init alpi;
    mkinitrd -a md_initrd "${prefix}/distro/init/alpine" init;
    initrd (md_initrd);
}
menuentry $"Alpine Linux (unpatched initramfs)" --class $icon {
    # Stock boot: only works when the ISO is presented as a real
    # CD/USB device (e.g. Map ISO), not as a file on a partition.
    set kcmdline="modules=loop,squashfs,sd-mod,usb-storage quiet";
    linux $vmlinuz_img $kcmdline;
    initrd $initrd_img;
}
