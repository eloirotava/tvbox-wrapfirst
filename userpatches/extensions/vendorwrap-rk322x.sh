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
declare -g VW_VENDORWRAP_COMMIT="24493a6493f0a05ab74fbe9ee4bb2f4cb8adcd77" # shared compat headers for mali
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
	declare vw; vw="$(vw_fetch vendorwrap "${VW_VENDORWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch vendorwrap"
	run_host_command_logged make -C "${src}" ${kmake} VENDORWRAP="${vw}"
	run_host_command_logged "${KERNEL_COMPILER}strip" --strip-debug -o "${extra}/mali.ko" "${src}/build/mali.ko"

	src="$(vw_fetch ssvwrap "${VW_SSVWRAP_COMMIT}")" || exit_with_error "vendorwrap: fetch ssvwrap"
	run_host_command_logged make -C "${src}" ${kmake} MINIMO=1
	run_host_command_logged install -m 0644 "$(ls "${src}"/out/*/mod/ssvwrap-s.ko | head -1)" "${extra}/ssvwrap.ko"

	display_alert "vendorwrap-rk322x modules" "$(cd "${extra}" && ls)" "info"
	# modules_install ran depmod before extra/ was filled
	run_host_command_logged depmod -b "${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}" "${kernel_version_family}"
}

# Base image: only the NAND is active (rknandw, in the initramfs, so the
# installer and a NAND root work). The other wrappers are in the kernel
# package (so they always match it) but stay off; the optional .deb packages
# (tvbox-setup) remove their line below and do the rest (overlay, firmware,
# userspace).
function post_family_tweaks__vendorwrap_rk322x_config() {
	cat > "${SDCARD}/etc/modprobe.d/vendorwrap.conf" <<- 'EOF'
		# tvbox-wrapfirst base: NAND through the vendor driver (rknandw)
		blacklist rknand
		# built for this kernel, off in the base image (enabled by their packages)
		blacklist ssvwrap
		blacklist mali
		blacklist rkmppw
	EOF
	grep -qx rknandw "${SDCARD}/etc/initramfs-tools/modules" 2> /dev/null ||
		echo rknandw >> "${SDCARD}/etc/initramfs-tools/modules"

	# MPP overlay kept for its package, not enabled
	declare dts="${SRC}/cache/vendorwrap-rk322x/rk3229-mpp.dts"
	if [[ -f "${dts}" ]]; then
		run_host_command_logged mkdir -p "${SDCARD}/usr/share/tvbox-wrapfirst"
		run_host_command_logged dtc -@ -q -I dts -O dtb -o "${SDCARD}/usr/share/tvbox-wrapfirst/rk3229-mpp.dtbo" "${dts}"
	fi
}

# gen-overlay.py (rknand): builds the NAND overlay from the phandles of the
# very rk322x-box.dtb in the image; a precompiled .dtbo would point at the
# wrong pins as soon as the dtb changes.
declare -g VW_GENOVERLAY_URL="https://raw.githubusercontent.com/eloirotava/rknand/0f06590d91490065b92e85746bcc66a73915892a/gen-overlay.py"

function pre_umount_final_image__vendorwrap_rk322x_boot() {
	declare env="${MOUNT}/boot/armbianEnv.txt" ov="${MOUNT}/boot/overlay-user"
	declare dtb overlays=""
	dtb="$(ls "${MOUNT}"/boot/dtb*/rk322x-box.dtb 2> /dev/null | head -1)"
	[[ -n "${dtb}" ]] || exit_with_error "vendorwrap-rk322x: rk322x-box.dtb not found in /boot"
	mkdir -p "${ov}"

	# NAND controller for rknandw (and eMMC node off, they share pins)
	declare gen="${SRC}/cache/vendorwrap-rk322x/gen-overlay.py"
	run_host_command_logged curl -fsSL -o "${gen}" "${VW_GENOVERLAY_URL}"
	run_host_command_logged python3 "${gen}" "${dtb}" "${SRC}/cache/vendorwrap-rk322x/nand-vendor.dts"
	run_host_command_logged dtc -@ -q -I dts -O dtb -o "${ov}/nand-vendor.dtbo" "${SRC}/cache/vendorwrap-rk322x/nand-vendor.dts"
	overlays="nand-vendor"
	# (rk3229-mpp is enabled by its package)

	if grep -q '^user_overlays=' "${env}"; then
		sed -i "s/^user_overlays=\(.*\)/user_overlays=\1 ${overlays}/" "${env}"
	else
		echo "user_overlays=${overlays}" >> "${env}"
	fi
	# larger atomic DMA pool, as on the reference box (rknandw)
	if grep -q '^extraargs=' "${env}"; then
		grep -q 'coherent_pool=' "${env}" || sed -i 's/^extraargs=\(.*\)/extraargs=\1 coherent_pool=2M/' "${env}"
	else
		echo "extraargs=coherent_pool=2M" >> "${env}"
	fi
	display_alert "armbianEnv" "$(grep -E '^(user_overlays|extraargs)=' "${env}" | tr '\n' ' ')" "info"

	# The wrappers are built for this kernel only: an upgrade to Armbian's
	# kernel package (same name) would leave the box without NAND/VPU/Wi-Fi.
	run_host_command_logged chroot "${MOUNT}" apt-mark hold linux-image-edge-rockchip linux-dtb-edge-rockchip
}
