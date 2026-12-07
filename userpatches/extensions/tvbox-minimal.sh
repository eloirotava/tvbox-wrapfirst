# tvbox-minimal: Armbian does the hard part (U-Boot, kernel, image); this
# trims the rootfs to what a console TV box needs. Kernel packages are not
# touched. Enable with ENABLE_EXTENSIONS=tvbox-minimal
#
# Measured on the S905W image (7.3.8): 1.6 GB used, of which armbian-firmware
# 528 MB (firmware for hundreds of other devices: these boxes' Wi-Fi and video
# drivers carry their own), apt cache/lists 156 MB, docs/man/locales ~120 MB.

# packages that nothing else needs here (checked with apt-cache rdepends)
declare -g TVBOX_MINIMAL_PURGE="armbian-firmware armbian-firstrun-gui git btrfs-progs mtd-utils figlet toilet man-db pahole"

function post_family_tweaks__tvbox_minimal() {
	display_alert "tvbox-minimal" "purging: ${TVBOX_MINIMAL_PURGE}" "info"
	declare p present=""
	for p in ${TVBOX_MINIMAL_PURGE}; do
		chroot "${SDCARD}" dpkg -s "$p" > /dev/null 2>&1 && present+=" $p"
	done
	[[ -n "${present}" ]] && run_host_command_logged chroot "${SDCARD}" \
		env DEBIAN_FRONTEND=noninteractive apt-get -y -q purge ${present}
	run_host_command_logged chroot "${SDCARD}" env DEBIAN_FRONTEND=noninteractive apt-get -y -q autoremove --purge

	# no docs, man pages or translations from now on (also for later apt installs),
	# except English and Portuguese messages
	cat > "${SDCARD}/etc/dpkg/dpkg.cfg.d/01-tvbox-minimal" <<- 'EOF'
		path-exclude=/usr/share/doc/*
		path-include=/usr/share/doc/*/copyright
		path-exclude=/usr/share/man/*
		path-exclude=/usr/share/info/*
		path-exclude=/usr/share/lintian/*
		path-exclude=/usr/share/locale/*
		path-include=/usr/share/locale/en*
		path-include=/usr/share/locale/pt*
		path-include=/usr/share/locale/locale.alias
	EOF
	find "${SDCARD}/usr/share/doc" -mindepth 1 ! -name copyright ! -type d -delete 2> /dev/null || true
	find "${SDCARD}/usr/share/doc" -mindepth 1 -type d -empty -delete 2> /dev/null || true
	rm -rf "${SDCARD}"/usr/share/man/* "${SDCARD}"/usr/share/info/* "${SDCARD}"/usr/share/lintian/*
	find "${SDCARD}/usr/share/locale" -mindepth 1 -maxdepth 1 -type d ! -name 'en*' ! -name 'pt*' -exec rm -rf {} + 2> /dev/null || true

	# GPU is not used on the console (the vendor driver comes with step 3)
	echo "blacklist lima" > "${SDCARD}/etc/modprobe.d/tvbox-minimal.conf"
}

# last: apt cache and lists (apt update brings the lists back when needed)
function pre_umount_final_image__tvbox_minimal_clean() {
	run_host_command_logged chroot "${MOUNT}" apt-get clean
	rm -rf "${MOUNT}"/var/lib/apt/lists/*
	display_alert "tvbox-minimal" "rootfs now $(du -sxh "${MOUNT}" | cut -f1)" "info"
}
