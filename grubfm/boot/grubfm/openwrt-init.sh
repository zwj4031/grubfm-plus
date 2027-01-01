#!/bin/sh
# Grub2-FileManager - OpenWrt .img boot hook
#
# This script is packed into openwrt-hook.cpio (with a static
# busybox and the loopsetup helper) and loaded as the initrd by
# rules/img/openwrt.sh.  A stock OpenWrt combined image has no
# initramfs of its own and boots with root=PARTUUID=<p2> noinitrd,
# which only works when the image is written to a real disk.
# Here the image is a file on a host partition, so this /init:
#   1. mounts the host partition that holds the .img file,
#   2. loop-mounts the image's rootfs partition (p2) as
#      /dev/loop0 and the kernel partition (p1) as /dev/loop1,
#   3. switch_roots into the rootfs and execs OpenWrt's
#      /sbin/init (procd).  Its preinit mount_root then finds
#      root=/dev/loop0 and sets up the squashfs overlay
#      (rootfs_data) inside the image partition, exactly as on a
#      real disk; writes persist in the .img file.
#
# Host filesystems: ext2/3/4 and f2fs are built into the stock
# kernel.  For FAT/exFAT/NTFS hosts this hook carries matching
# kernel modules (ntfs3, exfat, vfat/fat, nls, fuse; built for
# OpenWrt 25.12.7 x86_64, kernel 6.12.122) plus static
# ntfs-3g/exfat-fuse as FUSE fallback, and loads them before
# mounting the host.  On a different OpenWrt version the module
# load fails gracefully and only ext/f2fs hosts work.

/bin/busybox --install -s /bin 2>/dev/null
/bin/busybox --install -s /sbin 2>/dev/null
export PATH=/bin:/sbin:/usr/bin:/usr/sbin

msg() {
    echo "grubfm-openwrt: $*" > /dev/console
    echo "grubfm-openwrt: $*" > /dev/tty1 2>/dev/null
}

fail() {
    msg "ERROR: $*"
    msg "Dropping to a shell. OpenWrt was not started."
    exec /bin/sh < /dev/console > /dev/console 2>&1
}

mkdir -p /proc /sys /dev /grubfm_host /newroot /tmp
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null
mkdir -p /dev/pts
mount -t devpts devpts /dev/pts 2>/dev/null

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
# the kernel command line; decode %20 before %25 (see
# batocera-init.sh for why).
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
[ -n "${P2LEN}" ] && [ "${P2LEN}" != "0" ] || fail "bad grubfm_p2len=${P2LEN}"

msg "image: ${IMG}"
msg "kernel partition offset=${P1OFF} length=${P1LEN}"
msg "rootfs partition offset=${P2OFF} length=${P2LEN}"

# Load host-filesystem modules (best effort; version mismatch
# just leaves ext/f2fs hosts working).
# Bundled modules are built for kernel 6.12.122 (OpenWrt 25.12.7)
# only.  On any other kernel insmod just spams "Unknown symbol"
# printk (fuse etc.) and loads nothing, so skip injection entirely
# and rely on built-in ext/f2fs host support.
KVER=$(uname -r 2>/dev/null)
# Modules taken from the image's own rootfs by the GRUB side
# match this kernel exactly on any OpenWrt version: fuse.ko
# plus the static ntfs-3g/exfat-fuse gives NTFS/exFAT hosts on
# old kernels too, with no bundled per-version modules.
for ko in nls_utf8 nls_cp437 nls_iso8859-1 fat msdos vfat exfat fuse ntfs3; do
    if [ -f "/modules/self-${ko}.ko" ]; then
        /grubfm-insmod "/modules/self-${ko}.ko" 2>/dev/null \
            && msg "self module ${ko} loaded" \
            || msg "self module ${ko} FAILED to load"
    fi
done
# Stock 23.05.5 rootfs ships no fuse.ko; bundled official one.
if [ ! -f /modules/self-fuse.ko ] && [ -f "/modules/fuse-${KVER}.ko" ]; then
    /grubfm-insmod "/modules/fuse-${KVER}.ko" 2>/dev/null \
        && msg "bundled fuse-${KVER} loaded" \
        || msg "bundled fuse-${KVER} FAILED to load"
fi
[ -e /dev/fuse ] || mknod /dev/fuse c 10 229 2>/dev/null
if [ "${KVER}" = "6.12.122" ]; then
    for ko in nls_utf8 nls_cp437 nls_iso8859-1 fat msdos vfat exfat ntfs3 fuse; do
        [ -f "/modules/${ko}.ko" ] && /grubfm-insmod "/modules/${ko}.ko" 2>/dev/null
    done
else
    msg "kernel ${KVER}: bundled host-fs modules are for 6.12.122, skipping bundled set (self modules + ext/f2fs hosts)"
fi

mount_host_dev() {
    # $1 = device or UUID=/LABEL=, $2 = ro|rw
    _d=$1
    case "${_d}" in
        UUID=*|LABEL=*)
            _r=$(findfs "${_d}" 2>/dev/null)
            [ -n "${_r}" ] && _d=${_r}
            ;;
    esac
    # Explicit types first: a bare mount probes every filesystem
    # and f2fs/ext4 printk-spam the console on mismatch.
    for _t in ext4 ntfs3 exfat vfat; do
        if mount -t ${_t} -o "$2" "${_d}" /grubfm_host 2>/dev/null; then
            msg "mounted ${_d} as ${_t}: $(ls /grubfm_host 2>&1)"
            return 0
        fi
    done
    if [ -e /dev/fuse ]; then
        /grubfm-ntfs-3g -o "$2" "${_d}" /grubfm_host > /tmp/ntfs3g.err 2>&1
        _rc=$?
        if [ ${_rc} = 0 ]; then
            msg "mounted ${_d} via ntfs-3g: $(ls /grubfm_host 2>&1)"
            return 0
        fi
        msg "ntfs-3g ${_d} exit=${_rc} out=$(cat /tmp/ntfs3g.err 2>/dev/null)"
        [ -s /tmp/ntfs3g.err ] && msg "ntfs-3g ${_d}: $(cat /tmp/ntfs3g.err)"
        /grubfm-exfat-fuse -o "$2" "${_d}" /grubfm_host 2>/dev/null && return 0
    fi
    mount -t f2fs -o "$2" "${_d}" /grubfm_host 2>/dev/null && return 0
    return 1
}

# Mount the host partition read-write: overlay/rootfs writes have
# to land back inside the .img file.
try_host() {
    if [ -n "${HOSTUUID}" ]; then
        if mount_host_dev "UUID=${HOSTUUID}" rw 2>/dev/null; then
            [ -f "/grubfm_host${IMG}" ] && return 0
            umount /grubfm_host 2>/dev/null
        fi
    fi
    if [ -n "${HOSTLABEL}" ]; then
        if mount_host_dev "LABEL=${HOSTLABEL}" rw 2>/dev/null; then
            [ -f "/grubfm_host${IMG}" ] && return 0
            umount /grubfm_host 2>/dev/null
        fi
    fi
    # Fallback: scan partitions, read-only first, then mount
    # read-write only the partition that holds the image.
    for dev in /dev/sd*[0-9] /dev/vd*[0-9] /dev/xvd*[0-9] \
            /dev/nvme*n*p[0-9]* /dev/mmcblk*p[0-9]* /dev/hd*[0-9]; do
        [ -b "${dev}" ] || continue
        if mount_host_dev "${dev}" ro 2>/dev/null; then
            if [ -f "/grubfm_host${IMG}" ]; then
                umount /grubfm_host 2>/dev/null
                if mount_host_dev "${dev}" rw 2>/dev/null; then
                    return 0
                fi
                msg "WARNING: host partition ${dev} is read-only, OpenWrt writes will not persist"
                mount_host_dev "${dev}" ro 2>/dev/null
                return 0
            fi
            umount /grubfm_host 2>/dev/null
        fi
    done
    return 1
}

# Fail fast when the host partition GRUB named is a filesystem
# the stock OpenWrt kernel cannot mount at all (FAT/exFAT/NTFS):
# waiting for it to appear would never help.
HOST_UNSUPPORTED=""
check_unsupported_host() {
    # No blkid applet in this busybox: findfs resolves the host
    # partition by UUID/label, then the filesystem magic at the
    # start of the partition says what it is.
    _dev=""
    if [ -n "${HOSTUUID}" ]; then
        _dev=$(findfs "UUID=${HOSTUUID}" 2>/dev/null)
    fi
    if [ -z "${_dev}" ] && [ -n "${HOSTLABEL}" ]; then
        _dev=$(findfs "LABEL=${HOSTLABEL}" 2>/dev/null)
    fi
    [ -n "${_dev}" ] && [ -b "${_dev}" ] || return 0
    _magic=$(dd if="${_dev}" bs=1 skip=3 count=8 2>/dev/null)
    case "${_magic}" in
        "EXFAT   ") HOST_UNSUPPORTED="exFAT on ${_dev}"; return 0 ;;
        "NTFS    ") HOST_UNSUPPORTED="NTFS on ${_dev}"; return 0 ;;
    esac
    _magic=$(dd if="${_dev}" bs=1 skip=82 count=8 2>/dev/null)
    case "${_magic}" in
        "FAT32   ") HOST_UNSUPPORTED="FAT32 on ${_dev}"; return 0 ;;
    esac
    _magic=$(dd if="${_dev}" bs=1 skip=54 count=8 2>/dev/null)
    case "${_magic}" in
        "FAT16   "|"FAT12   ")
            HOST_UNSUPPORTED="FAT on ${_dev}" ;;
    esac
}

found=n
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
    fail "cannot find ${IMG} on any mountable partition (ext/f2fs always; FAT/exFAT/NTFS need the bundled modules to match this OpenWrt kernel version)"
fi
while read -r mdev mpoint mfstype mopts mrest; do
    [ "${mpoint}" = "/grubfm_host" ] && msg "host: ${mdev} ${mfstype} ${mopts}"
done < /proc/mounts

# Loop-mount the rootfs partition first so it becomes /dev/loop0,
# matching root=/dev/loop0 on the kernel command line (OpenWrt's
# mount_root uses it to locate the rootfs_data overlay).  The
# kernel partition is bound second as /dev/loop1; it is not
# mounted (vfat is a rootfs module, loaded later by OpenWrt).
ROOTDEV=$(/grubfm-loopsetup "/grubfm_host${IMG}" "${P2OFF}" "${P2LEN}") \
    || fail "cannot loop-bind image rootfs partition"
[ -n "${ROOTDEV}" ] || fail "cannot loop-bind image rootfs partition"
msg "rootfs partition bound to ${ROOTDEV}"
if [ "${ROOTDEV}" != "/dev/loop0" ]; then
    msg "WARNING: rootfs is ${ROOTDEV}, not /dev/loop0 as root= says"
fi
if [ -n "${P1LEN}" ] && [ "${P1LEN}" != "0" ]; then
    KERNDEV=$(/grubfm-loopsetup "/grubfm_host${IMG}" "${P1OFF}" "${P1LEN}")
    [ -n "${KERNDEV}" ] && msg "kernel partition bound to ${KERNDEV}"
fi

# Mount the rootfs: squashfs read-only (mount_root adds the
# overlay), ext4/f2fs read-write.
if mount -t squashfs -o ro "${ROOTDEV}" /newroot 2>/dev/null; then
    msg "rootfs mounted (squashfs, read-only; overlay by mount_root)"
elif mount -t ext4 -o rw "${ROOTDEV}" /newroot 2>/dev/null; then
    msg "rootfs mounted (ext4, read-write)"
elif mount -t f2fs -o rw "${ROOTDEV}" /newroot 2>/dev/null; then
    msg "rootfs mounted (f2fs, read-write)"
else
    fail "cannot mount rootfs partition ${ROOTDEV} (not squashfs/ext4/f2fs)"
fi

[ -x /newroot/sbin/init ] || fail "no /sbin/init in rootfs"
if [ -f /newroot/etc/openwrt_release ]; then
    while read -r relline; do
        case "${relline}" in
            DISTRIB_DESCRIPTION=*) msg "release: ${relline}" ;;
        esac
    done < /newroot/etc/openwrt_release
fi

# Keep the host mount reachable after switch_root (the loop
# devices hold the image file open either way, so writes persist
# even if OpenWrt's overlay pivot later hides this mount).
if mkdir -p /newroot/mnt/grubfm-host 2>/dev/null; then
    mount --move /grubfm_host /newroot/mnt/grubfm-host 2>/dev/null
else
    # Read-only squashfs root: /mnt itself is the mount point.
    mount --move /grubfm_host /newroot/mnt 2>/dev/null
fi

# /dev/root is what a kernel-mounted root would have provided.
ln -sf "${ROOTDEV#/dev/}" /dev/root 2>/dev/null

mkdir -p /newroot/proc /newroot/sys /newroot/dev 2>/dev/null
mount --move /proc /newroot/proc 2>/dev/null
mount --move /sys /newroot/sys 2>/dev/null
mount --move /dev /newroot/dev 2>/dev/null

msg "starting OpenWrt init"
exec switch_root -c /dev/console /newroot /sbin/init
fail "exec switch_root failed"
