# Debian installer ISO (netinst/DVD) and derivatives (Devuan, Kali).
# Kernel/initrd under /install.amd (or /install.386); the graphical
# installer uses /install.amd/gtk/initrd.gz. debian-installer's
# iso-scan component scans host partitions, finds this ISO file and
# mounts it, so no iso path needs to be passed on the command line.
set icon="debian";
if test -f (loop)/install.amd/vmlinuz;
then
  set inst_dir="(loop)/install.amd";
else
  set inst_dir="(loop)/install.386";
fi;

menuentry $"Install ${distro}" --class $icon {
    linux ${inst_dir}/vmlinuz quiet;
    initrd ${inst_dir}/initrd.gz;
}
if test -f ${inst_dir}/gtk/initrd.gz;
then
  menuentry $"Graphical install ${distro}" --class $icon {
      linux ${inst_dir}/vmlinuz quiet;
      initrd ${inst_dir}/gtk/initrd.gz;
  }
fi;
menuentry $"Install ${distro} (expert mode)" --class $icon {
    linux ${inst_dir}/vmlinuz priority=low;
    initrd ${inst_dir}/initrd.gz;
}
