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
