# VMware ESXi installer ISO. ESXi has no Linux-style kernel/initrd to
# loop-boot: its own bootloader (mboot.efi on UEFI, mboot.c32 on BIOS)
# reads boot.cfg and loads the modules listed there from the same
# medium. Chainloading mboot.efi from the loop-mounted ISO therefore
# only gets as far as the bootloader looking for boot.cfg on a real
# device. The entry that can work is Map ISO, which presents the file
# as a virtual CD to the firmware/bootloader; even then the ESXi
# kernel may not see the virtual CD after ExitBootServices, in which
# case the ISO must be written to USB/CD or PXE-booted. This is a
# known limitation, stated here instead of pretending it boots.
set icon="gnu-linux";

if [ "${grub_platform}" = "efi" ];
then
  menuentry $"VMware ESXi (Map ISO and boot)" --class $icon {
      map -f -g "${grubfm_file}";
  }
  menuentry $"VMware ESXi (chainload mboot.efi)" --class $icon {
      if test -f (loop)/efi/boot/bootx64.efi;
      then
        chainloader (loop)/efi/boot/bootx64.efi;
      else
        echo $"efi/boot/bootx64.efi not found in ISO";
        sleep 3;
      fi;
  }
else
  menuentry $"VMware ESXi (Map ISO and boot)" --class $icon {
      echo $"Use the Map ISO option for this file on BIOS systems.";
      sleep 3;
  }
fi;
