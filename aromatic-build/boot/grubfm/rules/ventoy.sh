source ${prefix}/func.sh;

unset vtoy_mod_ok;
if insmod ventoy;
then
  set vtoy_mod_ok=1;
else
  echo "ventoy.mod failed to load, using legacy boot only.";
fi;
unset vtoy_rt_dev;
unset vtoy_rt_path;
# Runtime is embedded in the memdisk at /boot/ventoy (next to grubfm);
# prefer it so no external ventoy folder is needed. Fall back to a
# /ventoy folder at some partition root. The search is wrapped in an
# if-condition so a miss does not print a search.c error line.
# Prefer a runtime on a real partition: chainloading the EFI consumer
# from (memdisk) makes chain.mod build a bogus device path (it falls
# back to net resolve -> 'no server specified' on machines without a
# configured net device).  Embedded memdisk runtime is the fallback.
if [ -n "${vtoy_mod_ok}" ];
then
  if search --file -q -n --set=vtoy_rt_dev /ventoy/ventoy.cpio;
  then
    set vtoy_rt_path="(${vtoy_rt_dev})/ventoy";
  fi;
fi;
if [ -z "${vtoy_rt_path}" -a -n "${vtoy_mod_ok}" -a -f ${prefix}/../ventoy/ventoy.cpio ];
then
  regexp --set=1:vtoy_prefix_dev '^\(([^)]*)\)' "${prefix}";
  set vtoy_rt_dev="${vtoy_prefix_dev}";
  set vtoy_rt_path="(${vtoy_prefix_dev})/boot/ventoy";
fi;
unset vtoy_ext;
regexp --set=1:vtoy_ext '\.([^./]*)$' "${grubfm_path}";

# FreeBSD-family ISO (OPNsense/pfSense/FreeBSD dvd): the ISO has no
# \EFI\BOOT\BOOTX64.EFI (only /boot/loader.efi, BIOS El Torito only), so the
# ventoy UEFI command finds no bootfile and crashes (#UD in ventoy_x64.efi,
# QEMU-verified 2026-12-30, OPNsense 25.7). Do not feed it to ventoy on UEFI;
# fall through to the legacy menu below. On Legacy BIOS use the official
# Ventoy unix flow: vt_unix_* overrides (geom_ventoy.ko as /COPYRIGHT,
# loader.conf rewrite) + ipxe.krn virtual CD.
unset vtoy_freebsd;
if [ "${vtoy_ext}" = "iso" ];
then
  loopback vtloop "${grubfm_file}";
  if [ -f (vtloop)/boot/kernel/kernel ];
  then
    set vtoy_freebsd=1;
  fi;
  loopback -d vtloop;
fi;

if [ -n "${vtoy_freebsd}" -a -n "${vtoy_rt_dev}" -a "${grub_platform}" != "efi" ];
then
  echo "FreeBSD-family ISO, booting via Ventoy unix flow (Legacy) ...";
  set vtoy_path="${vtoy_rt_path}";
  set ventoy_fs_probe=iso9660;
  set vt_chosen_name="${grubfm_name}";
  set chosen_path="${grubfm_path}";
  set ventoy_compatible=NO;
  export vtoy_path;
  export ventoy_fs_probe;
  export vt_chosen_name;
  export chosen_path;
  export ventoy_compatible;
  loopback loop "${grubfm_file}";
  unset vt_freebsd_ver;
  vt_unix_parse_freebsd_ver_elf (loop)/boot/kernel/kernel 64 vt_freebsd_ver;
  # ventoy_unix.cpio ships geom_ventoy.ko per distro/version. OPNsense 25.7
  # is FreeBSD 14.3: the pfSense 14.x ko panics in M_VENTOY on its kernel,
  # the FreeBSD 14.x ko loads (QEMU Legacy, 2026-12-30).
  set vt_ko_distro=FreeBSD;
  if [ -f (loop)/etc/pfSense_version ];
  then
    set vt_ko_distro=pfSense;
  fi;
  vt_unix_reset;
  vt_img_sector "${grubfm_file}";
  loopback vtunix "${vtoy_rt_path}/ventoy_unix.cpio";
  vt_unix_replace_ko /COPYRIGHT "(vtunix)/ventoy_unix/${vt_ko_distro}/geom_ventoy_ko/${vt_freebsd_ver}/64/geom_ventoy.ko.xz";
  vt_unix_replace_conf FreeBSD "${grubfm_file}";
  loopback -d vtunix;
  loopback -d loop;
  vt_unix_chain_data "${grubfm_file}";
  if [ -n "${vtoy_chain_mem_addr}" ];
  then
    linux16 "${vtoy_rt_path}/ipxe.krn" "mem:${vtoy_chain_mem_addr}:size:${vtoy_chain_mem_size}";
    boot;
  fi;
  echo "Ventoy unix flow failed, falling back to legacy boot ...";
elif [ -n "${vtoy_freebsd}" -a "${grub_platform}" = "efi" ];
then
  echo "FreeBSD-family ISO has no EFI bootfile; ventoy UEFI cannot boot it.";
  echo "Use Legacy BIOS boot for this ISO, or the legacy menu below.";
fi;

# Linux .img (OpenWrt/Batocera): official Ventoy does NOT raw-chain these.
# The EFI virtual disk disappears once the Linux kernel takes over, so the
# kernel cannot find its root partition. Official flow injects the ventoy
# cpio hook (rdinit=/vtoy/vtoy, device-mapper over the image file chunks)
# and configfiles the grub.cfg/syslinux.cfg inside the image. Mirror
# ventoy grub.cfg ventoy_img_openwrt / ventoy_img_batocera here; generic
# .img/.vhd still go through the ventoy command raw-disk path below.
unset vtoy_img_os;
if [ "${vtoy_ext}" = "img" ];
then
  loopback vtimghd "${grubfm_file}";
  # OpenWrt combined img: p1 FAT "kernel" with /boot/vmlinuz + grub.cfg,
  # p2 rootfs may be squashfs/ext4/f2fs (f2fs unreadable by GRUB, so the
  # /etc/openwrt_version check alone misses f2fs variants -> raw chain ->
  # kernel root=PARTUUID lands on host disk, F2FS magic mismatch spam).
  if [ -f (vtimghd,2)/etc/openwrt_version -o -f (vtimghd,1)/boot/vmlinuz ];
  then
    set vtoy_img_os=openwrt;
  elif [ -f (vtimghd,1)/boot/batocera-boot.conf -o -f (vtimghd,1)/boot/linux ];
  then
    set vtoy_img_os=batocera;
  else
    unset vtoy_img_label;
    if [ -n "${vtoy_mod_ok}" ];
    then
      vt_get_fs_label (vtimghd,1) vtoy_img_label;
    fi;
    if [ "${vtoy_img_label}" = "BATOCERA" ];
    then
      set vtoy_img_os=batocera;
    elif [ "${vtoy_img_label}" = "kernel" -a -f (vtimghd,1)/boot/grub/grub.cfg ];
    then
      set vtoy_img_os=openwrt;
    fi;
  fi;
  # filename hint as last resort (openwrt/immortalwrt/batocera in name)
  if [ -z "${vtoy_img_os}" ];
  then
    if regexp -i 'openwrt|immortalwrt' "${grubfm_name}";
    then
      set vtoy_img_os=openwrt;
    elif regexp -i 'batocera' "${grubfm_name}";
    then
      set vtoy_img_os=batocera;
    fi;
  fi;
  if [ -z "${vtoy_img_os}" ];
  then
    loopback -d vtimghd;
  fi;
fi;
# Linux img via official Ventoy cpio/dm hook. The hook hang on ordinary
# disks was root-caused 2026-12-31: vtoydump only identifies official
# Ventoy-layout disks (MBR GUID + 32MiB VTOYEFI p2) and vtoydm emits
# partition-1-relative dm tables; tools/patch-ventoy-hook.py patches the
# embedded ventoy.cpio hook lib for ordinary disks (size/GUID disk
# identification + whole-disk dm table). QEMU-verified: OpenWrt img on a
# plain GPT disk (ESP p1, img on FAT p2) boots to console via dm.
if [ -n "${vtoy_img_os}" -a -n "${vtoy_rt_dev}" ];
then
  echo "Booting ${grubfm_file} via ventoy dm hook (${vtoy_img_os}) ...";
  set vtoy_path="${vtoy_rt_path}";
  export vtoy_path;
  set ventoy_busybox_ver=64;
  if [ "${grub_cpu}" = "i386" ];
  then
    set ventoy_busybox_ver=32;
  fi;
  unset vtoy_img_plugin;
  unset vtoy_plugin_path;
  unset vt_dm_ko;
  unset vt_dax_ko;
  unset vtoy_img_failed;
  # Check dm-module availability BEFORE vt_img_sector: chunk probing
  # on an unsupported host fs prints a raw ventoy_cmd error, and if
  # dm cannot run anyway (old snapshot kernel with no matching
  # dm-mod.ko anywhere) we must fall back cleanly without that noise.
  if [ "${vtoy_img_os}" = "openwrt" ];
  then
    unset vt_dir_name;
    vt_fs_enum_1st_dir (vtimghd,2) /lib/modules/ vt_dir_name;
    if [ -f (vtimghd,2)/lib/modules/${vt_dir_name}/dm-mod.ko ];
    then
      set vt_dm_ko="(vtimghd,2)/lib/modules/${vt_dir_name}/dm-mod.ko";
      if [ -f (vtimghd,2)/lib/modules/${vt_dir_name}/dax.ko ];
      then
        set vt_dax_ko="(vtimghd,2)/lib/modules/${vt_dir_name}/dax.ko";
      fi;
    elif [ -f ${prefix}/openwrt-dm/${vt_dir_name}/dm-mod.ko ];
    then
      set vt_dm_ko="${prefix}/openwrt-dm/${vt_dir_name}/dm-mod.ko";
      if [ -f ${prefix}/openwrt-dm/${vt_dir_name}/dax.ko ];
      then
        set vt_dax_ko="${prefix}/openwrt-dm/${vt_dir_name}/dax.ko";
      fi;
    else
      # Official ventoy_openwrt.xz plugin is bundled in the runtime
      # (memdisk); a copy on the image partition overrides it.  Only
      # use it when it carries dm-mod for this exact kernel, else the
      # hook would fail mid-boot instead of falling back here.
      if [ -f (${grubfm_device})/ventoy/ventoy_openwrt.xz ];
      then
        set vtoy_plugin_path="(${grubfm_device})/ventoy/ventoy_openwrt.xz";
      elif [ -f ${vtoy_rt_path}/ventoy_openwrt.xz ];
      then
        set vtoy_plugin_path="${vtoy_rt_path}/ventoy_openwrt.xz";
      fi;
      if [ -n "${vtoy_plugin_path}" ];
      then
        loopback -d vtplugin;
        if loopback vtplugin "${vtoy_plugin_path}";
        then
          if [ -f (vtplugin)/ventoy_openwrt/${vt_dir_name}/64/dm-mod.ko -o -f (vtplugin)/ventoy_openwrt/${vt_dir_name}/generic/dm-mod.ko ];
          then
            set vtoy_img_plugin=1;
          fi;
          loopback -d vtplugin;
        fi;
      fi;
      if [ -z "${vtoy_img_plugin}" ];
      then
        echo "No dm-mod.ko for kernel ${vt_dir_name} (img/plugin);";
        echo "ventoy dm unavailable, using grubfm hook ...";
        set vtoy_img_failed=1;
      fi;
    fi;
    if [ -z "${vtoy_img_failed}" ];
    then
      if vt_img_check_range "${grubfm_file}";
      then
        echo "OpenWrt img range ok";
      else
        echo "IMG file need processed (ventoy_openwrt doc); falling back ...";
        set vtoy_img_failed=1;
      fi;
    fi;
  fi;
  if [ -z "${vtoy_img_failed}" ];
  then
    # Chunk list for the image file on its host partition.  Wrapped
    # in an if so a failure (unsupported host fs/fragmentation)
    # falls back cleanly instead of printing a raw ventoy_cmd error.
    if vt_img_sector "${grubfm_file}";
    then
      vt_img_part_info (vtimghd);
      vt_img_extra_initrd_reset;
      if [ -n "${vt_dm_ko}" ];
      then
        vt_img_extra_initrd_append "${vt_dm_ko}";
        if [ -n "${vt_dax_ko}" ];
        then
          vt_img_extra_initrd_append "${vt_dax_ko}";
        fi;
      fi;
    else
      echo "Cannot map image chunks on this host partition;";
      echo "ventoy dm unavailable, using grubfm hook ...";
      set vtoy_img_failed=1;
    fi;
  fi;
  if [ -z "${vtoy_img_failed}" ];
  then
    vt_load_cpio "${vtoy_rt_path}" "${grubfm_path}" "(${grubfm_device})" "busybox=${ventoy_busybox_ver}";
    vt_trailer_cpio "(${grubfm_device})" "${grubfm_path}" noinit;
    if [ -n "${vtoy_img_plugin}" ];
    then
      vt_img_extra_initrd_append "${vtoy_plugin_path}";
    fi;
    if [ -f ${prefix}/vtoy-aromatic.marker -a "${vtoy_img_os}" = "openwrt" ];
    then
      # Aromatic GRUB has the linux-args hook: boot opts + initrd
      # injection fire inside the img's own grub config. Batocera uses
      # the manual path below on both lines: syslinux_configfile loses
      # prefix and fails to load the kernel (QEMU 2026-12-31).
      vt_set_boot_opt rdinit=/vtoy/vtoy ventoyos=${vtoy_img_os};
      vt_img_hook_root;
      set root=(vtimghd,1);
      configfile (vtimghd,1)/boot/grub/grub.cfg;
      vt_img_unhook_root;
      vt_unset_boot_opt;
    else
      # Original-line GRUB has no linux-args hook (shim no-op), so load
      # kernel/initrd manually with the same injection the hook would do:
      # ventoy cpio (mem:) + partition table cpio + dm modules.
      if [ "${vtoy_img_os}" = "openwrt" ];
      then
        linux (vtimghd,1)/boot/vmlinuz root=/dev/ventoy2 rootwait console=tty1 rdinit=/vtoy/vtoy ventoyos=openwrt;
        if [ -n "${vt_dm_ko}" -a -n "${vt_dax_ko}" ];
        then
          initrd mem:${ventoy_cpio_addr}:size:${ventoy_cpio_size} ${vtoy_img_part_file} newc:dm-mod.ko:${vt_dm_ko} newc:dax.ko:${vt_dax_ko};
        elif [ -n "${vt_dm_ko}" ];
        then
          initrd mem:${ventoy_cpio_addr}:size:${ventoy_cpio_size} ${vtoy_img_part_file} newc:dm-mod.ko:${vt_dm_ko};
        else
          initrd mem:${ventoy_cpio_addr}:size:${ventoy_cpio_size} ${vtoy_img_part_file} newc:ventoy_openwrt.xz:${vtoy_plugin_path};
        fi;
        boot;
      else
        linux (vtimghd,1)/boot/linux label=BATOCERA console=tty1 rdinit=/vtoy/vtoy ventoyos=batocera;
        initrd (vtimghd,1)/boot/initrd.gz mem:${ventoy_cpio_addr}:size:${ventoy_cpio_size} ${vtoy_img_part_file};
        boot;
      fi;
    fi;
  fi;
  loopback -d vtimghd;
  echo "ventoy dm hook returned, falling back to legacy boot ...";
elif [ -n "${vtoy_img_os}" ];
then
  echo "Linux img (${vtoy_img_os}) but no ventoy runtime; legacy boot ...";
  loopback -d vtimghd;
fi;
if [ "${vtoy_ext}" = "vhdx" ];
then
  if [ ! -f ${prefix}/vtoy-aromatic.marker ];
  then
    echo "vhdx via ventoy: original-line GRUB chainloader aborts with";
    echo "unaligned pointer on the vhdboot template (QEMU 2026-12-31);";
    echo "Aromatic line works. Falling back to legacy boot here.";
    set vtoy_img_os=vhdx-orig-unsupported;
  fi;
fi;
if [ -n "${vtoy_rt_dev}" -a -z "${vtoy_img_os}" -a -z "${vtoy_freebsd}" ];
then
  # One-command ventoy engine works on both: EFI chainloads the
  # ventoy_*.efi consumer, Legacy BIOS (i386-pc) hands the chain data
  # to ipxe.krn via linux16 (official Ventoy legacy INT13 virtual CD).
  # Any failure (incl. UEFI-only ISO without El Torito on BIOS)
  # returns here and falls through to grubfm native boot below.
  # (Linux img dm hook and FreeBSD unix flow above keep their flows.)
  echo "Ventoy runtime: ${vtoy_rt_path}";
  if [ "${grub_platform}" = "efi" ];
  then
    echo "Booting ${grubfm_file} via ventoy (EFI) ...";
  else
    echo "Booting ${grubfm_file} via ventoy (Legacy BIOS) ...";
  fi;
  ventoy --runtime=${vtoy_rt_path} "${grubfm_file}";
  echo "ventoy failed, falling back to legacy boot ...";
fi;
if [ -z "${vtoy_rt_dev}" ];
then
  echo "Ventoy runtime not found, falling back to legacy boot ...";
fi;
loopback -d vtimghd;
loopback -d vtloop;
set wim_count=0;
unset src;
echo "Legacy boot: ${grubfm_file}";
sleep 1;
if [ "${vtoy_ext}" = "iso" ];
then
  # loop_detect.sh probes (loop)/...; the ventoy path never created
  # that device, so without this the probe parses as a network
  # device ("no server specified").  Create it, detect, drop it.
  loopback -d loop;
  loopback loop "${grubfm_file}";
  source ${prefix}/rules/iso/loop_detect.sh;
  # loop_detect only registers a menuentry; in this fallback path we
  # must actually boot what it found instead of returning to menu.
  if [ -n "${src}" ];
  then
    echo "Booting ${distro} from ISO (grubfm native) ...";
    configfile ${prefix}/distro/${src}.sh;
  elif [ "${wim_count}" -ge 1 ];
  then
    echo "Booting Windows PE from ISO (grubfm native) ...";
    export do_list=1;
    lua ${prefix}/rules/iso/winpe.lua;
  fi;
  loopback -d loop;
elif [ "${vtoy_ext}" = "img" ];
then
  source ${prefix}/rules/img/batocera_test.sh;
  if [ "${grubfm_test}" = "1" ];
  then
    source ${prefix}/rules/img/batocera.sh;
  else
    source ${prefix}/rules/img/openwrt_test.sh;
    if [ "${grubfm_test}" = "1" ];
    then
      source ${prefix}/rules/img/openwrt.sh;
    else
      source ${prefix}/rules/img/hdd.sh;
    fi;
  fi;
elif [ "${vtoy_ext}" = "wim" ];
then
  source ${prefix}/rules/wim/wimboot.sh;
elif [ "${vtoy_ext}" = "vhd" -o "${vtoy_ext}" = "vhdx" ];
then
  source ${prefix}/rules/vhd/ntboot.sh;
fi;
# The ISO fallback above may have handed over to a distro boot or
# the WIM list menu; only report "returned" when nothing took over.
if [ "${vtoy_ext}" != "iso" -o \( -z "${src}" -a "${wim_count}" -lt 1 \) ];
then
  echo "Legacy boot returned, press ESC to return.";
  sleep --interruptible 10;
fi;
