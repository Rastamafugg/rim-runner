# Rim Runner engine architecture

Rim Runner is a PMODE 4 cartridge prototype for the NTSC TRS-80 Color Computer 1 and 2 with an MC6809E, MC6847 video display generator (VDG), MC6883 synchronous address multiplexer (SAM), and at least 16 KB of RAM. The opening arena places a neutral Coriolis station to the left, a hostile Cobra near the reticle, and a hostile Viper interceptor on the right. On a 32 KB MAME CoCo 2 with a Multi-Pak Interface (MPI) and the Rim Runner floppy, the center fighter is a disk-loaded Krait.

## Controls

| Action | CoCo keys |
|---|---|
| Pitch up / down | W / S or Up / Down |
| Roll left / right | A / D or Left / Right |
| Yaw left / right | Z / X |
| Translate left / right | J / L |
| Translate up / down | I / K |
| Increase / decrease forward or reverse throttle | Q / E or + / − |
| Pulse laser | Space |
| Save / reload Commander on floppy | V / N |

PIA0 is the first peripheral interface adapter. The scanner writes one active-low column to its port B at `$FF02` and samples the active-low row bits at port A, `$FF00`. Rows and columns are numbered from zero. The dash key is row 5, column 5. Plus is Shift (row 6, column 7) held with semicolon (row 5, column 3). The arrow keys and Space are on row 3 at columns 3 through 7. These bindings follow the MAME CoCo keyboard matrix and the reference cartridge scanner. [MAME CoCo 1/2 keyboard definition](https://github.com/mamedev/mame/blob/master/src/mame/trs/coco12.cpp)

## Memory map

| Address range | Use |
|---|---|
| `$0000–$0108` | Color BASIC low RAM |
| `$0109–$010B` | NMI hook, temporarily redirected to RAM during floppy access |
| `$010C–$010E` | Color BASIC IRQ hook, a three-byte extended `JMP irq_handler` installed by the cartridge |
| `$010F–$01FF` | System stack reservation, growing down from `S=$0200` |
| `$0200–$02F8` | Active direct-page state with `DP=$02` during flight |
| `$0300–$04CA` | Matrices, object data, projected vertices, face flags and combat scratch |
| `$0600–$0637` | Commander fields and disk state |
| `$0900–$09FF` | Save readback buffer |
| `$0C00–$0CFF`, `$0D00–$0DFF` | Disk directory and Commander sector buffers |
| `$0E00–$0F53` | Copied MPI and FDC trampoline |
| `$1000–$27FF` | FB0, viewport at `$1000–$21FF`, cockpit at `$2200–$27FF` |
| `$2800–$3FFF` | FB1, viewport at `$2800–$39FF`, cockpit at `$3A00–$3FFF` |
| `$4000–$7FFF` | Disk mesh overlay window on hybrid systems |
| `$8000–$BFFF` | System ROM window, managed by the CoCo |
| `$C000–$FEFF` | Cartridge ROM window, with entry at `$C000` |
| `$FF00–$FFEF` | Hardware I/O and SAM controls |
| `$FFF0–$FFFF` | System interrupt and reset vectors |

The 16 KB cartridge file holds code and data from `$C000` to the exclusive `rom_end` symbol, then uses `$FF` padding. The last 256 file bytes complete the physical image size. The engine never executes or reads cartridge data from the I/O page. The build checks the entry address, exclusive ROM and RAM ends, and both framebuffer boundaries.

## Video and frame ownership

Each framebuffer is 6,144 bytes, arranged as 192 rows of 32 bytes with the leftmost pixel in bit 7. SAM video mode 6 and VDG control byte `$F8` select 256×192 one-bit PMODE 4. The renderer owns the hidden buffer. When a frame is complete it publishes `swap_req` and waits. The IRQ acknowledges the PIA0 CB1 falling edge, changes the SAM display offset during vertical blank, exchanges the front and back pointers, and clears the request. The IRQ writes to `$0200` and `$0202` as big-endian, 16-bit wrapping counters.

The viewport covers columns 0–255 and rows 0–143. Clearing the 4,608 bytes uses 32 six-byte `PSHU D,X,Y` writes per iteration, for 24 iterations. Startup copies the 1,536-byte static cockpit into both pages. Before drawing live instruments, each frame restores 292 bytes from the static bitmap for the scanner, speed, energy and shield bars, and attitude ticks. The SAM writes `STA $FFD8` and `STA $FFD7` select address-dependent speed, with nominal 1.7898 MHz ROM accesses and 0.8949 MHz RAM accesses.

For exact frame measurement, sample the `jiffy_tick` word at `$0200` and the `frame_count` word at `$0202` after startup, then take both samples again after an interval. Calculate each delta modulo 65,536. Presented frames per second equal the frame delta multiplied by the emulator's field rate and divided by the jiffy delta.

## Camera and fixed-point math

| Value | Representation |
|---|---|
| Camera, model, and combined render matrices | Nine row-major signed Q1.14 words (18 bytes). A stored 16,384 represents +1. |
| Camera matrix for stars, movement, and the attitude indicator | Nine signed Q1.7 bytes. Components are rounded with `(word + 64) >> 7` and clamped to −127 through +127. The cache and its movement transpose are refreshed at startup and when the Q1.14 camera basis changes. |
| Player and object positions, object velocity | Three signed Q8.8 values. Positions wrap in a 256-unit sector. Velocity is displacement per simulation step. |
| Mesh vertices and stars | Signed 8-bit integer coordinates in mesh or sector units. |
| Object-relative positions and camera-space centers | Signed 16-bit Q4 words in sixteenths of a world unit. |
| Star-relative positions | Signed bytes with a shared fractional translation correction in camera space. |
| Mesh offsets and projection inputs | Signed 16-bit Q5 words in thirty-seconds of a world unit. The extra bit reduces pre-rounding projection error. |
| Depth reciprocal | 512-byte ROM table of unsigned Q12 words. For integer depths 12–255, `inv_z = round(100 * 4096 / z)`. Entries below 12 are zero. |
| Projected coordinates | Signed 16-bit pixel coordinates until clipped. |

The world-to-camera matrix changes with pitch in the Y/Z plane, roll in X/Y, and yaw in X/Z. The three translations are independent in camera coordinates. The transpose of the camera matrix takes local velocity into the world frame. The raw Q7 velocity dot product shifted right by one gives a Q8.8 displacement of approximately one quarter unit per throttle unit per frame. Throttle starts at +1, ranges from −4 to +8, and changes by one unit every four completed simulation steps while held. Lateral and vertical thrust use ±4. The prototype advances one simulation step per displayed frame, so motion per second varies with the presentation rate.

The rotation update computes both rows from the old pair as `a' = c*a − s*b` and `b' = s*a + c*b`. The sine and cosine are signed Q1.14 constants. Each component accumulates two products at full precision and rounds once. Player input uses `s = ±8/128`, approximately 3.6° per simulation step. The Cobra banks in the X/Z plane and the Viper in the X/Y plane. Their sine step is ±5/128 according to lateral velocity. The station rotates in the Y/Z plane with `s = −4/128`. Modified Gram-Schmidt normalizes the first row, subtracts its projection from the second row, normalizes the second, and rebuilds the third with a cross product. The normalization applies one Newton correction with gain `1 + (1 − dot(row,row))/2`. Repair runs at distinct step numbers modulo eight. Cobra uses 0, the camera uses 2 if it has rotated since its previous repair, Coriolis uses 4, and Viper uses 6.

The renderer transposes each model basis into an 18-byte scratch matrix and composes it with the camera basis using nine Q1.14 dot products. The signed word multiply combines four unsigned byte products in direct-page scratch and applies sign corrections to the high word. Each mesh dot skips zero coordinates and uses two inline byte multiplies per nonzero coefficient and vertex component. It adds the partial products directly to a signed 24-bit accumulator and rounds with `(dot + 256) >> 9` to retain five fractional bits. The renderer doubles the Q4 camera-space center before adding the Q5 mesh offset. Camera-space centers use Q1.14 matrix dots with Q4 inputs and outputs. The culling transform rounds its mesh-space coordinates to whole units for the face planes. Normal components of +1 and −1 use the corresponding addition or subtraction directly.

The mesh and center projector uses `(z_q5 + 16) >> 5` to select the reciprocal table entry and rejects rounded depths outside 12–255. It uses the remaining depth fraction to linearly interpolate with the adjacent entry, clamping at the table boundaries. Perspective uses `sx = 128 + ((x_q5 * inv_z + 65536) >> 17)` and `sy = 72 − ((y_q5 * inv_z + 65536) >> 17)`. The bias rounds the signed offset to the nearest integer, with ties toward positive infinity. Four byte multiplies produce the high word needed for each component. The direct-page merge propagates the carry from the discarded low word and corrects the sign before the final shift. For `x=20, z=50`, the Q5 x value is 640 and the table entry is 8192, which gives a 40-pixel x offset.

## Scene, mesh format, and visibility

The starfield holds 20 seeded points in the wrapping sector. The star renderer subtracts the rounded ship origin with wrapping byte arithmetic and transforms the result with signed-byte Q1.7 dots. It rotates the common fraction between the rounded and actual origin once per frame and subtracts that correction from each dot to preserve fractional translation. It checks depth first. For visible depths it takes the rounded high byte of the nearest Q12 reciprocal entry, giving an unsigned Q4 factor without interpolation. It checks the x coordinate before calculating y and plots one pixel for each visible star. Object centers subtract the player position truncated to Q4 and wrap each relative axis to the signed range from −128 to 127 15/16 units.

The engine transforms the three centers once per simulation step. Targeting, enemy range checks, rendering, and the scanner share those centers. Three comparisons sort object indices by signed camera-space depth, farthest first. Each mesh is convex and uses outward support planes `n dot p = d`. Culling transforms the center-to-camera displacement into mesh coordinates, then uses a signed 24-bit sum to mark faces for which the eye lies strictly outside the face plane. An edge is eligible if either adjacent face is marked. Sorting orders entire wireframes, with no filled-face occlusion or depth buffer.

The RAM object array at `objects` holds three 37-byte records. The engine copies their initial data from ROM on boot and after a hull breach.

| Offset | Field |
|---|---|
| 0 | Mesh pointer, 2 bytes |
| 2 | Q1.14 orientation matrix, 18 bytes |
| 20 | Q8.8 world position, 6 bytes |
| 26 | Q8.8 velocity, 6 bytes |
| 32 | State/type flags for station, hostile, explosion, respawn delay, and peel-away |
| 33 | Hit points |
| 34 | Enemy shot cooldown in simulation steps |
| 35 | Explosion or respawn countdown |
| 36 | Peel-away countdown |

Mesh records are concatenated in this order. Words are big-endian.

| Record | Encoding |
|---|---|
| Header | Three unsigned bytes for vertex, face, and edge counts |
| Vertex | Signed x, y, z bytes, up to 16 vertices |
| Face | Signed nx, ny, nz bytes, then signed 16-bit plane constant d, up to 16 faces |
| Edge | Two byte offsets into eleven-byte vertex records, then two unsigned face indices |

Each vertex record contains signed 16-bit screen x/y, a one-byte status, and signed Q5 camera x/y/z. Status 0 is a rejected depth, 1 is inside the viewport, and 2 calls for viewport clipping. The Cobra wedge has 7 vertices. The station uses two connected octagonal rings and 16 vertices. The Viper interceptor uses a tapered nose and a deep rear fin, with 6 vertices, 11 edges, and 7 faces. The asset generator derives support planes and edge adjacency from quantized convex geometry and checks `V − E + F = 2` for each mesh.

Edges against the near plane use the stored camera vectors. Two hidden endpoints reject the edge. For a crossing edge, eight restoring division steps calculate the fraction `(12 − z_hidden) / (z_visible − z_hidden)` in unsigned Q0.8. The engine interpolates x and y, sets z to 12 exactly, and projects this temporary endpoint. It handles an endpoint on the plane directly. The resulting pair then goes through the viewport clipper. A shared vertex record keeps its original camera coordinates for subsequent edges.

Edges with two viewport-valid endpoints go directly to Bresenham. For other edges at valid depths, Cohen-Sutherland clipping classifies each endpoint with a four-bit viewport outcode. An edge with a common outcode bit is rejected. For crossing edges, the clipper intersects the endpoint with the selected border, using a 32-bit magnitude product and 16-bit restoring integer division. The clipped line uses inclusive endpoints. The 8-bit major-axis Bresenham kernel keeps the error in register A and specializes the row stride for each direction. Horizontal lines fill whole bytes between masked endpoints. Vertical lines advance by 32 bytes per pixel.

## Combat, AI, and respawn

Cobra and Viper start with two hit points. Space fires a five-step pulse cycle, costs eight of 32 laser energy units, and draws converging beams for two steps. Energy recovers by one unit every four simulation steps. The lock brackets use the closest active hostile with a center beyond the near plane and within ten screen pixels of the reticle on both axes. A hit deducts one hit point and draws a three-step cross at the reticle. A kill increments the 16-bit `kills` counter.

Hostiles steer toward the player's wrapped world position. Per axis, the controller takes one sixteenth of the displacement, caps the desired velocity at 1.1875 units per step, then applies one quarter of the difference between desired and current velocity. When all three world deltas are within 24 units, the hostile commits to a 36-step lateral peel while keeping the sign of its depth velocity. Pursuit resumes after the peel. The camera-space engagement box extends 49 units on x, 38 on y, and 76 on z in either direction. Cobra and Viper use 24- and 29-step firing cooldowns, respectively.

On destruction, the hostile stops at its world position. Ten fixed world directions are rotated into camera space. Each projected streak uses an expanding head and a tail lagging six steps, both passed through the normal near-plane and screen clippers. The explosion renders for 18 steps, followed by a six-step respawn delay. The fighter returns with full hit points at a flank offset transformed from camera-local to world coordinates. Exploding and respawning fighters are excluded from targeting, firing, and the scanner.

## Cockpit, shields, and DAC

Rows 144–191 hold the dashboard. The left instrument shows signed speed and pitch/roll. The scanner maps active contacts onto an x/z ellipse and draws their camera-y altitude stalks. Distant contacts clamp to the interior of the ellipse. The right instrument has live laser energy and separate 32-unit forward and aft shield bars. Each shield fills a single pixel row. The renderer restores the five touched bytes on each row from the static bitmap before painting the current fill.

An incoming shot paints a brief bolt and applies eight damage to `shield_fwd` for nonnegative camera z or `shield_aft` for negative z. Each shield recharges one unit every eight steps. A shot on an already empty shield freezes the arena and flashes the hull-breach marker for 12 steps. The reset restores the player, shields, flight attitude, and arena while preserving the kill tally.

The six-bit DAC uses PA7–PA2 of PIA1 at `$FF20`. Misses use a descending square pulse. Hits, shield impacts, and explosions use linear-feedback shift register noise at distinct sample rates or durations. The DAC returns to its idle value of `$80` after playback. IRQs remain enabled.

| Symbol | Address | Use |
|---|---|---|
| `target_lock` | `$020F` | Hostile inside reticle window |
| `kills` | `$029C` | 16-bit kill tally |
| `shield_fwd`, `shield_aft` | `$029E`, `$029F` | Live shield units |
| `hit_flash`, `enemy_flash` | `$02A0`, `$02A1` | Flash duration counters |
| `enemy_side`, `hull_breach` | `$02A2`, `$02A3` | Front/aft bolt selection and breach countdown |
| `scanner_contacts`, `near_clip_count` | `$02A8`, `$02AA` | Contact and near-plane intersection counts for the rendered frame |

## Build and verification

Run `.\build.ps1` with lwasm 4.24 available in WSL and Python 3.9 or newer on PATH. The build treats assembler warnings as failures and checks the object, vertex, ROM and RAM bounds. It outputs 16,384-byte `rimrunner.rom` and `rimrunner.ccc` files, a 161,280-byte `rimrunner.dsk`, and the assembly listing, map, and symbols. Run `python -B tools/gen_assets.py` to regenerate mesh, bitmap, and reciprocal tables.

Run `python -B tools/test_math3d.py` for the fixed-point tests, including the Viper's convex topology and 180-step spawn-view comparisons. Maximum pre-rounding error was 0.0378 px for Cobra, 0.0399 px for Coriolis, and 0.0306 px for Viper.

Run `.\tools\verify_mame.ps1` for the 16 KB `coco2b` verification. The Step 5 build passed with 70 presentations across 480 jiffies, or 8.75 frames/s at 60 jiffies/s. The harness checks ROM mesh fallback, boot contacts, keyboard flight, autonomous pursuit and peel-away, lock, damage, kill tally, DAC writes, explosion and respawn, near-plane clipping, and shield damage, recharge, and breach recovery. It writes six screenshots under `build/`.

Run `.\tools\verify_hybrid.ps1` to verify the 32 KB hybrid in MAME 0.277. The harness sets the virtual MPI front-panel switch to Slot 1 in `build/verify-hybrid-cfg/coco2b.cfg`. The corresponding interactive command after the harness has created that configuration is:

```powershell
& 'D:\retro\coco\mame\mame.exe' coco2b -rompath 'D:\retro\coco\mame\roms' -ramsize 32K `
  -ext multi -ext:multi:slot4 fdc -ext:multi:slot4:fdc:wd17xx:0 35dd `
  -cart2 build/rimrunner.ccc -flop1 build/rimrunner.dsk -cfg_directory build/verify-hybrid-cfg -window
```

The harness compared the `RIM1` directory and all 1,533 mesh bytes with the image, then observed the ROM renderer read Krait edges directly from overlay RAM. The Krait begins at `$411E`. The run presented 68 frames over 480 jiffies, or 8.50 frames/s in nominal 1.79 MHz ROM mode, and captured `build/verify_hybrid_mesh.png`. On a writable disk copy it saved and restored credits `$01020304`, kills `$1234`, and the other Commander fields. The host inspection confirmed checksum `$048D` and verified that writes were confined to track 34, sector 1. Empty media and a corrupt save checksum also passed their respective fallback checks. [Disk and Commander record layouts](game-design.md#disk-layout-and-loading)
