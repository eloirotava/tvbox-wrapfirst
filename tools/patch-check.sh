#!/bin/sh
# patch-check.sh DIR_PATCHES REF_KERNEL
# Applies each patch of DIR_PATCHES, in order, on a linux-stable checkout of
# REF_KERNEL (e.g. linux-7.3.y) and sorts them into: clean, fuzz (applies with
# offset/fuzz), already-in (reverse applies: upstream has it), fails.
# The tree is kept with every patch that applied, so later ones see earlier ones.
set -u
P=$(realpath "$1"); REF=$2
W=${WORK:-/tmp/pc}
rm -rf "$W"; mkdir -p "$W"
git clone -q --depth 1 --branch "$REF" https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$W/linux" ||
	git clone -q --depth 1 --branch "$REF" https://github.com/gregkh/linux.git "$W/linux"
cd "$W/linux"
echo "kernel: $(make -s kernelversion)"
: > "$W/clean"; : > "$W/fuzz"; : > "$W/already-in"; : > "$W/fails"
for p in "$P"/*.patch; do
	n=$(basename "$p")
	if patch -p1 --dry-run -s -F0 < "$p" > /dev/null 2>&1; then
		patch -p1 -s -F0 < "$p" > /dev/null; echo "$n" >> "$W/clean"
	elif patch -p1 --dry-run -s < "$p" > /dev/null 2>&1; then
		patch -p1 -s < "$p" > /dev/null; echo "$n" >> "$W/fuzz"
	elif patch -p1 -R --dry-run -s < "$p" > /dev/null 2>&1; then
		echo "$n" >> "$W/already-in"
	else
		echo "$n" >> "$W/fails"
	fi
done
for k in clean fuzz already-in fails; do
	echo "== $k: $(wc -l < "$W/$k")"
	cat "$W/$k"
done
