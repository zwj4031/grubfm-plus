# Void Linux live ISO: dracut-based, kernel/initrd in /boot and the
# live squashfs in /LiveOS. linux_extra carries
# root=live:CDLABEL=<label> + iso-scan/filename so dracut loop-mounts
# the ISO file. (Detection + parameters follow the stock Void
# isolinux entry; not yet verified on a real Void image.)
set icon="gnu-linux";
if test -f (loop)/boot/vmlinuz;
then
  set vmlinuz_img="(loop)/boot/vmlinuz";
else
  set vmlinuz_img="(loop)/boot/vmlinuz*";
fi;
if test -f (loop)/boot/initrd;
then
  set initrd_img="(loop)/boot/initrd";
else
  set initrd_img="(loop)/boot/initrd*";
fi;

menuentry $"Void Linux Live" --class $icon {
    linux $vmlinuz_img rd.live.image loglevel=4 $linux_extra;
    initrd $initrd_img;
}
menuentry $"Void Linux Live (basic graphics)" --class $icon {
    linux $vmlinuz_img rd.live.image nomodeset loglevel=4 $linux_extra;
    initrd $initrd_img;
}
