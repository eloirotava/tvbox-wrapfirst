# tvbox-wrapfirst

Armbian-based images for old TV boxes, on the same edge kernel Armbian ships
for Rockchip and meson64, with the vendor drivers **wrapped, not rewritten**.

This is **not Armbian** and is not supported by the Armbian project. It uses
the [Armbian build framework](https://github.com/armbian/build) untouched,
at a pinned revision, plus `userpatches/` from this repository.

## Wrap first

Where the mainline driver is missing or weak, the vendor driver (source as the
vendor or LibreELEC shipped it, or a blob) is kept untouched and built against
the new kernel through a small compatibility layer. No reverse engineering.

## Boards

| Board | SoC | Status |
|---|---|---|
| MXQ (`aml-s805-mxq`) | Amlogic S805 (meson8b) | in progress: meson8b patch set being moved from 7.2 to 7.3 |
| S905W boxes | Amlogic S905W (meson64) | planned |
| RK322x boxes | Rockchip RK3228/RK3229 | planned |

Each board is tested on one physical box. TV box names cover many different
boards: if yours differs, expect to adapt the device tree.

## Layout

- `userpatches/` – what the Armbian build picks up: board files, kernel config,
  kernel patches (`kernel/archive/meson-7.x`), BSP files.
- `docs/` – notes, and patches kept for reference that are not applied.
- `tools/` – helper scripts (e.g. `patch-check.sh`).
- `.github/workflows/` – builds and checks, run on GitHub Actions.

## Binary components

Blobs are not stored in git where avoidable; builds fetch them from their
public origin, and each is listed in `docs/blobs.md` with origin and license.

## License

Scripts and patches: GPL-2.0 (same as the kernel and the Armbian framework),
unless a file says otherwise.
