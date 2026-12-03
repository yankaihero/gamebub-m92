# Irem M92 Core for Game Bub (rev4)

Port of the Irem M92 arcade FPGA core (based on the MiSTer M92 core) to the **Game Bub rev4** (AMD/Xilinx Artix-7) handheld platform.

## Key Porting Highlights
- **External SRAM Audio ROM**: Audio ROM mapped to Game Bub external SRAM to fit within Artix-7 BRAM limits.
- **Audio Mixing Fix**: Corrected signed multiplication in `rtl/m92/sound.sv` to eliminate clipping/noise.
- **DIP Switch Defaults**: Initialized `.dip_sw(24'h000000)` in `rtl/custom/m92_gamebub_top.sv` (proper screen orientation and normal boot).
- **Timing Closure (0 Violations)**: Added `constraints/spi_pblock.xdc` to constrain `handheld_top/spi` and achieved full timing closure (`WNS +0.268 ns`, `WHS +0.028 ns`) across all clock domains including 200 MHz `clk_spi_raw`.

## Controls
| Game Bub Button | Arcade Function |
| :--- | :--- |
| **D-Pad** | Up / Down / Left / Right |
| **B / A / Y / X** | Action Buttons 1-4 |
| **Select** | Coin |
| **Start** | 1P Start |

## Build Instructions (WSL / Linux + Vivado)
1. Ensure AMD Vivado (2026.1 or compatible) and Java/Mill are installed.
2. Run `./build_bitstream.sh`.
3. To reproduce 0-violation timing closure on `clk_spi_raw`, apply `constraints/spi_pblock.xdc` to `constrs_1` and run `impl_1` with `Performance_ExplorePostRoutePhysOpt`.

## Pre-built Bitstream
Download `M92Core-gamebub_rev4.bit` from the **Releases** page and place it in your SD card under `cores/yank.m92/`.

## Preparing ROMs (`.m92`)

Game Bub uses the `.m92` extension to associate Irem M92 games with this core. The binary layout is identical to MiSTer / Analogue Pocket `.rom` files (standard `<rom index="0">` output from `.mra`, no custom header).

### Windows (No Python Required — Recommended)
1. Download `tools/convert_m92.bat`.
2. Place `convert_m92.bat`, your MiSTer `.mra` file(s), and the matching MAME `.zip` ROM sets into the same folder.
3. Double-click `convert_m92.bat`. The converted `.m92` files will be generated in a `rom/` subfolder automatically.

### Using `tools/mra2m92.py`
1. Obtain the MiSTer `.mra` file(s) from [Arcade-IremM92_MiSTer](https://github.com/MiSTer-devel/Arcade-IremM92_MiSTer) and the matching MAME `.zip` ROM sets.
2. Run the included Python 3 script (supports converting a single `.mra` file or an entire folder):
```bash
python3 tools/mra2m92.py <mra_file_or_dir> <mame_zip_dir> [output_dir]
```
3. Copy the generated `.m92` file(s) to your Game Bub SD card.

*(Tip: Existing Analogue Pocket Irem M92 `.rom` files can be used directly by renaming the extension to `.m92`.)*
