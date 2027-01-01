source ${prefix}/func.sh;

# Auto-detect a Batocera image, any version: a partition (usually
# p1, but scan p1-p4 of both MBR and GPT) or a bare filesystem
# containing the boot kernel, initrd and a Batocera marker
# (batocera-boot.conf, or the boot/batocera squashfs on versions
# without the conf file).
set grubfm_test=0;
if regexp '^hd.*' "${grubfm_device}";
then
  loopback -d loop;
  if loopback loop "${grubfm_file}";
  then
    for batocera_dev in "(loop,msdos1)" "(loop,msdos2)" "(loop,msdos3)" \
        "(loop,msdos4)" "(loop,gpt1)" "(loop,gpt2)" "(loop,gpt3)" \
        "(loop,gpt4)" "(loop)";
    do
      if [ -f "${batocera_dev}/boot/linux" -a \
           -f "${batocera_dev}/boot/initrd.gz" ];
      then
        if [ -f "${batocera_dev}/batocera-boot.conf" -o \
             -f "${batocera_dev}/boot/batocera" ];
        then
          set grubfm_test=1;
        fi;
      fi;
    done;
    loopback -d loop;
  fi;
fi;
unset batocera_dev;
