#!/bin/sh
# fetch-blobs.sh DIR: downloads every file listed in DIR/blobs.lst into DIR
# and checks its sha256. Fails on any mismatch.
set -eu
D=$1
grep -v '^#' "$D/blobs.lst" | while read -r sum dest url; do
	[ -n "$sum" ] || continue
	mkdir -p "$D/$(dirname "$dest")"
	curl -fsSL -o "$D/$dest" "$url"
	echo "$sum  $D/$dest" | sha256sum -c -
done
