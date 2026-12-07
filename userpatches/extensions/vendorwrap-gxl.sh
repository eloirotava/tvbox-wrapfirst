# vendorwrap-gxl: Amlogic S905W/S905X boxes (board aml-s9xx-box, P212 dtb)
# with the vendor drivers wrapped, built against the kernel of this build:
#   amvdec   Amlogic media_modules + common_drivers (CoreELEC 6.12): V4L2 M2M
#            H.264/HEVC/VP9 decoder, + DT overlay merged into the P212 dtb
#   mali     ARM Mali Utgard r7p0 kernel side (built, not loaded: no libmali yet)
#   ssvwrap  iComm SSV6051/SSV6256 Wi-Fi
# Enable with ENABLE_EXTENSIONS=vendorwrap-gxl

declare -g VW_AMVDEC_COMMIT="2770a52468bfd197a1fa2b05ddfa07e3faa9256f"
declare -g VW_MALI_COMMIT="177cbfb2b1f86a6a4eac9f0bb142aa6d972150d9"
declare -g VW_SSVWRAP_COMMIT="24fd5717052a602cd0d2edae335d4e9f3d462c32"
# Amlogic decoder firmware (proprietary), from the CoreELEC tree the wrapper's
# vendor/ sources come from; same file as on the reference box.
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

	src="$(vw_gxl_fetch amvdec-wrapper "${VW_AMVDEC_COMMIT}")" || exit_with_error "vendorwrap: fetch amvdec-wrapper"
	run_host_command_logged make -C "${src}" ${kmake}
	for ko in $(find "${src}/build/infra" "${src}/build/media" -name '*.ko'); do
		run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/$(basename "${ko}")" "${ko}"
	done
	run_host_command_logged cp "${src}/dts/gxl-amvdec.dts" "${SRC}/cache/vendorwrap-gxl/"

	src="$(vw_gxl_fetch mali-utgard-wrapper "${VW_MALI_COMMIT}")" || exit_with_error "vendorwrap: fetch mali-utgard-wrapper"
	run_host_command_logged make -C "${src}" ${kmake}
	run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/mali.ko" "${src}/build/mali.ko"

	src="$(vw_gxl_fetch ssvwrap "${VW_SSVWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch ssvwrap"
	run_host_command_logged make -C "${src}" ${kmake} MINIMO=1
	run_host_command_logged install -m 0644 "$(ls "${src}"/out/*/mod/ssvwrap-s.ko | head -1)" "${extra}/ssvwrap.ko"

	display_alert "vendorwrap-gxl modules" "$(cd "${extra}" && ls | tr '\n' ' ')" "info"
	run_host_command_logged depmod -b "${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}" "${kernel_version_family}"
}

function post_family_tweaks__vendorwrap_gxl_config() {
	cat > "${SDCARD}/etc/modprobe.d/vendorwrap.conf" <<- 'EOF'
		# vendor drivers (tvbox-wrapfirst) instead of the mainline ones
		blacklist meson_vdec
		softdep amvdec_ports pre: amvdec_mh264_v4l amvdec_h265_v4l amvdec_vp9_v4l
		blacklist ssv6051
		blacklist ssv6xxx
		blacklist ssv6x5x
		# mali.ko (vendor GPU) is built but not loaded: it needs libmali, not shipped yet; lima stays
		blacklist mali
		options mali vw_gpu_hz=400000000
	EOF
	printf '%s\n' amvdec_ports > "${SDCARD}/etc/modules-load.d/vendorwrap.conf"

	declare fw="${SDCARD}/lib/firmware/video/video_ucode.bin"
	run_host_command_logged mkdir -p "$(dirname "${fw}")"
	run_host_command_logged curl -fsSL -o "${fw}" "${VW_UCODE_URL}"
	echo "${VW_UCODE_SHA256}  ${fw}" | sha256sum -c - || exit_with_error "vendorwrap-gxl: video_ucode.bin checksum"
}

# P212 dtb + amvdec overlay (disables mainline vdec, adds the vendor nodes and
# a CMA pool for codec_mm), merged into a new dtb that extlinux points at.
function pre_umount_final_image__vendorwrap_gxl_dtb() {
	declare base dts="${SRC}/cache/vendorwrap-gxl/gxl-amvdec.dts" ext="${MOUNT}/boot/extlinux/extlinux.conf"
	base="$(ls "${MOUNT}"/boot/dtb*/amlogic/${VW_GXL_DTB}.dtb 2> /dev/null | head -1)"
	[[ -n "${base}" && -f "${dts}" ]] || exit_with_error "vendorwrap-gxl: ${VW_GXL_DTB}.dtb or gxl-amvdec.dts missing"
	run_host_command_logged dtc -@ -q -I dts -O dtb -o "${SRC}/cache/vendorwrap-gxl/gxl-amvdec.dtbo" "${dts}"
	run_host_command_logged fdtoverlay -i "${base}" -o "$(dirname "${base}")/${VW_GXL_DTB}-amvdec.dtb" "${SRC}/cache/vendorwrap-gxl/gxl-amvdec.dtbo"
	if [[ -f "${ext}" ]]; then
		sed -i "s|${VW_GXL_DTB}\.dtb|${VW_GXL_DTB}-amvdec.dtb|" "${ext}"
		display_alert "extlinux" "$(grep -E '^\s*fdt' "${ext}")" "info"
	fi
	run_host_command_logged chroot "${MOUNT}" apt-mark hold linux-image-edge-meson64 linux-dtb-edge-meson64
}
