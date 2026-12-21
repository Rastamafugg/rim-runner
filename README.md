# Rim Runner

A real-time, 6-DOF *Elite*-style wireframe 3D space engine and prototype cockpit cartridge for the stock TRS-80 Color Computer 1 & 2 (MC6809E, MC6847 VDG, MC6883 SAM, 16 KB RAM minimum, 16 KB ROM at `$C000–$FEFF`).

## Phase 1 Features
- **Video & Timing**: PMODE 4 (`256×192`, 1bpp) double-buffered at `$1000–$27FF` and `$2800–$3FFF`, tear-free SAM page flip in 60 Hz VSYNC IRQ (`$010C`), SAM address-dependent double speed (`1.79 MHz` ROM / `0.895 MHz` RAM).
- **3D Wireframe Pipeline**: 16-bit Q1.14 orthonormal camera and object orientation matrices with true `(cos, sin)` steps, Q5 camera-space mesh vertices, interpolated 16-bit Q12 `1/z` reciprocal projection (zero software division, `< 0.06 px` pre-rounding error), convex backface culling, far-to-near object sorting, and 2D Cohen–Sutherland viewport clipping.
- **Scene & Cockpit**: 20-star 3D starfield, rotating Cobra-style wedge and Coriolis-style octagonal station, 3D radar scanner ellipse with altitude stalks, velocity/pitch-roll/laser/shield gauges, direct PIA0 keyboard matrix scanner, and 6-bit DAC laser SFX (`PIA1_A $FF20`).
- **Performance**: ~11.5 FPS steady-state on stock `coco2b` (`-ramsize 16K`).

## Build
Requires WSL with `lwasm` (lwtools 4.24):

```powershell
.\build.ps1
```

Emits 16 KB `build\rimrunner.rom` and `build\rimrunner.ccc`, plus listing, map, and symbol files.

## Run in MAME
```powershell
& 'D:\retro\coco\mame\mame.exe' coco2b -rompath 'D:\retro\coco\mame\roms' -ramsize 16K -cart 'E:\projects\rim-runner\build\rimrunner.ccc' -window
```

### Controls
- **Pitch**: `W` / `S` or `Up` / `Down`
- **Roll**: `A` / `D` or `Left` / `Right`
- **Yaw**: `Z` / `X`
- **Throttle**: `Q` / `E` or `+` / `-`
- **Lateral / Vertical Thrust**: `J` / `L` and `I` / `K`
- **Fire Pulse Laser**: `Space`

## Verification
```powershell
python tools\test_math3d.py
.\tools\verify_mame.ps1
```

See [docs/3d-engine-architecture.md](docs/3d-engine-architecture.md) for the memory map, fixed-point formats, mesh layout, and cycle budget.
