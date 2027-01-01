# Linux Mint live ISO (casper, like Ubuntu). linux_extra carries
# iso-scan/filename so casper loop-mounts the ISO file.
set icon="ubuntu";
set vmlinuz_img="(loop)/casper/vmlinuz*";
set initrd_img="(loop)/casper/initrd*";
if test -f (loop)/preseed/linuxmint.seed;
then
  set mint_seed="file=/cdrom/preseed/linuxmint.seed";
elif test -f (loop)/preseed/mint.seed;
then
  set mint_seed="file=/cdrom/preseed/mint.seed";
else
  set mint_seed="";
fi;

menuentry $"Linux Mint Live" --class $icon {
    set kcmdline="boot=casper ${mint_seed} noprompt noeject quiet splash";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $initrd_img;
}
menuentry $"Linux Mint Live (compatibility mode)" --class $icon {
    set kcmdline="boot=casper ${mint_seed} noprompt noeject nomodeset noapic noacpi nosplash irqpoll";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $initrd_img;
}
menuentry $"Linux Mint Live (persistent)" --class $icon {
    set kcmdline="boot=casper ${mint_seed} noprompt noeject persistent quiet splash";
    linux $vmlinuz_img $kcmdline $linux_extra;
    initrd $initrd_img;
}
