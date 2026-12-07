#!/usr/bin/env python3
"""Builds the Android-format boot.img that the stock U-Boot's storeboot can
read. Same format and checks as scripts/make-nand-image.sh of the ws1508
fork, fed with loose files instead of a disk image."""
import hashlib, struct, sys, zlib

if len(sys.argv) != 6:
    sys.exit("usage: pack-bootimg.py <uImage> <initrd.img> <dtb> <output> <name>")

kernel_p, ramdisk_p, second_p, out_p, name = sys.argv[1:6]
page = 0x800
kernel, ramdisk, second = (open(p, 'rb').read()
                           for p in (kernel_p, ramdisk_p, second_p))

# bootm finds the kernel at a fixed "+ 0x800", so the page must be 2048.
if kernel[:4] != b'\x27\x05\x19\x56':
    sys.exit("kernel is not a legacy uImage (bad magic): bootm cannot find the entry point")

# Check the uImage size and CRC, not just the magic: a truncated uImage
# (header said 12,800,512 bytes, file had 12,533,696) once went through
# silently. bootm computes the CRC over the DECLARED size, read past the end,
# the CRC failed, it aborted and storeboot fell back to recovery (the "dead
# Android" on screen).
hsize, hcrc = struct.unpack('>I', kernel[12:16])[0], struct.unpack('>I', kernel[4:8])[0]
if len(kernel) - 64 != hsize:
    sys.exit(f"uImage truncated or with trailing data: header says {hsize} "
             f"bytes of data, file has {len(kernel) - 64}")
if zlib.crc32(kernel[64:]) & 0xffffffff != struct.unpack('>I', kernel[24:28])[0]:
    sys.exit("uImage data CRC mismatch")
hdr_zero = kernel[:4] + b'\x00\x00\x00\x00' + kernel[8:64]
if zlib.crc32(hdr_zero) & 0xffffffff != hcrc:
    sys.exit("uImage header CRC mismatch")
if second[:4] != b'\xd0\x0d\xfe\xed':
    sys.exit("second stage is not a dtb (bad magic)")
if ramdisk[:4] == b'\x27\x05\x19\x56':
    sys.exit("ramdisk is a uInitrd; bootm does not unwrap it -- use the raw initrd.img")

def pad(b):
    return b + b'\x00' * (-len(b) % page)

# Load addresses. Base 0 (from the ws1508 fork's script: another board,
# another U-Boot build) gave no video at all. The image this box shipped
# with (balbes150's 3.10.99 in the boot partition) uses base 0x10000000 with
# the standard Android offsets, and that is what this U-Boot accepts:
BASE = 0x10000000

hdr  = b'ANDROID!'
hdr += struct.pack('<10I',
                   len(kernel),  BASE + 0x00008000,
                   len(ramdisk), BASE + 0x01000000,
                   len(second),  BASE + 0x00f00000,
                   BASE + 0x00000100,
                   page, 0, 0)
hdr += b''.ljust(16, b'\x00')           # name: empty, like the stock one
hdr += b''.ljust(512, b'\x00')          # empty cmdline: it comes from the U-Boot env

# id: SHA1 over each part and its size, as mkbootimg does (the stock image
# has it filled in).
sha = hashlib.sha1()
for blob in (kernel, ramdisk, second):
    sha.update(blob)
    sha.update(struct.pack('<I', len(blob)))
hdr += sha.digest().ljust(32, b'\x00')[:32]

with open(out_p, 'wb') as f:
    for blob in (hdr, kernel, ramdisk, second):
        f.write(pad(blob))

print("kernel=%d ramdisk=%d dtb=%d -> %s" %
      (len(kernel), len(ramdisk), len(second), out_p))
