# Grub2-FileManager
# Copyright (C) 2016,2017,2018,2019,2020  A1ive.
#
# Grub2-FileManager is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# Grub2-FileManager is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with Grub2-FileManager.  If not, see <http://www.gnu.org/licenses/>.

source ${prefix}/func.sh;

if ! regexp '^hd.*' "${grubfm_device}";
then
  set grubfm_test=0;
  return;
fi;

function iso_detect {
  unset icon;
  unset distro;
  unset src;
  unset linux_extra;
  probe --set=rootuuid -u "(${grubfm_device})";
  export rootuuid;
  probe --set=looplabel -q --label (loop);
  export looplabel;
  probe --set=loopuuid -u (loop);
  export loopuuid;
  set win_prefix=(loop)/sources/install;
  set w64_prefix=(loop)/x64/sources/install;
  set w32_prefix=(loop)/x86/sources/install;
  if [ -f (loop)/sources/boot.wim -a \
       -f ${win_prefix}.wim -o -f ${win_prefix}.esd -o -f ${win_prefix}.swm ];
  then
    export linux_extra=" ";
    export icon=nt6;
    export distro="Windows";
    export src=win;
    return;
  fi;
  if [ -f (loop)/x64/sources/boot.wim -a \
    -o -f ${w64_prefix}.wim -o -f ${w64_prefix}.esd -o -f ${w64_prefix}.swm ];
  then
    export linux_extra=" ";
    export icon=nt6;
    export distro="Windows";
    export src=win;
    return;
  fi;
  if [ -f (loop)/x86/sources/boot.wim -a \
    -o -f ${w32_prefix}.wim -o -f ${w32_prefix}.esd -o -f ${w32_prefix}.swm ];
  then
    export linux_extra=" ";
    export icon=nt6;
    export distro="Windows";
    export src=win;
    return;
  fi;
  # Do not -f test the (install) default: that device only exists
  # after loopback in winpe.lua, and probing an unknown device name
  # parses as a network device ("no server specified").
  if [ -z "${grubfm_startpebat}" ];
  then
    export grubfm_startpebat="(install)/silent.bat";
  fi;
  lua ${prefix}/rules/iso/winpe.lua;
  if [ ${wim_count} -ge 1 ];
  then
    export icon=nt6;
    export distro="Windows PE";
    menuentry $"Boot ${distro} From ISO" --class ${icon} {
      loopback -d loop;
      loopback loop "${grubfm_file}";
      export do_list=1;
      lua ${prefix}/rules/iso/winpe.lua;
    }
  fi;
  if [ -f (loop)/WIN51 -a "${grub_platform}" != "efi" ];
  then
    export linux_extra=" ";
    export icon=nt5;
    export distro="Windows XP";
    export src=winxp;
    return;
  fi;
  if [ -d (loop)/casper ];
  then
    export linux_extra="iso-scan/filename=${grubfm_path}";
    # Linux Mint is casper-based like Ubuntu; its preseed file (and the
    # volume label, e.g. "Linux Mint 22.1 Cinnamon 64-bit") tells it apart.
    unset is_mint;
    if [ -f (loop)/preseed/linuxmint.seed -o -f (loop)/preseed/mint.seed ];
    then
      set is_mint=1;
    fi;
    if regexp '[Ll]inux [Mm]int' "${looplabel}";
    then
      set is_mint=1;
    fi;
    if [ "${is_mint}" = "1" ];
    then
      export icon=ubuntu;
      export distro="Linux Mint";
      export src=mint;
    else
      export icon=ubuntu;
      export distro="Ubuntu";
      export src=ubuntu;
    fi;
    return;
  fi;
  if [ -d (loop)/manjaro ];
  then
    # Manjaro live media: squashfs images under /manjaro/x86_64, kernel in
    # /boot. Its initramfs (archiso fork) finds the ISO file via
    # img_dev/img_loop and the live images via misobasedir/misolabel.
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} misobasedir=manjaro misolabel=${looplabel}";
    export icon=manjaro;
    export distro="Manjaro";
    export src=manjaro;
    return;
  fi;
  if [ -f (loop)/.alpine-release -a -d (loop)/apks ];
  then
    # Alpine diskless boot needs the apks repository and modloop from the
    # boot media; distro/alpine.sh patches the initramfs init so the ISO
    # file is loop-mounted at /media/cdrom before the stock init runs.
    export linux_extra="grubfm_uuid=${rootuuid} grubfm_iso=${grubfm_path}";
    export icon=gnu-linux;
    export distro="Alpine Linux";
    export src=alpine;
    return;
  fi;
  if [ -f (loop)/boot.cfg -a -f (loop)/mboot.c32 ];
  then
    # VMware ESXi installer: boot.cfg + mboot.c32/mboot.efi at ISO root.
    export linux_extra=" ";
    export icon=gnu-linux;
    export distro="VMware ESXi";
    export src=esxi;
    return;
  fi;
  if [ -d (loop)/arch ];
  then
    if [ -f (loop)/boot/vmlinuz_x86_64 ];
    then
      export linux_extra="iso_loop_dev=/dev/disk/by-uuid/${rootuuid} iso_loop_path=${grubfm_path}";
    else
      export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} archisolabel=${looplabel}";
    fi;
    export icon=archlinux;
    export distro="Arch Linux";
    export src=archlinux;
    return;
  fi;
  if [ -d (loop)/parabola ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} parabolaisolabel=${looplabel}";
    export icon=archlinux;
    export distro="Parabola";
    export src=parabola;
    return;
  fi;
  if [ -d (loop)/blackarch ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} archisolabel=${looplabel}";
    export icon=archlinux;
    export distro="BlackArch";
    export src=blackarch;
    return;
  fi;
  if [ -d (loop)/hyperbola ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} hyperisolabel=${looplabel}";
    export icon=archlinux;
    export distro="Hyperbola";
    export src=hyper;
    return;
  fi;
  if [ -d (loop)/kdeos ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} kdeisolabel=${looplabel}";
    export icon=kaos;
    export distro="KaOS";
    export src=kaos;
    return;
  fi;
  if [ -d (loop)/chakra ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} chakraisolabel=${looplabel}";
    export icon=chakra;
    export distro="Chakra";
    export src=chakra;
    return;
  fi;
  if [ -d (loop)/siduction ];
  then
    export linux_extra="fromiso=${grubfm_path}";
    export icon=siduction;
    export distro="siduction";
    export src=siduction;
    return;
  fi;
  if [ -f (loop)/sysrcd.dat ];
  then
    export linux_extra="isoloop=${grubfm_path}";
    export icon=gentoo;
    export distro="System Rescue CD";
    export src=sysrcd;
    return;
  fi;
  if [ -d (loop)/sysresccd ];
  then
    export linux_extra="img_dev=/dev/disk/by-uuid/${rootuuid} img_loop=${grubfm_path} archisolabel=${looplabel}";
    export icon=archlinux;
    export distro="System Rescue CD";
    export src=sysresccd;
    return;
  fi;
  if [ -d (loop)/proxmox ];
  then
    export linux_extra="grubfm_path=${grubfm_path}";
    export icon=debian;
    export distro="Proxmox";
    export src=proxmox;
    return;
  fi;
  if [ -f (loop)/veket*.sfs ];
  then
    export linux_extra="grubfm_path=${grubfm_path}";
    export icon=slackware;
    export distro="Veket";
    export src=veket;
    return;
  fi;
  if [ -f (loop)/ipfire*.media ];
  then
    export linux_extra="bootfromiso=${grubfm_path}";
    export icon=ipfire;
    export distro="IPFire";
    export src=ipfire;
    return;
  fi;
  if [ -f (loop)/isolinux/vmlinuz -a -f (loop)/isolinux/initrd.gz -a -f (loop)/livecd.sqfs ];
  then
    export linux_extra="root=UUID=${rootuuid} isoboot=${grubfm_path}";
    export icon=pclinuxos;
    export distro="PCLinuxOS";
    export src=pclinuxos;
    return;
  fi;
  if [ -f (loop)/livecd.squashfs ];
  then
    export linux_extra="isoboot=${grubfm_path} root=live:LABEL=${looplabel} iso-scan/filename=${grubfm_path}";
    export icon=gnu-linux;
    export distro="Calculate Linux";
    export src=calculate;
    return;
  fi;
  if [ -f (loop)/kernel -a -f (loop)/initrd.img -a -f (loop)/system.sfs ];
  then
    export linux_extra="iso-scan/filename=${grubfm_path}";
    export icon=android;
    export distro="Android-x86";
    export src=android;
    return;
  fi;
  if [ -d (loop)/porteus ];
  then
    export linux_extra="from=${grubfm_path}";
    export icon=porteus;
    export distro="Porteus";
    export src=porteus;
    return;
  fi;
  if [ -d (loop)/slax ];
  then
    export linux_extra="from=${grubfm_path}";
    export icon=slax;
    export distro="Slax";
    export src=slax;
    return;
  fi;
  if [ -d (loop)/wifislax ];
  then
    export linux_extra="from=${grubfm_path}";
    export icon=wifislax;
    export distro="Wifislax";
    export src=wifislax;
    return;
  fi;
  if [ -d (loop)/wifislax64 ];
  then
    export linux_extra="livemedia=/dev/disk/by-uuid/${rootuuid}:${grubfm_path}";
    export icon=wifislax;
    export distro="Wifislax64";
    export src=wifislax;
    return;
  fi;
  if [ -d (loop)/wifiway ];
  then
    export linux_extra="from=${grubfm_path}";
    export icon=wifislax;
    export distro="Wifiway";
    export src=wifislax;
    return;
  fi;
  if [ -d (loop)/pmagic ];
  then
    export linux_extra="iso_filename=${grubfm_path}";
    export icon=pmagic;
    export distro="Parted Magic";
    export src=pmagic;
    return;
  fi;
  if [ -d (loop)/ploplinux ];
  then
    export linux_extra="iso_filename=${grubfm_path}";
    export icon=gnu-linux;
    export distro="Plop Linux";
    export src=plop;
    return;
  fi;
  if [ -d (loop)/liveslak ];
  then
    export linux_extra="livemedia=scandev:${grubfm_path}";
    export icon=slackware;
    export distro="Slackware Live";
    export src=liveslack;
    return;
  fi;
  if [ -d (loop)/antiX ];
  then
    export linux_extra="fromiso=${grubfm_path} from=hd,usb";
    export icon=debian;
    export distro="antiX";
    export src=antix;
    return;
  fi;
  if [ -d (loop)/live ];
  then
    export linux_extra="findiso=${grubfm_path}";
    export icon=debian;
    # LMDE (Linux Mint Debian Edition) is a Debian live image.
    if regexp '[Ll]inux [Mm]int' "${looplabel}";
    then
      export distro="Linux Mint (LMDE)";
    else
      export distro="Debian";
    fi;
    export src=debian;
    return;
  fi;
  if [ -f (loop)/install.amd/vmlinuz -o -f (loop)/install.386/vmlinuz ];
  then
    # Debian installer (netinst/DVD) and derivatives: no /live directory,
    # kernel+initrd under /install.amd. d-i's iso-scan component finds
    # and mounts the ISO file on the host partition by itself.
    export linux_extra=" ";
    export icon=debian;
    if regexp '[Dd]evuan' "${looplabel}";
    then
      export distro="Devuan";
    elif regexp '[Kk]ali' "${looplabel}";
    then
      export distro="Kali Linux";
    else
      export distro="Debian";
    fi;
    export src=debian-installer;
    return;
  fi;
  if [ -f (loop)/syslinux/alt0/vmlinuz -a -f (loop)/syslinux/alt0/full.cz ];
  then
    export linux_extra="automatic=method:disk,uuid:${rootuuid},directory:${grubfm_path}";
    export icon=gnu-linux;
    export distro="ALT Linux";
    export src=alt;
    return;
  fi;
  if [ -d (loop)/austrumi ];
  then
    export linux_extra="sr=${grubfm_path}";
    export icon=slackware;
    export distro="Austrumi";
    export src=austrumi;
    return;
  fi;
  if [ -f (loop)/isolinux/gentoo -o -f (loop)/isolinux/gentoo64 ];
  then
    export linux_extra="isoboot=${grubfm_path}";
    export icon=gentoo;
    export distro="Gentoo";
    export src=gentoo;
    return;
  fi;
  if [ -f (loop)/isolinux/pentoo ];
  then
    export linux_extra="isoboot=${grubfm_path}";
    export icon=gentoo;
    export distro="Pentoo";
    export src=pentoo;
    return;
  fi;
  if [ -f (loop)/boot/sabayon ];
  then
    export linux_extra="isoboot=${grubfm_path}";
    export icon=sabayon;
    export distro="Sabayon";
    export src=sabayon;
    return;
  fi;
  if [ -f (loop)/boot/core.gz -o -f (loop)/boot/corepure64.gz ];
  then
    export linux_extra="iso=UUID=${rootuuid}${grubfm_path}";
    export icon=gnu-linux;
    export distro="TinyCore";
    export src=tinycore;
    return;
  fi;
  # RHEL-family install/live media (Rocky, AlmaLinux, CentOS Stream, RHEL,
  # Oracle Linux) share the Fedora layout (LiveOS and/or images/pxeboot,
  # .discinfo at the root); the volume label carries the real name, e.g.
  # "Rocky-9-9-x86_64-dvd", "AlmaLinux-9.6-x86_64-dvd", "CentOS-Stream-9".
  # Name them correctly instead of calling everything Fedora. Anaconda
  # finds the ISO file via iso-scan/filename and its stage2 via the label.
  if [ -f (loop)/.discinfo -o -d (loop)/LiveOS -o -f (loop)/images/pxeboot/vmlinuz ];
  then
    unset rhel_name;
    if regexp '^[Rr]ocky' "${looplabel}";
    then
      set rhel_name="Rocky Linux";
    elif regexp '^[Aa]lma' "${looplabel}";
    then
      set rhel_name="AlmaLinux";
    elif regexp '^[Cc]ent[Oo][Ss]' "${looplabel}";
    then
      set rhel_name="CentOS";
    elif regexp '^RHEL' "${looplabel}";
    then
      set rhel_name="Red Hat Enterprise Linux";
    elif regexp '^OL-' "${looplabel}";
    then
      set rhel_name="Oracle Linux";
    fi;
    if [ -n "${rhel_name}" ];
    then
      export linux_extra="root=live:CDLABEL=${looplabel} iso-scan/filename=${grubfm_path} inst.stage2=hd:LABEL=${looplabel}";
      export icon=fedora;
      export distro="${rhel_name}";
      export src=rhel;
      return;
    fi;
  fi;
  if [ -d (loop)/LiveOS -a -f (loop)/boot/vmlinuz ];
  then
    if regexp '^[Vv]oid' "${looplabel}";
    then
      # Void live: dracut image, kernel in /boot, squashfs in /LiveOS.
      export linux_extra="root=live:CDLABEL=${looplabel} iso-scan/filename=${grubfm_path}";
      export icon=gnu-linux;
      export distro="Void Linux";
      export src=void;
      return;
    fi;
  fi;
  if [ -f (loop)/boot/*/loader/linux -a -d (loop)/LiveOS ];
  then
    export linux_extra="root=live:CDLABEL=${looplabel} iso-scan/filename=${grubfm_path}";
    export icon=opensuse;
    export distro="openSUSE";
    export src=suse64;
    return;
  fi;
  if [ -d (loop)/LiveOS ];
  then
    export linux_extra="root=live:CDLABEL=${looplabel} iso-scan/filename=${grubfm_path}";
    export icon=fedora;
    export distro="Fedora";
    export src=fedora;
    return;
  fi;
  if [ -f (loop)/images/pxeboot/vmlinuz ];
  then
    export linux_extra="inst.stage2=hd:LABEL=${looplabel} iso-scan/filename=${grubfm_path}";
    export icon=fedora;
    export distro="Fedora";
    export src=fedora;
    return;
  fi;
  if [ -f (loop)/boot/isolinux/minirt.gz ];
  then
    export linux_extra="bootfrom=/dev/*${grubfm_path}";
    export icon=knoppix;
    export distro="Knoppix";
    export src=knoppix;
    return;
  fi;
  if [ -f (loop)/boot/kernel/kernel ];
  then
    # pfSense/OPNsense installer ISOs are FreeBSD live images; only the
    # volume label (e.g. "pfSense", "OPNsense_Install") tells them apart
    # from a stock FreeBSD disc.
    if regexp '[Pp]f[Ss]ense' "${looplabel}";
    then
      export linux_extra="${grubfm_file}";
      export icon=freebsd;
      export distro="pfSense";
      export src=pfsense;
      return;
    fi;
    if regexp '[Oo][Pp][Nn][Ss][Ee][Nn][Ss][Ee]' "${looplabel}";
    then
      export linux_extra="${grubfm_file}";
      export icon=freebsd;
      export distro="OPNsense";
      export src=pfsense;
      return;
    fi;
  fi;
  if [ -f (loop)/boot/kernel/kernel* -o -f (loop)/boot/kernel/kfreebsd.gz ];
  then
    export linux_extra="${grubfm_file}";
    export icon=freebsd;
    export distro="FreeBSD";
    export src=freebsd;
    return;
  fi;
  if [ -f (loop)/boot/grub/k-x86 -o -f (loop)/boot/grub/k-x86_64 ];
  then
    export linux_extra="isoloop=${grubfm_path}";
    export icon=gentoo;
    export distro="Kaspersky Rescue Disk";
    export src=krd;
    return;
  fi;
}

echo $"Detecting ISO type ...";
iso_detect;
if [ -n "${src}" ];
then
  menuentry $"Boot ${distro} From ISO" --class ${icon} {
    loopback -d loop;
    loopback loop "${grubfm_file}";
    configfile ${prefix}/distro/${src}.sh;
  }
  if [ "${src}" = "win" ];
  then
    source ${prefix}/rules/iso/buildpe.sh;
  fi;
fi;
