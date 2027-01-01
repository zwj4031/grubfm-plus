set lang=en_US;
# keep gfxterm: switching to console collapses GOP on some firmware -> PE black screen
loopback wimboot ${prefix}/wimboot.xz;
wimboot --rawwim --testmode=no \
        @:bootmgfw.efi:(wimboot)/bootmgfw.efi \
        @:boot.wim:"${grubfm_file}";
