# Rim Runner

A real-time, 6-DOF *Elite*-style wireframe 3D space engine and prototype cockpit cartridge for the stock TRS-80 Color Computer 1 & 2 (MC6809E, MC6847 VDG, MC6883 SAM, 16 KB RAM minimum, 16 KB ROM at `$C000–$FEFF`).

## Phase 2 Features

- A double-buffered 256×192 PMODE 4 cockpit with six-axis flight and a 3D scanner.
- A neutral Coriolis station and hostile Cobra and Viper fighters with fixed-point pursuit, peel-away passes, and automatic respawn.
- Pulse-laser targeting, hit feedback, 3D explosion streaks, forward and aft shield damage and recharge, and six-bit DAC sound.
- Convex wireframe culling and far-to-near sorting, with 3D near-plane clipping before 2D viewport clipping.
- 9.00 FPS over 120 jiffies in MAME `coco2b -ramsize 16K`.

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
