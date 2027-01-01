# Rim Runner

A real-time, 6-DOF *Elite*-style wireframe 3D space engine and prototype cockpit cartridge for the TRS-80 Color Computer 1, 2, and 3 (MC6809E, MC6847 VDG, MC6883 SAM, 16 KB RAM minimum, 16 KB ROM at `$C000–$FEFF`).

## Phase 2 Features

- Double-buffered 256×192 graphics with six-axis flight and a 3D scanner. CoCo 1/2 uses PMODE 4. CoCo 3 uses native four-color GIME graphics with faction and instrument colors.
- A neutral Coriolis station and hostile Cobra and Viper fighters with fixed-point pursuit, peel-away passes, and automatic respawn.
- Pulse-laser targeting, hit feedback, 3D explosion streaks, forward and aft shield damage and recharge, and six-bit DAC sound.
- Convex wireframe culling and far-to-near sorting, with 3D near-plane clipping before 2D viewport clipping.
- Binary suns, two planets and a moon, with optional fixed constellations and up to three player-selectable detail levels.
- [MAME performance and target verification](docs/3d-engine-architecture.md#build-and-verification).

## Build
Requires Python 3 and `lwasm` (lwtools 4.24) in WSL.

```powershell
.\build.ps1
```

The default builds both cartridges and their shared `build/rimrunner.dsk`. Use
`-Target coco2` or `-Target coco3` for a single platform. CoCo 1/2 builds emit an
unpadded `build/rimrunner-coco2.ccc` and a padded 16 KiB `.rom`, and update the legacy
`build/rimrunner.*` files. CoCo 3 builds emit a four-bank, 64 KiB
`build/rimrunner-coco3.rom` for the Game Master Cartridge. Both targets emit matching
`.lst`, `.map`, and `.sym` files. The shared disk includes the
[RRSN v2 scenario event runner](docs/scenario-format.md).

## Run in MAME
```powershell
& 'D:\retro\coco\mame\mame.exe' coco2b -rompath 'D:\retro\coco\mame\roms' -ramsize 16K -cart 'E:\projects\rim-runner\build\rimrunner.ccc' -window
```

For CoCo 3, set the Multi-Pak front-panel switch to Slot 1, mount the disk in the Slot 4 controller, and select an RGB monitor in MAME for the intended palette.

```powershell
& 'D:\retro\coco\mame\mame.exe' coco3 -rompath 'D:\retro\coco\mame\roms' -ext multi -ext:multi:slot1 gmc -ext:multi:slot4 fdc -cart2 build/rimrunner-coco3.rom -flop1 build/rimrunner.dsk -window
```

### Controls
- **Pitch**: `W` / `S` or `Up` / `Down`
- **Roll**: `A` / `D` or `Left` / `Right`
- **Difficulty**: `R` toggles Easy, which lights the dot beside `P/R`. Hold `F` with a roll direction in Easy to match the station's spin rate. In Normal, feather the roll keys to match the spin.
- **Yaw**: `Z` / `X`
- **Throttle**: `Q` / `E` or `+` / `-`
- **Lateral / Vertical Thrust**: `M` / `L` and `I` / `K`
- **Fire Pulse Laser**: `Space`
- **Cycle detail**: `O`
- **Impulse cruise**: `J`

Approach the Coriolis from its rectangular-slot side at low forward throttle. Stay centered and match the slot's rotation until you fly through the entrance. A successful dock flashes a rectangle around the reticle, refills shields and laser energy, and sets up another approach with throttle at zero.

## Verification
```powershell
python tools\test_math3d.py
.\tools\verify_mame.ps1
```

See [docs/3d-engine-architecture.md](docs/3d-engine-architecture.md) for the memory map, fixed-point formats, mesh layout, and cycle budget.
