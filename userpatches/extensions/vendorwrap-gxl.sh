# vendorwrap-gxl: Amlogic S905W/S905X boxes (board aml-s9xx-box). The image is
# plain Armbian edge (it boots from eMMC with mainline drivers); this only
# holds the kernel packages, because the driver packages (debs-gxl.yml:
# amvdec + video_ucode, mali, ssvwrap) are built against this build's
# linux-headers and only load on that exact kernel.
# Enable with ENABLE_EXTENSIONS=vendorwrap-gxl

function pre_umount_final_image__vendorwrap_gxl_hold() {
	run_host_command_logged chroot "${MOUNT}" apt-mark hold linux-image-edge-meson64 linux-dtb-edge-meson64
}
