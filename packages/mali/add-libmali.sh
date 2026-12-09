#!/bin/sh
# add-libmali.sh PKGDIR TRIPLET NAME SHA256 PACKAGE
# Puts Rockchip's libmali (Utgard r7p0, GBM) into a driver package:
#   /usr/lib/TRIPLET/mali/libmali.so
#   /usr/lib/TRIPLET/{libEGL.so.1,libGLESv2.so.2,libgbm.so.1} -> mali/libmali-gbmshim.so
#   other GL names (and the unversioned ones libmali loads) -> mali/libmali.so
# Those three names are dpkg-diverted (preinst), so Mesa/glvnd can still be
# installed later (Kodi, RetroArch depend on libegl1): their files land as
# *.mesa and programs load libmali. Removing the package gives them back.
# Source: github.com/JeffyCN/mirrors, branch libmali, pinned commit.
set -eu
P=$1 T=$2 N=$3 S=$4 PKG=$5
C=34f626298b0e8f884545365b66bb47678266e8d7
L=/usr/lib/$T
mkdir -p "$P$L/mali" "$P/usr/lib/udev/rules.d" "$P/DEBIAN"
curl -fsSL -o "$P$L/mali/libmali.so" "https://raw.githubusercontent.com/JeffyCN/mirrors/$C/lib/$T/$N"
echo "$S  $P$L/mali/libmali.so" | sha256sum -c -
# ARM's licence for the userspace driver: redistribution must carry a copy (clause 1.2)
D=$P/usr/share/doc/$PKG
mkdir -p "$D"
curl -fsSL -o "$D/libmali-END_USER_LICENCE_AGREEMENT.txt" \
	"https://raw.githubusercontent.com/JeffyCN/mirrors/$C/END_USER_LICENCE_AGREEMENT.txt"
echo "a78acc73de9909efb879800d4daa4640c4aaa55cd751238a133954aba15e4285  $D/libmali-END_USER_LICENCE_AGREEMENT.txt" | sha256sum -c -
# glibc 2.41 refuses to load a library that asks for an executable stack:
# clear PF_X in its PT_GNU_STACK header (the code does not need it)
python3 - "$P$L/mali/libmali.so" <<'EOF'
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
# versioned names (programs) and the unversioned ones libmali dlopens itself
NAMES="libEGL.so.1 libGLESv2.so.2 libgbm.so.1 libGLESv1_CM.so.1 libMali.so libEGL.so libGLESv2.so libGLESv1_CM.so libgbm.so"
for l in $NAMES; do ln -sf mali/libmali.so "$P$L/$l"; done

# gbm-shim (see gbm-shim.c): the names programs link against (libEGL.so.1,
# libGLESv2.so.2, libgbm.so.1) point at a small library that needs libMali.so
# and only redoes libmali's free-buffer count, which made Kodi crash. Whatever
# of the three a program loads first, the shim's 4 gbm_surface_* functions win
# and everything else resolves to libmali.
CC=${CC:-$T-gcc}
command -v "$CC" >/dev/null || CC=gcc
SH=$(mktemp -d)
echo "" > "$SH/e.c"
"$CC" -shared -o "$SH/libMali.so" -Wl,-soname,libMali.so "$SH/e.c"
"$CC" -O2 -fPIC -shared -Wall -o "$P$L/mali/libmali-gbmshim.so" "$(dirname "$0")/gbm-shim.c" \
	-Wl,-soname,libmali-gbmshim.so -Wl,--no-as-needed "$SH/libMali.so" -ldl -lpthread
rm -rf "$SH"
for l in libEGL.so.1 libGLESv2.so.2 libgbm.so.1; do ln -sf mali/libmali-gbmshim.so "$P$L/$l"; done
install -m 0644 "$(dirname "$0")/60-mali.rules" "$P/usr/lib/udev/rules.d/60-mali.rules"

# Mesa/glvnd's real files: ldconfig would point the names above back at them
REAL="libEGL.so.1.1.0 libGLESv2.so.2.1.0 libGLESv1_CM.so.1.2.0 libgbm.so.1.0.0"
mkdir -p "$P$L/mesa-diverted"

# Everything Mesa ships under those names goes to $L/mesa-diverted, outside
# the library path, so neither the loader nor ldconfig sees it.
cat > "$P/DEBIAN/preinst" <<EOF
#!/bin/sh
# $PKG preinst: libmali takes the GL names; Mesa's files (now or later) go to mesa-diverted/
set -e
case "\$1" in install|upgrade)
	for l in $NAMES $REAL; do
		# earlier versions diverted to \$l.mesa
		if dpkg-divert --listpackage $L/\$l 2>/dev/null | grep -qx $PKG &&
		   ! dpkg-divert --truename $L/\$l | grep -q /mesa-diverted/; then
			dpkg-divert --package $PKG --remove --rename $L/\$l
		fi
		mkdir -p $L/mesa-diverted
		dpkg-divert --package $PKG --add --rename --divert $L/mesa-diverted/\$l $L/\$l
	done ;;
esac
exit 0
EOF
cat > "$P/DEBIAN/postrm" <<EOF
#!/bin/sh
# $PKG postrm: give the GL names back to Mesa
set -e
case "\$1" in remove|purge|abort-install|abort-upgrade)
	for l in $NAMES $REAL; do
		dpkg-divert --package $PKG --remove --rename --divert $L/mesa-diverted/\$l $L/\$l
	done
	rmdir $L/mesa-diverted 2>/dev/null || true
	ldconfig ;;
esac
exit 0
EOF
chmod 755 "$P/DEBIAN/preinst" "$P/DEBIAN/postrm"
ls -la "$P$L/mali" "$P$L" | grep -E "mali|libEGL|libGLES|libgbm"
