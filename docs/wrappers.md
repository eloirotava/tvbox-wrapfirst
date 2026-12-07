# Vendor wrappers per board

Each wrapper keeps the vendor driver untouched and builds it against the
current kernel through a compatibility layer. The image build compiles them
against the kernel of the same build, so kernel and modules always match.

| Board | Part | Repository | State |
|---|---|---|---|
| RK322x | NAND (rk_nand + FTL) | [rknand-wrapper](https://github.com/eloirotava/rknand-wrapper) | public |
| RK322x | Video (MPP: RKVDEC + VPU2) | [rkmpp-wrapper](https://github.com/eloirotava/rkmpp-wrapper) | public |
| RK322x | GPU (Mali Utgard r7p0) | [mali-utgard-wrapper](https://github.com/eloirotava/mali-utgard-wrapper) | public |
| RK322x | Wi-Fi (SSV6051/SSV6256) | [ssvwrap](https://github.com/eloirotava/ssvwrap) | public |
| S905W | Video (amvdec GXL) | [amvdec-wrapper](https://github.com/eloirotava/amvdec-wrapper) | public |
| S905W | GPU (Mali-450) | [mali-utgard-wrapper](https://github.com/eloirotava/mali-utgard-wrapper) | public |
| S905W | Wi-Fi | [ssvwrap](https://github.com/eloirotava/ssvwrap) | public |
| S805 | NAND | [amlnf](https://github.com/eloirotava/amlnf) (port, in the image today) | public; vendor wrapper not published yet |
| S805 | Wi-Fi | [ssv6xxx](https://github.com/eloirotava/ssv6xxx) (in the image today), ssvwrap | public |
| S805 | Video (amports 3.10) | – | not published yet |
| S805 | Audio (sound/soc/aml/m8) | – | not published yet |
| S805 | SDIO (aml_sdio) | – | not published yet |
| S805 | GPU (Mali r5p1) | – | not published yet |
| all | Common compat headers | [vendorwrap](https://github.com/eloirotava/vendorwrap) | public |
