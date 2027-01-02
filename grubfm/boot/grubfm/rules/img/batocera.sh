# Boot a Batocera disk image (.img lazy pack) directly from file.
#
# The kernel and initrd are loaded from partition 1 inside the
# image via loopback.  Hook files are injected into Batocera's
# initrd with mkinitrd -a and run first via rdinit=; it loop-mounts the image's two
# partitions as /dev/loop0 and /dev/loop1, then execs Batocera's
# original /init.  See batocera-init.sh for details.
#
# No partition table on the host disk is modified and the image
# does not need to be contiguous.  /userdata writes go back into
# the .img file.
#
# Set batocera_verbose=1 before sourcing this for the verbose entry
# (see batocera_verbose.sh).

source ${prefix}/func.sh;

loopback -d loop;
if ! loopback loop "${grubfm_file}";
then
  echo $"ERROR: cannot loopback ${grubfm_file}";
  sleep 3;
  return;
fi;

# Locate the BATOCERA boot partition inside the image and the
# share partition after it.  Auto-detect across versions: scan
# p1-p4 of both MBR and GPT for boot/linux + boot/initrd plus
# a Batocera marker (batocera-boot.conf, or the boot/batocera
# squashfs).  The share partition is the next partition number;
# the hook loop-mounts boot first and share second, so the loop
# numbering Batocera expects holds whatever the partition numbers.
unset batocera_part;
unset batocera_share;
unset batocera_root;
for part in msdos1 msdos2 msdos3 msdos4 gpt1 gpt2 gpt3 gpt4;
do
  if [ -z "${batocera_part}" -a \
       -f "(loop,${part})/boot/linux" -a \
       -f "(loop,${part})/boot/initrd.gz" ];
  then
    if [ -f "(loop,${part})/batocera-boot.conf" -o \
         -f "(loop,${part})/boot/batocera" ];
    then
      set batocera_part="${part}";
    fi;
  fi;
done;
if [ -n "${batocera_part}" ];
then
  regexp --set=1:batocera_table --set=2:batocera_num \
    '^([a-z]+)([0-9]+)$' "${batocera_part}";
  if [ "${batocera_num}" = "1" ];
  then
    set batocera_share="${batocera_table}2";
  elif [ "${batocera_num}" = "2" ];
  then
    set batocera_share="${batocera_table}3";
  elif [ "${batocera_num}" = "3" ];
  then
    set batocera_share="${batocera_table}4";
  else
    unset batocera_share;
  fi;
  set batocera_root="(loop,${batocera_part})";
elif [ -f "(loop)/boot/linux" -a \
       -f "(loop)/boot/initrd.gz" ];
then
  if [ -f "(loop)/batocera-boot.conf" -o \
       -f "(loop)/boot/batocera" ];
  then
    # Single-filesystem image: whole file is the boot partition.
    set batocera_root="(loop)";
  fi;
fi;
if [ -z "${batocera_root}" ];
then
  echo $"ERROR: not a Batocera image (no boot/linux + boot/initrd + marker)";
  sleep 3;
  loopback -d loop;
  return;
fi;

# Partition start/length inside the image, in 512-byte sectors,
# from: stat -f "(loop,msdos1)"
#   -> "fat [BATOCERA] loop <sectors> msdos 1 <start> <length> ..."
set batocera_p1off=0;
set batocera_p1len=0;
set batocera_p2off=0;
set batocera_p2len=0;
if [ -n "${batocera_part}" ];
then
  stat --set=batocera_stat -f -q "${batocera_root}";
  regexp --set=1:batocera_start --set=2:batocera_length \
    '[a-z]+ [0-9]+ ([0-9]+) ([0-9]+)' "${batocera_stat}";
  expr -u --set=batocera_p1off "${batocera_start} * 512";
  expr -u --set=batocera_p1len "${batocera_length} * 512";
  if [ -n "${batocera_share}" -a -d "(loop,${batocera_share})" ];
  then
    stat --set=batocera_stat -f -q "(loop,${batocera_share})";
    regexp --set=1:batocera_start --set=2:batocera_length \
      '[a-z]+ [0-9]+ ([0-9]+) ([0-9]+)' "${batocera_stat}";
    expr -u --set=batocera_p2off "${batocera_start} * 512";
    expr -u --set=batocera_p2len "${batocera_length} * 512";
  fi;
else
  stat --set=batocera_p1len -z -q "${grubfm_file}";
fi;

if [ "${batocera_p1len}" = "0" ];
then
  echo $"ERROR: cannot determine Batocera partition offset in image";
  sleep 3;
  loopback -d loop;
  return;
fi;

# How Batocera's init should find the boot partition once the hook
# has loop-mounted it.  uuid first (unambiguous), then label, then
# the expected loop device as a last resort.  Its init tries each
# dev=/label=/uuid= parameter in order.
probe --set=batocera_uuid -u -q "${batocera_root}";
probe --set=batocera_label -l -q "${batocera_root}";
set batocera_find="dev=/dev/loop0";
if [ -n "${batocera_label}" ];
then
  if ! regexp ' ' "${batocera_label}";
  then
    set batocera_find="label=${batocera_label} ${batocera_find}";
  fi;
fi;
if [ -n "${batocera_uuid}" ];
then
  set batocera_find="uuid=${batocera_uuid} ${batocera_find}";
fi;

# Host partition holding the image file, for the hook.
probe --set=batocera_host_uuid -u -q "(${grubfm_device})";
probe --set=batocera_host_label -l -q "(${grubfm_device})";
export batocera_img="${grubfm_path}";
export batocera_host_label;
lua ${prefix}/rules/img/batocera_encode.lua;

if [ "${batocera_verbose}" = "1" ];
then
  set batocera_console="vt.global_cursor_default=0";
else
  set batocera_console="console=tty3 quiet loglevel=0 vt.global_cursor_default=0";
fi;

echo $"Booting Batocera from ${grubfm_file} ...";
linux ${batocera_root}/boot/linux ${batocera_find} \
  rdinit=/grubfm-batocera-init \
  grubfm_img=${batocera_img} \
  grubfm_host_uuid=${batocera_host_uuid} \
  grubfm_host_label=${batocera_host_label} \
  grubfm_p1off=${batocera_p1off} grubfm_p1len=${batocera_p1len} \
  grubfm_p2off=${batocera_p2off} grubfm_p2len=${batocera_p2len} \
  ${batocera_console} ${batocera_extra};
# Every step must succeed: booting with a missing/broken initrd
# panics in the kernel (unknown-block(1,0)) with no hint here.
loopback -d hook;
if ! loopback hook ${prefix}/batocera-hook.xz;
then
  echo $"ERROR: cannot open ${prefix}/batocera-hook.xz";
  sleep 5;
  loopback -d loop;
  return;
fi;
if ! mkinitrd -c md_initrd ${batocera_root}/boot/initrd.gz;
then
  echo $"ERROR: mkinitrd create failed";
  sleep 5;
  loopback -d hook;
  loopback -d loop;
  return;
fi;
for hookfile in grubfm-batocera-init grubfm-loopsetup-x86_64 \
    grubfm-loopsetup-i386 grubfm-loopsetup-aarch64 \
    grubfm-ntfs-3g grubfm-exfat-fuse;
do
  if ! mkinitrd -a md_initrd (hook)/${hookfile} ${hookfile};
  then
    echo $"ERROR: mkinitrd add ${hookfile} failed";
    sleep 5;
    loopback -d hook;
    loopback -d loop;
    return;
  fi;
done;
if ! initrd (md_initrd);
then
  echo $"ERROR: initrd load failed";
  sleep 5;
  loopback -d hook;
  loopback -d loop;
  return;
fi;
boot;
