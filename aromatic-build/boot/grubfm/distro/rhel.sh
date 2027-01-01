# RHEL-family media: Rocky Linux, AlmaLinux, CentOS Stream, RHEL,
# Oracle Linux. ${distro} holds the real name (from the volume label,
# see loop_detect.sh). Two layouts:
#   live  - /LiveOS + kernel in /isolinux (or /boot), dracut rd.live.image
#   boot  - /images/pxeboot/vmlinuz + initrd.img, Anaconda installer;
#           stage2 (images/install.img) is inside the ISO, found via
#           iso-scan/filename + inst.stage2=hd:LABEL=<volume label>.
#           A boot ISO still needs a network installation source.
set icon="fedora";

if test -d (loop)/LiveOS;
then
  if test -f (loop)/isolinux/vmlinuz;
  then
    set vmlinuz_img="(loop)/isolinux/vmlinuz";
    set initrd_img="(loop)/isolinux/initrd.img";
  else
    set vmlinuz_img="(loop)/boot/vmlinuz*";
    set initrd_img="(loop)/boot/initrd*";
  fi;
  menuentry $"${distro} Live" --class $icon {
      linux $vmlinuz_img rd.live.image quiet $linux_extra;
      initrd $initrd_img;
  }
  menuentry $"${distro} Live (basic graphics)" --class $icon {
      linux $vmlinuz_img rd.live.image nomodeset $linux_extra;
      initrd $initrd_img;
  }
fi;

if test -f (loop)/images/pxeboot/vmlinuz;
then
  menuentry $"Install ${distro}" --class $icon {
      linux (loop)/images/pxeboot/vmlinuz quiet iso-scan/filename=${grubfm_path} inst.stage2=hd:LABEL=${looplabel};
      initrd (loop)/images/pxeboot/initrd.img;
  }
  menuentry $"Install ${distro} (basic graphics)" --class $icon {
      linux (loop)/images/pxeboot/vmlinuz nomodeset iso-scan/filename=${grubfm_path} inst.stage2=hd:LABEL=${looplabel};
      initrd (loop)/images/pxeboot/initrd.img;
  }
  menuentry $"Rescue a ${distro} system" --class $icon {
      linux (loop)/images/pxeboot/vmlinuz quiet iso-scan/filename=${grubfm_path} inst.stage2=hd:LABEL=${looplabel} inst.rescue;
      initrd (loop)/images/pxeboot/initrd.img;
  }
fi;
