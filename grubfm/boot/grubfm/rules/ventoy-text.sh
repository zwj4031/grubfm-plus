# Ventoy text mode (official Ventoy grub.cfg/theme layer remedy for
# framebuffer stride flower-screen on some firmware): switch to
# console text mode before chainloading the Ventoy consumer.
set gfxpayload=text;
terminal_output console;
source ${prefix}/rules/ventoy.sh;
