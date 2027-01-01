source ${prefix}/func.sh;

# Auto-detect an OpenWrt combined(-efi) image: a FAT kernel
# partition holding /boot/vmlinuz and /boot/grub/grub.cfg, with
# the rootfs (squashfs or ext4) on the next partition, identified
# by /etc/openwrt_release.  Scan p1-p4 of both GPT and MBR.
set grubfm_test=0;
if regexp '^hd.*' "${grubfm_device}";
then
  loopback -d loop;
  if loopback loop "${grubfm_file}";
  then
    for openwrt_table in gpt msdos;
    do
      for openwrt_num in 1 2 3;
      do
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
          set grubfm_test=1;
        fi;
      done;
    done;
    loopback -d loop;
  fi;
fi;
unset openwrt_table;
unset openwrt_num;
unset openwrt_next;
