#!/usr/bin/env python3
"""Patch the Ventoy EFI consumer's official-device check.

ventoy_{x64,ia32,aa64}.efi asks GRUB (via the env_param callback) for
VTOY_CHKDEV_RESULT_STRING and refuses to boot ("This is NOT a standard
Ventoy device and is NOT supported / Will exit after 10 seconds")
unless the answer is exactly "0".  Official Ventoy sets that from its
official-layout check (VTOYEFI partition / MBR template); grubfm
intentionally boots images from ordinary partitions (e.g. a single
exFAT partition), so the check must not gate the boot.  The GRUB side
already answers "0" (ventoy_compat_env_get), but that only helps when
the running grubfm binary is new enough -- patching the consumer makes
an updated /ventoy runtime folder sufficient on its own.

The consumer ALSO scans the disks itself (EDK2 Ventoy.c
ventoy_check_device: MBR template GUID at 0x180, partition type 0xEE,
VTOYEFI start 0x800 / size 0x10000) and prints the same WARNING on
ordinary disks, then continues.  That is the warning users actually
see in the GUI flow, so both warning call sites are NOPed as well.

Patch: turn the compare-and-branch sequence into an unconditional jump
to the pass path, and NOP the two calls to the warning printer.
Verified against Ventoy 1.1.19 consumer hashes; unknown binaries are
refused, already-patched ones are left alone.

Usage: patch-ventoy-consumer.py <ventoy-runtime-dir>
"""
import hashlib
import os
import struct
import sys

# filename -> (sha256 of official 1.1.19 file, patch kind)
KNOWN = {
    "ventoy_x64.efi": (
        "daf9815bda88237613bd389af1a47e8678ee5ad60ac49dae701f646e43160253",
        "x86"),
    "ventoy_ia32.efi": (
        "420eb808ea7585633a20a48871fbac1653ce70d9a7065e72660aeef268239198",
        "x86"),
    "ventoy_aa64.efi": (
        "bdb82bb85347a13a953441e25482d25cb16d8565219af88be5974c5e87f031ed",
        "aa64"),
}

# x86:  cmp byte [rax/eax],'0' ; jne +6 ; cmp byte [rax/eax+1],0 ; je rel8
X86_PAT = bytes.fromhex("80383075068078010074")
# aa64: ldrb w1,[x0] ; cmp w1,#0x30 ; b.ne +3 ; ldrb w0,[x0,#1] ; cbz x0,+3
AA64_PAT = bytes.fromhex("010040393fc00071610000540004403960000034")
AA64_PATCH = struct.pack("<IIIII", 0x14000007, 0xD503201F, 0xD503201F,
                         0xD503201F, 0xD503201F)  # b +7 ; nop x4

# Calls to the WARNING printer (disk-scan check + env check), 1.1.19.
WARN_CALLS = {
    "ventoy_x64.efi": [bytes.fromhex("e877fbffff"),   # call 0x672b @0x6baf
                       bytes.fromhex("e8dde9ffff")],  # call 0x672b @0x7d49
    "ventoy_ia32.efi": [bytes.fromhex("e81efcffff"),  # call 0x5868 @0x5c45
                        bytes.fromhex("e87eeeffff")], # call 0x5868 @0x69e5
    "ventoy_aa64.efi": [bytes.fromhex("8cfeff97"),    # bl 0x1308 @0x18d8
                        bytes.fromhex("5ff9ff97")],   # bl 0x1308 @0x2d8c
}
WARN_NOP = {"x86": b"\x90" * 5, "aa64": struct.pack("<I", 0xD503201F)}


def patch_x86(data):
    idx = data.find(X86_PAT)
    if idx < 0 or data.find(X86_PAT, idx + 1) >= 0:
        return None
    rel = data[idx + 10]
    if rel >= 0x80:
        rel -= 0x100
    # jmp rel8 to the je target: target = idx+11+rel, jmp is 2 bytes
    return idx, bytes([0xEB, (9 + rel) & 0xFF]) + b"\x90" * 9


def patch_aa64(data):
    idx = data.find(AA64_PAT)
    if idx < 0 or data.find(AA64_PAT, idx + 1) >= 0:
        return None
    return idx, AA64_PATCH


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    root = sys.argv[1]
    for name, (sha, kind) in sorted(KNOWN.items()):
        path = os.path.join(root, name)
        if not os.path.isfile(path):
            print(f"consumer patch: {name} absent, skipped")
            continue
        data = open(path, "rb").read()
        got = hashlib.sha256(data).hexdigest()
        fn = patch_x86 if kind == "x86" else patch_aa64
        res = fn(data)
        if res is None:
            # No check pattern: either already patched or unknown build.
            print(f"consumer patch: {name} check pattern not found "
                  f"(sha256 {got[:12]}...), left as-is")
            continue
        if got != sha:
            sys.exit(f"consumer patch: {name} sha256 {got} != known "
                     f"1.1.19 {sha}; refusing to patch unknown binary")
        idx, patch = res
        data = bytearray(data)
        data[idx:idx + len(patch)] = patch
        sites = [idx]
        for call in WARN_CALLS[name]:
            j = bytes(data).find(call)
            if j < 0 or bytes(data).find(call, j + 1) >= 0:
                sys.exit(f"consumer patch: {name} warning call "
                         f"{call.hex()} not unique; refusing")
            data[j:j + len(call)] = WARN_NOP[kind]
            sites.append(j)
        with open(path, "wb") as f:
            f.write(data)
        print(f"consumer patch: {name} official-device check removed "
              f"at {sites[0]:#x}, warning calls NOPed at "
              + ", ".join(f"{j:#x}" for j in sites[1:]))


if __name__ == "__main__":
    main()
