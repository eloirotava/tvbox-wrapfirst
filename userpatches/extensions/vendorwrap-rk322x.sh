# vendorwrap-rk322x: RK3228/RK3229 TV boxes (board rk322x-box). The base
# image carries only the NAND driver, built against the kernel of this build:
#   rknandw  Rockchip rk_nand + FTL            (rknand-wrapper)
# Video (rkmpp), GPU (mali) and Wi-Fi (ssvwrap) are separate .deb packages,
# built afterwards against this build's linux-headers (debs-rk322x.yml).
# Enable with ENABLE_EXTENSIONS=vendorwrap-rk322x

declare -g VW_RKNAND_COMMIT="64bc996a6a1655cb676f816dd208b7bec38fe3a3"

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

	display_alert "vendorwrap-rk322x modules" "$(cd "${extra}" && ls)" "info"
	# modules_install ran depmod before extra/ was filled
	run_host_command_logged depmod -b "${tmp_kernel_install_dirs[INSTALL_MOD_PATH]}" "${kernel_version_family}"
}

# rknandw in the initramfs, so the installer and a NAND root work.
function post_family_tweaks__vendorwrap_rk322x_config() {
	cat > "${SDCARD}/etc/modprobe.d/vendorwrap.conf" <<- 'EOF'
		# tvbox-wrapfirst base: NAND through the vendor driver (rknandw)
		blacklist rknand
	EOF
	grep -qx rknandw "${SDCARD}/etc/initramfs-tools/modules" 2> /dev/null ||
		echo rknandw >> "${SDCARD}/etc/initramfs-tools/modules"
	# installer to the internal NAND (eMMC boxes: armbian-install), with the
	# NAND boot chain for factory boxes (blob fetched by sha256, not in git)
	declare kit="${USERPATCHES_PATH}/packages/bsp/rk322x" share="${SDCARD}/usr/share/tvbox-wrapfirst/rk322x"
	run_host_command_logged install -D -m 0755 "${kit}/install-to-internal" "${SDCARD}/usr/local/sbin/install-to-internal"
	run_host_command_logged sh "${USERPATCHES_PATH}/fetch-blobs.sh" "${kit}"
	run_host_command_logged install -D -m 0644 -t "${share}" "${kit}/nand/rk322x-nand-boot-64.bin.zst" "${kit}/nand-boot.cmd"
	run_host_command_logged mkimage -C none -A arm -T script -d "${kit}/nand-boot.cmd" "${share}/nand-boot.scr"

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
	run_host_command_logged mkdir -p "${SRC}/cache/vendorwrap-rk322x"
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
	# kernel package (same name) would leave the box without its NAND.
	run_host_command_logged chroot "${MOUNT}" apt-mark hold linux-image-edge-rockchip linux-dtb-edge-rockchip
}
