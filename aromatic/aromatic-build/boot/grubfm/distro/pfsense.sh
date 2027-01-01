# pfSense / OPNsense installer ISO: a FreeBSD live image. Boot the
# kernel directly with GRUB's kfreebsd loader and hand it the whole
# ISO file as a memory disk (same approach as freebsd.sh), so the
# root filesystem mounts from cd9660:/dev/md0. If the image ships a
# separate /boot/mfsroot.gz, that is used as the root instead.
# ${distro} is "pfSense" or "OPNsense" (from the volume label).
set icon="freebsd";

menuentry $"Boot ${distro} From ISO" --class $icon {
    enable_progress_indicator=1;
    echo $"Loading kernel";
    kfreebsd (loop)/boot/kernel/kernel;
    echo $"Loading ISO";
    if test -f (loop)/boot/mfsroot.gz;
    then
      kfreebsd_module (loop)/boot/mfsroot.gz type=mfs_root;
    else
      kfreebsd_module "${linux_extra}" type=mfs_root;
      set kFreeBSD.vfs.root.mountfrom=cd9660:/dev/md0;
      set kFreeBSD.vfs.root.mountfrom.options=ro;
      set kFreeBSD.grub.platform=$grub_platform;
    fi;
    echo $"Starting ${distro}";
}
menuentry $"Boot ${distro} From ISO (EFI loader)" --class $icon {
    chainloader (loop)/boot/loader.efi;
}
