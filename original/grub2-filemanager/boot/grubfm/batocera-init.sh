#!/bin/ash
# Grub2-FileManager - Batocera .img boot hook
#
# This script is packed into batocera-hook.cpio and appended to
# Batocera's own initrd.gz by rules/img/batocera.sh.  The kernel is
# told rdinit=/grubfm-batocera-init, so this runs as PID 1 before
# Batocera's /init.
#
# Batocera's init only knows how to mount a real block device
# (dev=/label=/uuid=) as /boot_root, and its share logic assumes
# the userdata partition is the next partition after the boot
# partition.  A lazy-pack .img file is neither, so here we:
#   1. mount the host partition that holds the .img file,
#   2. loop-mount partition 1 of the image (offset/sizelimit),
#      which becomes /dev/loop0,
#   3. loop-mount partition 2 of the image, /dev/loop1,
#   4. exec Batocera's original /init, which then finds the boot
#      partition by uuid/label/dev and the share partition as
#      loop0+1 = loop1.  Writes to /userdata go back into the
#      .img file.
#
# Only busybox ash builtins and the applets present in Batocera's
# initramfs are used (mount, mkdir, sleep, echo).  No printf:
# old Batocera busybox ash has no printf builtin either.
# There is no sed/grep/awk/losetup in that initramfs.

msg() {
    echo "grubfm-batocera: $*" > /dev/console
}

fail() {
    msg "ERROR: $*"
    msg "Dropping to a shell. Batocera was not started."
    exec /bin/ash
}

mkdir -p /proc /sys /dev /grubfm_host /grubfm_p1 /grubfm_p2
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs none /dev 2>/dev/null

IMG=""
HOSTUUID=""
HOSTLABEL=""
P1OFF=0
P1LEN=0
P2OFF=0
P2LEN=0

read -r cmdline < /proc/cmdline
for param in ${cmdline}; do
    case "${param}" in
        grubfm_img=*)        IMG=${param#grubfm_img=} ;;
        grubfm_host_uuid=*)  HOSTUUID=${param#grubfm_host_uuid=} ;;
        grubfm_host_label=*) HOSTLABEL=${param#grubfm_host_label=} ;;
        grubfm_p1off=*)      P1OFF=${param#grubfm_p1off=} ;;
        grubfm_p1len=*)      P1LEN=${param#grubfm_p1len=} ;;
        grubfm_p2off=*)      P2OFF=${param#grubfm_p2off=} ;;
        grubfm_p2len=*)      P2LEN=${param#grubfm_p2len=} ;;
    esac
done

# The GRUB side percent-encodes '%' and ' ' so the path survives
# the kernel command line.  Decode with plain POSIX parameter
# expansion only: old Batocera busybox ash has no bash-compatible
# ${var//pat/rep} substitution and dies with "bad substitution".
# %20 must be decoded before %25 so that an encoded literal "%20"
# in the name (sent as %2520) survives as text.
decode_pct() {
    _s=$1
    _out=""
    while :; do
        case "${_s}" in
            *%20*)
                _out="${_out}${_s%%\%20*} "
                _s=${_s#*%20}
                ;;
            *)
                _out="${_out}${_s}"
                break
                ;;
        esac
    done
    _s=${_out}
    _out=""
    while :; do
        case "${_s}" in
            *%25*)
                _out="${_out}${_s%%\%25*}%"
                _s=${_s#*%25}
                ;;
            *)
                _out="${_out}${_s}"
                break
                ;;
        esac
    done
    DECODED=${_out}
}
decode_pct "${IMG}"; IMG=${DECODED}
decode_pct "${HOSTLABEL}"; HOSTLABEL=${DECODED}

[ -n "${IMG}" ] || fail "grubfm_img= not given"
[ -n "${P1LEN}" ] && [ "${P1LEN}" != "0" ] || fail "bad grubfm_p1len=${P1LEN}"

msg "image: ${IMG}"
msg "p1 offset=${P1OFF} length=${P1LEN}  p2 offset=${P2OFF} length=${P2LEN}"

# Mount the host partition read-write: /userdata writes have to
# land back inside the .img file.
try_host() {
    if [ -n "${HOSTUUID}" ]; then
        if mount -o rw "UUID=${HOSTUUID}" /grubfm_host 2>/dev/null; then
            [ -f "/grubfm_host${IMG}" ] && return 0
            umount /grubfm_host 2>/dev/null
        fi
    fi
    if [ -n "${HOSTLABEL}" ]; then
        if mount -o rw "LABEL=${HOSTLABEL}" /grubfm_host 2>/dev/null; then
            [ -f "/grubfm_host${IMG}" ] && return 0
            umount /grubfm_host 2>/dev/null
        fi
    fi
    # Fallback: scan partitions.  Needed for host filesystems whose
    # UUID/LABEL busybox cannot resolve (exFAT/NTFS volume ids are
    # not compiled into Batocera's busybox).  Scan read-only first,
    # then mount read-write only the partition that holds the
    # image.  (Not remount,rw: busybox remount does not reliably
    # switch a read-only NTFS/exFAT mount to read-write, and a
    # read-only host makes both loop devices read-only.)
    for dev in /dev/sd*[0-9] /dev/vd*[0-9] /dev/xvd*[0-9] /dev/nvme*n*p[0-9]* /dev/mmcblk*p[0-9]*; do
        [ -b "${dev}" ] || continue
        if mount_host "${dev}" ro; then
            if [ -f "/grubfm_host${IMG}" ]; then
                umount /grubfm_host 2>/dev/null
                if mount_host "${dev}" rw; then
                    return 0
                fi
                msg "WARNING: host partition ${dev} is read-only, share will not be writable"
                mount_host "${dev}" ro
                return 0
            fi
            umount /grubfm_host 2>/dev/null
        fi
    done
    return 1
}

# Mount one host partition: kernel driver first, then the static
# FUSE helpers in the hook cpio.  Old Batocera kernels may lack
# exFAT (CONFIG_EXFAT_FS off or module not in initrd) and have no
# NTFS3; ntfs-3g / exfat-fuse are userspace and do not care.
# FUSE needs /dev/fuse; devtmpfs provides it when the kernel has
# CONFIG_FUSE_FS.  Helpers are x86_64 only for now; on other
# arches they simply fail to exec and the kernel path is used.
mount_host() {
    if mount -o "$2" "$1" /grubfm_host 2>/dev/null; then
        return 0
    fi
    if [ -x /grubfm-exfat-fuse ]; then
        if /grubfm-exfat-fuse -o "$2" "$1" /grubfm_host 2>/dev/null; then
            return 0
        fi
    fi
    if [ -x /grubfm-ntfs-3g ]; then
        if /grubfm-ntfs-3g -o "$2" "$1" /grubfm_host 2>/dev/null; then
            return 0
        fi
    fi
    return 1
}

found=n
# Literal list, no $((arith)): old Batocera busybox ash is built
# without math support and dies on arithmetic expansion.
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    mdev -s 2>/dev/null
    if try_host; then
        found=y
        break
    fi
    msg "waiting for host partition with ${IMG} (${i}/30)"
    sleep 1
done
if [ "${found}" != y ]; then
    msg "diagnostics: filesystems the kernel knows:"
    while read -r fsline; do
        msg "  ${fsline}"
    done < /proc/filesystems
    msg "diagnostics: block devices present:"
    for dev in /dev/sd* /dev/vd* /dev/xvd* /dev/nvme* /dev/mmcblk*; do
        [ -b "${dev}" ] && msg "  ${dev}"
    done
    if [ -c /dev/fuse ]; then
        msg "diagnostics: /dev/fuse present"
    else
        msg "diagnostics: /dev/fuse MISSING (no CONFIG_FUSE_FS), FUSE fallback cannot work"
    fi
    fail "cannot find ${IMG} on any partition"
fi
while read -r mdev mpoint mfstype mopts mrest; do
    [ "${mpoint}" = "/grubfm_host" ] && msg "host: ${mdev} ${mfstype} ${mopts}"
done < /proc/mounts

# Loop-mount the two image partitions.  Order matters: partition 1
# must get the lower loop number so that Batocera's
# share = boot-partition-number + 1 logic lands on partition 2.
# Partition 1 must be mounted read-only here: Batocera's init
# mounts the boot partition read-only, and a second mount with a
# different ro/rw state fails ("would change RO state").  Its
# update path remounts read-write when needed, which also flips
# this mount, then remounts read-only again.
# Old Batocera busybox (1.24.2, v29 era) mount has no loop/offset
# support, so the hook cpio carries a tiny static loopsetup tool
# (tools/batocera-loopsetup.c) that binds a loop device with
# offset/sizelimit via ioctl.  No tool for this arch: fall back to
# busybox mount -o loop,offset= (newer Batocera).
# Old busybox has no uname applet, so probe by execution: the
# matching-arch helper exits 2 (usage) with no arguments, a
# wrong-arch one cannot exec at all.
LOOPSETUP=
for cand in /grubfm-loopsetup-x86_64 /grubfm-loopsetup-i386 \
        /grubfm-loopsetup-aarch64; do
    if [ -x "${cand}" ]; then
        "${cand}" >/dev/null 2>&1
        if [ "$?" = "2" ]; then
            LOOPSETUP=${cand}
            break
        fi
    fi
done
loop_mount() {
    if [ -n "${LOOPSETUP}" ]; then
        ldev=$("${LOOPSETUP}" "/grubfm_host${IMG}" "$1" "$2")
        [ -n "${ldev}" ] && mount -o "$3" "${ldev}" "$4"
    else
        mount -o "loop,offset=$1,sizelimit=$2,$3" "/grubfm_host${IMG}" "$4"
    fi
}
if ! loop_mount "${P1OFF}" "${P1LEN}" ro /grubfm_p1; then
    fail "cannot loop-mount image partition 1"
fi
msg "image partition 1 mounted"

if [ -n "${P2LEN}" ] && [ "${P2LEN}" != "0" ]; then
    if ! loop_mount "${P2OFF}" "${P2LEN}" rw /grubfm_p2; then
        fail "cannot loop-mount image partition 2 (share)"
    fi
    msg "image partition 2 (share) mounted"
    # A read-only host mount silently turns the loop devices
    # read-only (busybox mount falls back to ro), and Batocera's
    # later read-write mount of the share partition then fails
    # with "would change RO state".  Say so plainly instead.
    while read -r mdev mpoint mfstype mopts mrest; do
        if [ "${mpoint}" = "/grubfm_p2" ]; then
            case ",${mopts}," in
                *,ro,*)
                    msg "WARNING: share partition mounted read-only (host filesystem read-only or dirty). Saves will not persist."
                    ;;
            esac
        fi
    done < /proc/mounts
else
    msg "WARNING: image has no second partition, /userdata will not be the image share partition"
fi

# Hand over to Batocera's original init.  It re-mounts proc/sys/dev
# and mounts the boot partition itself; our host/loop mounts stay
# alive underneath and keep the loop devices bound to the image.
msg "starting Batocera init"
# Old Batocera init mounts proc/sysfs itself and treats failure as
# fatal, so unmount ours first (non-fatal if it fails).
umount /sys 2>/dev/null
umount /proc 2>/dev/null
exec /init
fail "exec /init failed"
