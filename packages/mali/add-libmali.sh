#!/bin/sh
# add-libmali.sh PKGDIR TRIPLET NAME SHA256
# Puts Rockchip's libmali (Utgard r7p0, GBM) into a package tree:
#   /usr/lib/TRIPLET/mali/libmali.so + libEGL.so.1, libGLESv2.so.2, libgbm.so.1
#   /etc/ld.so.conf.d/00-tvbox-mali.conf (ahead of the system libdir, so these
#   names resolve to libmali without touching Mesa's packages)
#   udev rule for /dev/mali
# Source: github.com/JeffyCN/mirrors, branch libmali, pinned commit.
set -eu
P=$1 T=$2 N=$3 S=$4
C=34f626298b0e8f884545365b66bb47678266e8d7
D=/usr/lib/$T/mali
mkdir -p "$P$D" "$P/etc/ld.so.conf.d" "$P/usr/lib/udev/rules.d"
curl -fsSL -o "$P$D/libmali.so" "https://raw.githubusercontent.com/JeffyCN/mirrors/$C/lib/$T/$N"
echo "$S  $P$D/libmali.so" | sha256sum -c -
# glibc 2.41 refuses to load a library that asks for an executable stack:
# clear PF_X in its PT_GNU_STACK header (the code does not need it)
python3 - "$P$D/libmali.so" <<'EOF'
import struct, sys
p = sys.argv[1]
b = bytearray(open(p, "rb").read())
is64 = b[4] == 2
le = "<" if b[5] == 1 else ">"
if is64:
    phoff, = struct.unpack_from(le + "Q", b, 0x20); phent, phnum = struct.unpack_from(le + "HH", b, 0x36)
else:
    phoff, = struct.unpack_from(le + "I", b, 0x1c); phent, phnum = struct.unpack_from(le + "HH", b, 0x2a)
for i in range(phnum):
    o = phoff + i * phent
    if struct.unpack_from(le + "I", b, o)[0] == 0x6474e551:      # PT_GNU_STACK
        fo = o + (4 if is64 else 24)                              # p_flags
        f, = struct.unpack_from(le + "I", b, fo)
        struct.pack_into(le + "I", b, fo, f & ~1)
        print("PT_GNU_STACK flags", hex(f), "->", hex(f & ~1))
open(p, "wb").write(b)
EOF
for l in libEGL.so.1 libGLESv2.so.2 libgbm.so.1; do ln -sf libmali.so "$P$D/$l"; done
echo "$D" > "$P/etc/ld.so.conf.d/00-tvbox-mali.conf"
install -m 0644 "$(dirname "$0")/60-mali.rules" "$P/usr/lib/udev/rules.d/60-mali.rules"
ls -la "$P$D"
