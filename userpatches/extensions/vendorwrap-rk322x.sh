# vendorwrap-rk322x: RK3228/RK3229 TV boxes (board rk322x-box) with the vendor
# drivers wrapped, built against the kernel of this very build:
#   rknandw  Rockchip rk_nand + FTL            (rknand-wrapper)
#   rkmppw   Rockchip MPP: RKVDEC + VPU2/VEPU2 (rkmpp-wrapper, + DT overlay)
#   mali     ARM Mali Utgard r7p0 kernel side  (mali-utgard-wrapper)
#   ssvwrap  iComm SSV6051/SSV6256 Wi-Fi       (ssvwrap)
# Enable with ENABLE_EXTENSIONS=vendorwrap-rk322x

declare -g VW_RKNAND_COMMIT="64bc996a6a1655cb676f816dd208b7bec38fe3a3"
declare -g VW_RKMPP_COMMIT="0b36251a8aad063d6fa4530c3550b53ed18e512a"
declare -g VW_MALI_COMMIT="177cbfb2b1f86a6a4eac9f0bb142aa6d972150d9"
declare -g VW_SSVWRAP_COMMIT="24fd5717052a602cd0d2edae335d4e9f3d462c32"

# clone REPO COMMIT -> prints the source dir
function vw_fetch() {
	declare repo="$1" commit="$2" src="${SRC}/cache/sources/vw-$1"
	rm -rf "${src}"
	git clone --quiet "https://github.com/eloirotava/${repo}.git" "${src}" >&2 &&
		git -C "${src}" checkout --quiet "${commit}" >&2 &&
		echo "${src}"
}

# Modules go in the kernel package, in extra/, so kernel and wrappers always
# come from the same build. A wrapper that fails to build fails the build:
# an image without its NAND driver must not come out by accident.
function pre_package_kernel_image__vendorwrap_rk322x_modules() {
	declare extra="${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}/lib/modules/${kernel_version_family}/extra"
	declare kmake="ARCH=arm CROSS_COMPILE=${KERNEL_COMPILER} KDIR=${kernel_work_dir}"
	declare src
	run_host_command_logged mkdir -p "${extra}"

	src="$(vw_fetch rknand-wrapper "${VW_RKNAND_COMMIT}")" || exit_with_error "vendorwrap: fetch rknand-wrapper"
	run_host_command_logged make -C "${src}" ${kmake}
	run_host_command_logged install -m 0644 "${src}/build/rknandw-s.ko" "${extra}/rknandw.ko"

	src="$(vw_fetch rkmpp-wrapper "${VW_RKMPP_COMMIT}")" || exit_with_error "vendorwrap: fetch rkmpp-wrapper"
	run_host_command_logged make -C "${src}" ${kmake}
	run_host_command_logged install -m 0644 "${src}/build/rkmppw-s.ko" "${extra}/rkmppw.ko"
	run_host_command_logged mkdir -p "${SRC}/cache/vendorwrap-rk322x"
	run_host_command_logged cp "${src}/dts/rk3229-mpp.dts" "${SRC}/cache/vendorwrap-rk322x/"

	src="$(vw_fetch mali-utgard-wrapper "${VW_MALI_COMMIT}")" || exit_with_error "vendorwrap: fetch mali-utgard-wrapper"
	run_host_command_logged make -C "${src}" ${kmake}
	run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/mali.ko" "${src}/build/mali.ko"

	src="$(vw_fetch ssvwrap "${VW_SSVWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch ssvwrap"
	run_host_command_logged make -C "${src}" ${kmake} MINIMO=1
	run_host_command_logged install -m 0644 "$(ls "${src}"/out/*/mod/ssvwrap-s.ko | head -1)" "${extra}/ssvwrap.ko"

	display_alert "vendorwrap-rk322x modules" "$(cd "${extra}" && ls)" "info"
	# modules_install ran depmod before extra/ was filled
	run_host_command_logged depmod -b "${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}" "${kernel_version_family}"
}

# Configuration as on the reference box: vendor drivers instead of the
# mainline ones; the MPP needs its DT overlay; rknandw in the initramfs so a
# NAND root can be used later.
function post_family_tweaks__vendorwrap_rk322x_config() {
	cat > "${SDCARD}/etc/modprobe.d/vendorwrap.conf" <<- 'EOF'
		# vendor drivers (tvbox-wrapfirst) instead of the mainline ones
		blacklist hantro_vpu
		blacklist rockchip_vdec
		blacklist ssv6051
		blacklist ssv6xxx
		blacklist ssv6x5x
		blacklist rknand
		# mali.ko (vendor GPU) is built but not loaded: it needs libmali, not shipped yet; lima stays
		blacklist mali
		options mali vw_gpu_hz=300000000
	EOF
	printf "%s\n" rkmppw > "${SDCARD}/etc/modules-load.d/vendorwrap.conf"
	grep -qx rknandw "${SDCARD}/etc/initramfs-tools/modules" 2> /dev/null ||
		echo rknandw >> "${SDCARD}/etc/initramfs-tools/modules"

	# DT overlay for the MPP, compiled here and enabled as a user overlay
	declare dts="${SRC}/cache/vendorwrap-rk322x/rk3229-mpp.dts"
	if [[ -f "${dts}" ]]; then
		run_host_command_logged mkdir -p "${SDCARD}/boot/overlay-user"
		run_host_command_logged dtc -@ -q -I dts -O dtb -o "${SDCARD}/boot/overlay-user/rk3229-mpp.dtbo" "${dts}"
	else
		display_alert "vendorwrap-rk322x" "rk3229-mpp.dts missing (kernel cached?), MPP overlay not added" "wrn"
	fi
}

function pre_umount_final_image__vendorwrap_rk322x_overlay() {
	[[ -f "${MOUNT}/boot/overlay-user/rk3229-mpp.dtbo" ]] || return 0
	if grep -q '^user_overlays=' "${MOUNT}/boot/armbianEnv.txt"; then
		sed -i 's/^user_overlays=\(.*\)/user_overlays=\1 rk3229-mpp/' "${MOUNT}/boot/armbianEnv.txt"
	else
		echo "user_overlays=rk3229-mpp" >> "${MOUNT}/boot/armbianEnv.txt"
	fi
	display_alert "armbianEnv" "$(grep user_overlays "${MOUNT}/boot/armbianEnv.txt")" "info"
}
