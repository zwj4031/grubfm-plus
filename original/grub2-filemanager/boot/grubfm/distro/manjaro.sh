# Manjaro live ISO: kernel/initramfs in /boot, live squashfs images in
# /manjaro/x86_64. linux_extra (set by loop_detect.sh) carries
# img_dev/img_loop so the initramfs loop-mounts the ISO file, plus
# misobasedir/misolabel to locate the live images inside it.
set icon="manjaro";
if test -f (loop)/boot/vmlinuz-x86_64;
then
  set vmlinuz_img="(loop)/boot/vmlinuz-x86_64";
else
  set vmlinuz_img="(loop)/boot/vmlinuz*";
fi;
if test -f (loop)/boot/initramfs-x86_64.img;
then
  set initrd_img="(loop)/boot/initramfs-x86_64.img";
else
  set initrd_img="(loop)/boot/initramfs*.img";
fi;
# Microcode must be loaded before the initramfs.
set ucode_img="";
if test -f (loop)/boot/intel_ucode.img;
then
  set ucode_img="(loop)/boot/intel_ucode.img";
fi;
if test -f (loop)/boot/amd_ucode.img;
then
  set ucode_img="${ucode_img} (loop)/boot/amd_ucode.img";
fi;

menuentry $"Manjaro Live (free drivers)" --class $icon {
    set kcmdline="systemd.show_status=1 driver=free nouveau.modeset=1 i915.modeset=1 radeon.modeset=1";
    echo "linux $vmlinuz_img $kcmdline $linux_extra";
    echo "initrd $ucode_img $initrd_img";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $ucode_img $initrd_img;
    echo "loaded, booting"; sleep 3;
}
menuentry $"Manjaro Live (nonfree drivers)" --class $icon {
    set kcmdline="systemd.show_status=1 driver=nonfree nouveau.modeset=1 i915.modeset=1 radeon.modeset=1";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $ucode_img $initrd_img;
}
menuentry $"Manjaro Live (copy to RAM)" --class $icon {
    set kcmdline="systemd.show_status=1 driver=free copytoram";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $ucode_img $initrd_img;
}
