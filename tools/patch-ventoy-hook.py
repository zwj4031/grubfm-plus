#!/usr/bin/env python3
"""Patch official ventoy.cpio hook lib so the cpio/dm img flow works on
ordinary disks, not only official Ventoy-layout disks.

Root cause (QEMU-verified 2026-12-31): vtoydump only accepts a disk with
the Ventoy MBR GUID at 0x180 and a 32MiB VTOYEFI partition 2; on any
other disk get_ventoy_disk_name returns "unknown" forever and the hook
hangs. Also vtoydm emits the dm table against partition 1 with chunk
sectors relative to partition 1 start, which breaks when the img file
lives on another partition / partition 1 is small.

Patches hook/ventoy-hook-lib.sh inside ventoy/hook.cpio.xz:
1. get_ventoy_disk_name: fall back to identifying the host disk by exact
   size from ventoy_os_param (offset 33, u64 LE), preferring an MBR GUID
   match at 0x180 when present.
2. check_usb_disk_ready: accept the disk itself (ordinary disks may have
   no partition 2).
3. create_ventoy_device_mapper: retarget dm table to the whole disk and
   add partition-1 start back to chunk sectors (absolute sectors).

Idempotent: exits 0 without changes if the marker is already present.
Usage: patch-ventoy-hook.py <path-to-ventoy.cpio>
"""
import os
import shutil
import subprocess
import sys
import tempfile

MARKER = "grubfm fallback: vtoydump only accepts"

OLD_GET = """get_ventoy_disk_name() {
    if [ "$VTOY_VLNK_BOOT" = "01" ]; then
        $VTOY_PATH/tool/vtoydump -t /ventoy/ventoy_os_param
    else
        line=$($VTOY_PATH/tool/vtoydump -f /ventoy/ventoy_os_param)
        if [ $? -eq 0 ]; then
            echo ${line%%#*}
        else    
            echo "unknown"
        fi
    fi
}"""

NEW_GET = """get_ventoy_disk_name() {
    if [ "$VTOY_VLNK_BOOT" = "01" ]; then
        $VTOY_PATH/tool/vtoydump -t /ventoy/ventoy_os_param
        return
    fi
    line=$($VTOY_PATH/tool/vtoydump -f /ventoy/ventoy_os_param)
    if [ $? -eq 0 ]; then
        echo ${line%%#*}
        return
    fi
    # grubfm fallback: vtoydump only accepts official Ventoy disk layout
    # (MBR GUID at 0x180 + 32MiB VTOYEFI p2). On ordinary disks identify
    # the host disk by exact size from os_param (offset 33, u64 LE),
    # preferring a GUID match at MBR 0x180 when present.
    vtSize=$($BUSYBOX_PATH/hexdump -v -s 33 -n 8 -e '8/1 "%d "' /ventoy/ventoy_os_param | $AWK '{v=0; for(i=8;i>=1;i--) v=v*256+$i; printf "%.0f", v}')
    vtGuid=$($BUSYBOX_PATH/hexdump -v -s 17 -n 16 -e '16/1 "%02x"' /ventoy/ventoy_os_param)
    vtFound=""
    vtCount=0
    for vtDev in /sys/class/block/*; do
        vtName=${vtDev##*/}
        case "$vtName" in loop*|ram*|sr*|dm-*|nbd*) continue;; esac
        [ -e "$vtDev/partition" ] && continue
        [ -e "$vtDev/size" ] || continue
        vtSectors=$($CAT "$vtDev/size")
        [ "$((vtSectors * 512))" = "$vtSize" ] || continue
        if [ -n "$vtGuid" ] && [ "$vtGuid" != "00000000000000000000000000000000" ]; then
            vtDiskGuid=$($BUSYBOX_PATH/dd if=/dev/$vtName bs=1 skip=384 count=16 2>/dev/null | $BUSYBOX_PATH/hexdump -v -e '16/1 "%02x"')
            if [ "$vtDiskGuid" = "$vtGuid" ]; then
                echo "/dev/$vtName"
                return
            fi
        fi
        vtFound="/dev/$vtName"
        vtCount=$((vtCount + 1))
    done
    if [ "$vtCount" = "1" ]; then
        echo "$vtFound"
    else
        echo "unknown"
    fi
}"""

OLD_READY = """check_usb_disk_ready() {
    if echo $1 | $EGREP -q "nvme|mmc|nbd"; then
        vtpart2=${1}p2
    else
        vtpart2=${1}2
    fi
    
    [ -e "${vtpart2}" ]
}"""

NEW_READY = """check_usb_disk_ready() {
    # grubfm: ordinary disks may have no partition 2; the disk itself
    # being present is enough (dm table uses whole-disk sectors).
    [ -e "$1" ]
}"""

OLD_DM = """    $VTOY_PATH/tool/vtoydm -p -f $VTOY_PATH/ventoy_image_map -d $1 > $VTOY_PATH/ventoy_dm_table"""

NEW_DM = """    $VTOY_PATH/tool/vtoydm -p -f $VTOY_PATH/ventoy_image_map -d $1 > $VTOY_PATH/ventoy_dm_table
    # grubfm: vtoydm emits chunk sectors relative to partition 1 start
    # with partition 1 as linear device (official Ventoy layout). Retarget
    # to the whole disk with absolute sectors so img files on any
    # partition work.
    vtDiskBase=${1##*/}
    vtP1Start=0
    if [ -e /sys/class/block/${vtDiskBase}p1/start ]; then
        vtP1Start=$($CAT /sys/class/block/${vtDiskBase}p1/start)
    elif [ -e /sys/class/block/${vtDiskBase}1/start ]; then
        vtP1Start=$($CAT /sys/class/block/${vtDiskBase}1/start)
    fi
    $AWK -v dev="$1" -v add="$vtP1Start" '{ if ($3 == "linear") { $4 = dev; $5 = $5 + add } print }' $VTOY_PATH/ventoy_dm_table > $VTOY_PATH/ventoy_dm_table.tmp && mv $VTOY_PATH/ventoy_dm_table.tmp $VTOY_PATH/ventoy_dm_table"""


def run(cmd, cwd=None, inp=None):
    subprocess.run(cmd, cwd=cwd, input=inp, check=True,
                   stdout=subprocess.DEVNULL if inp is None else None)


def main():
    cpio_path = os.path.abspath(sys.argv[1])
    tmp = tempfile.mkdtemp(prefix="vtoy-hook-patch-")
    try:
        root = os.path.join(tmp, "cpio")
        os.makedirs(root)
        with open(cpio_path, "rb") as f:
            subprocess.run(["cpio", "-idm", "--quiet"], cwd=root,
                           stdin=f, check=True)
        hook_xz = os.path.join(root, "ventoy", "hook.cpio.xz")
        hook = os.path.join(tmp, "hook")
        os.makedirs(hook)
        xz = subprocess.run(["xz", "-dc", hook_xz], check=True,
                            stdout=subprocess.PIPE)
        subprocess.run(["cpio", "-idm", "--quiet"], cwd=hook,
                       input=xz.stdout, check=True)
        lib = os.path.join(hook, "hook", "ventoy-hook-lib.sh")
        src = open(lib).read()
        if MARKER in src:
            print(f"patch-ventoy-hook: already patched {cpio_path}")
            return
        for old, new in ((OLD_GET, NEW_GET), (OLD_READY, NEW_READY),
                         (OLD_DM, NEW_DM)):
            if old not in src:
                sys.exit(f"patch-ventoy-hook: pattern not found in {lib}:\n{old[:80]}")
            src = src.replace(old, new, 1)
        open(lib, "w").write(src)
        # repack hook.cpio.xz, then ventoy.cpio (newc, preserve modes)
        listing = subprocess.run(["find", "."], cwd=hook, check=True,
                                 stdout=subprocess.PIPE).stdout
        packed = subprocess.run(["cpio", "-o", "-H", "newc", "--quiet"],
                                cwd=hook, input=listing, check=True,
                                stdout=subprocess.PIPE).stdout
        xz_out = subprocess.run(["xz", "-9", "-c"], input=packed,
                                check=True, stdout=subprocess.PIPE).stdout
        with open(hook_xz, "wb") as f:
            f.write(xz_out)
        listing = subprocess.run(["find", "."], cwd=root, check=True,
                                 stdout=subprocess.PIPE).stdout
        packed = subprocess.run(["cpio", "-o", "-H", "newc", "--quiet"],
                                cwd=root, input=listing, check=True,
                                stdout=subprocess.PIPE).stdout
        with open(cpio_path, "wb") as f:
            f.write(packed)
        print(f"patch-ventoy-hook: patched {cpio_path}")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
