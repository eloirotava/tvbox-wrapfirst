# vendorwrap-gxl: Amlogic S905W/S905X boxes (board aml-s9xx-box, P212 dtb)
# with the vendor drivers wrapped, built against the kernel of this build:
#   amvdec   Amlogic media_modules + common_drivers (CoreELEC 6.12): V4L2 M2M
#            H.264/HEVC/VP9 decoder, + DT overlay merged into the P212 dtb
#   mali     ARM Mali Utgard r7p0 kernel side (built, not loaded: no libmali yet)
#   ssvwrap  iComm SSV6051/SSV6256 Wi-Fi
# Enable with ENABLE_EXTENSIONS=vendorwrap-gxl

declare -g VW_AMVDEC_COMMIT="285c771c63e639b4ef3bd680cfd363e0a8df8a4f"
declare -g VW_MALI_COMMIT="177cbfb2b1f86a6a4eac9f0bb142aa6d972150d9"
declare -g VW_VENDORWRAP_COMMIT="24493a6493f0a05ab74fbe9ee4bb2f4cb8adcd77" # shared compat headers for mali
declare -g VW_SSVWRAP_COMMIT="24fd5717052a602cd0d2edae335d4e9f3d462c32"
# video_ucode.bin (Amlogic, proprietary): fetched at build time and embedded
# (zstd) in firmware.ko, like the Wi-Fi firmware in ssvwrap; a file in
# /lib/firmware/video/ still takes priority.
declare -g VW_UCODE_URL="https://raw.githubusercontent.com/CoreELEC/media_modules-aml/59a6526d4de7b005759dad4fa181456b4916cd82/firmware/video_ucode.bin"
declare -g VW_UCODE_SHA256="9d87cea2b474a00dc2cd42cc7dd32af4b0cd5b0144ed7b444a295afc1359a501"
declare -g VW_GXL_DTB="meson-gxl-s905x-p212"

function vw_gxl_fetch() {
	declare repo="$1" commit="$2" src="${SRC}/cache/sources/vw-$1"
	rm -rf "${src}"
	git clone --quiet "https://github.com/eloirotava/${repo}.git" "${src}" >&2 &&
		git -C "${src}" checkout --quiet "${commit}" >&2 &&
		echo "${src}"
}

function pre_package_kernel_image__vendorwrap_gxl_modules() {
	declare extra="${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}/lib/modules/${kernel_version_family}/extra"
	declare kmake="ARCH=arm64 CROSS_COMPILE=${KERNEL_COMPILER} KDIR=${kernel_work_dir}"
	declare src ko
	run_host_command_logged mkdir -p "${extra}" "${SRC}/cache/vendorwrap-gxl"

	declare ucode="${SRC}/cache/vendorwrap-gxl/video_ucode.bin"
	run_host_command_logged curl -fsSL -o "${ucode}" "${VW_UCODE_URL}"
	echo "${VW_UCODE_SHA256}  ${ucode}" | sha256sum -c - || exit_with_error "vendorwrap-gxl: video_ucode.bin checksum"
	src="$(vw_gxl_fetch amvdec-wrapper "${VW_AMVDEC_COMMIT}")" || exit_with_error "vendorwrap: fetch amvdec-wrapper"
	run_host_command_logged make -C "${src}" ${kmake} UCODE="${ucode}"
	for ko in $(find "${src}/build/infra" "${src}/build/media" -name '*.ko'); do
		run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/$(basename "${ko}")" "${ko}"
	done
	run_host_command_logged cp "${src}/dts/gxl-amvdec.dts" "${SRC}/cache/vendorwrap-gxl/"

	src="$(vw_gxl_fetch mali-utgard-wrapper "${VW_MALI_COMMIT}")" || exit_with_error "vendorwrap: fetch mali-utgard-wrapper"
	declare vw; vw="$(vw_gxl_fetch vendorwrap "${VW_VENDORWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch vendorwrap"
	run_host_command_logged make -C "${src}" ${kmake} VENDORWRAP="${vw}"
	run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/mali.ko" "${src}/build/mali.ko"

	src="$(vw_gxl_fetch ssvwrap "${VW_SSVWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch ssvwrap"
	run_host_command_logged make -C "${src}" ${kmake} MINIMO=1
	run_host_command_logged install -m 0644 "$(ls "${src}"/out/*/mod/ssvwrap-s.ko | head -1)" "${extra}/ssvwrap.ko"

	display_alert "vendorwrap-gxl modules" "$(cd "${extra}" && ls | tr '\n' ' ')" "info"
	run_host_command_logged depmod -b "${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}" "${kernel_version_family}"
}

# Base image: no vendor driver active (the box boots from eMMC, mainline).
# The wrappers are in the kernel package (so they always match it) but stay
# off; their optional .deb packages (tvbox-setup) remove the line below and
# add the rest: amvdec dtb + video_ucode.bin, libmali, Wi-Fi.
function post_family_tweaks__vendorwrap_gxl_config() {
	cat > "${SDCARD}/etc/modprobe.d/vendorwrap.conf" <<- 'EOF2'
		# tvbox-wrapfirst: built for this kernel, off in the base image (enabled by their packages)
		blacklist ssvwrap
		blacklist mali
	EOF2
	# amvdec overlay kept for its package (needs the vendor DT nodes: inert without it)
	declare dts="${SRC}/cache/vendorwrap-gxl/gxl-amvdec.dts"
	if [[ -f "${dts}" ]]; then
		run_host_command_logged mkdir -p "${SDCARD}/usr/share/tvbox-wrapfirst"
		run_host_command_logged dtc -@ -q -I dts -O dtb -o "${SDCARD}/usr/share/tvbox-wrapfirst/gxl-amvdec.dtbo" "${dts}"
	fi
}

function pre_umount_final_image__vendorwrap_gxl_hold() {
	run_host_command_logged chroot "${MOUNT}" apt-mark hold linux-image-edge-meson64 linux-dtb-edge-meson64
}
