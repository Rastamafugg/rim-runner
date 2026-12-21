# Rim Runner Phase 1 architecture

Rim Runner is a PMODE 4 cartridge prototype for the NTSC TRS-80 Color Computer 1 and 2 with an MC6809E, MC6847 video display generator (VDG), MC6883 synchronous address multiplexer (SAM), and 16 KB of RAM. The opening view places a rotating wedge left of the reticle and an independently rotating octagonal station farther away on the right.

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

PIA0 is the first peripheral interface adapter. The scanner writes one active-low column to its port B at `$FF02` and samples the active-low row bits at port A, `$FF00`. Rows and columns are numbered from zero. The dash key is row 5, column 5. Plus is Shift (row 6, column 7) held with semicolon (row 5, column 3). The arrow keys and Space are on row 3 at columns 3 through 7. These bindings follow the MAME CoCo keyboard matrix and the reference cartridge scanner. [MAME CoCo 1/2 keyboard definition](https://github.com/mamedev/mame/blob/master/src/mame/trs/coco12.cpp)

## Memory map

| Address range | Use |
|---|---|
| `$0000–$010B` | Color BASIC low RAM, preserved |
| `$010C–$010E` | Color BASIC IRQ hook, a three-byte extended `JMP irq_handler` installed by the cartridge |
| `$010F–$01FF` | System stack reservation, growing down from `S=$0200` |
| `$0200–$029B` | Active direct-page state with `DP=$02` |
| `$029C–$02FF` | Free direct-page RAM |
| `$0300–$03E9` | Matrices, object data, projected vertices, and face flags |
| `$03EA–$0FFF` | Free extended RAM |
| `$1000–$27FF` | FB0, viewport at `$1000–$21FF`, cockpit at `$2200–$27FF` |
| `$2800–$3FFF` | FB1, viewport at `$2800–$39FF`, cockpit at `$3A00–$3FFF` |
| `$4000–$7FFF` | Outside the 16 KB RAM requirement |
| `$8000–$BFFF` | System ROM window, managed by the CoCo |
| `$C000–$FEFF` | Cartridge ROM window, with entry at `$C000` |
| `$FF00–$FFEF` | Hardware I/O and SAM controls |
| `$FFF0–$FFFF` | System interrupt and reset vectors |

The 16 KB cartridge file holds code and data from `$C000` to the exclusive `rom_end` symbol, then uses `$FF` padding. The last 256 file bytes complete the physical image size. The engine never executes or reads cartridge data from the I/O page. The build checks the entry address, exclusive ROM and RAM ends, and both framebuffer boundaries.

## Video and frame ownership

Each framebuffer is 6,144 bytes, arranged as 192 rows of 32 bytes with the leftmost pixel in bit 7. SAM video mode 6 and VDG control byte `$F8` select 256×192 one-bit PMODE 4. The renderer owns the hidden buffer. When a frame is complete it publishes `swap_req` and waits. The IRQ acknowledges the PIA0 CB1 falling edge, changes the SAM display offset during vertical blank, exchanges the front and back pointers, and clears the request. The IRQ writes to `$0200` and `$0202` as big-endian, 16-bit wrapping counters.

The viewport covers columns 0–255 and rows 0–143. Clearing the 4,608 bytes uses 32 six-byte `PSHU D,X,Y` writes per iteration, for 24 iterations. Startup copies the 1,536-byte static cockpit into both pages. Before drawing live instruments, each frame restores 282 bytes from the static bitmap for the scanner, speed and energy bars, and attitude ticks. The SAM writes `STA $FFD8` and `STA $FFD7` select address-dependent speed, with nominal 1.7898 MHz ROM accesses and 0.8949 MHz RAM accesses.

For exact frame measurement, sample the `jiffy_tick` word at `$0200` and the `frame_count` word at `$0202` after startup, then take both samples again after an interval. Calculate each delta modulo 65,536. Presented frames per second equal the frame delta multiplied by the emulator's field rate and divided by the jiffy delta.

## Camera and fixed-point math

| Value | Representation |
|---|---|
| Camera, model, and combined render matrices | Nine row-major signed Q1.14 words (18 bytes). A stored 16,384 represents +1. |
| Camera matrix for stars, movement, and the attitude indicator | Nine signed Q1.7 bytes. Components are rounded with `(word + 64) >> 7` and clamped to −127 through +127. The cache and its movement transpose are refreshed at startup and when the Q1.14 camera basis changes. |
| Ship position | Three wrapping Q8.8 coordinates in a 256-unit sector, with a signed integer high byte and an 8-bit fractional low byte. |
| ROM object centers, mesh vertices, stars | Signed 8-bit integer coordinates in sector or mesh units. |
| Object-relative positions and camera-space centers | Signed 16-bit Q4 words in sixteenths of a world unit. |
| Star-relative positions | Signed bytes with a shared fractional translation correction in camera space. |
| Mesh offsets and projection inputs | Signed 16-bit Q5 words in thirty-seconds of a world unit. The extra bit reduces pre-rounding projection error. |
| Depth reciprocal | 512-byte ROM table of unsigned Q12 words. For integer depths 12–255, `inv_z = round(100 * 4096 / z)`. Entries below 12 are zero. |
| Projected coordinates | Signed 16-bit pixel coordinates until clipped. |

The world-to-camera matrix changes with pitch in the Y/Z plane, roll in X/Y, and yaw in X/Z. The three translations are independent in camera coordinates. The transpose of the camera matrix takes local velocity into the world frame. The raw Q7 velocity dot product shifted right by one gives a Q8.8 displacement of approximately one quarter unit per throttle unit per frame. Throttle starts at +1, ranges from −4 to +8, and changes by one unit every four completed simulation steps while held. Lateral and vertical thrust use ±4. The prototype advances one simulation step per displayed frame, so motion per second varies with the presentation rate.

The rotation update computes both rows from the old pair as `a' = c*a − s*b` and `b' = s*a + c*b`. The sine and cosine are signed Q1.14 constants. Each component accumulates two products at full precision and rounds once. Player input uses `s = ±8/128`, approximately 3.6° per simulation step. The Cobra rotates in the X/Z plane with `s = 5/128` and the station rotates in the Y/Z plane with `s = −4/128`. Modified Gram-Schmidt normalizes the first row, subtracts its projection from the second row, normalizes the second, and rebuilds the third with a cross product. The normalization applies one Newton correction with gain `1 + (1 − dot(row,row))/2`. Repair runs at distinct step numbers modulo eight. Cobra uses 0, the camera uses 2 if it has rotated since its previous repair, and Coriolis uses 4.

The renderer transposes each model basis into an 18-byte scratch matrix and composes it with the camera basis using nine Q1.14 dot products. The signed word multiply combines four unsigned byte products in direct-page scratch and applies sign corrections to the high word. Each mesh dot skips zero coordinates and uses two inline byte multiplies per nonzero coefficient and vertex component. It adds the partial products directly to a signed 24-bit accumulator and rounds with `(dot + 256) >> 9` to retain five fractional bits. The renderer doubles the Q4 camera-space center before adding the Q5 mesh offset. Camera-space centers use Q1.14 matrix dots with Q4 inputs and outputs. The culling transform rounds its mesh-space coordinates to whole units for the face planes. Normal components of +1 and −1 use the corresponding addition or subtraction directly.

The mesh and center projector uses `(z_q5 + 16) >> 5` to select the reciprocal table entry and rejects rounded depths outside 12–255. It uses the remaining depth fraction to linearly interpolate with the adjacent entry, clamping at the table boundaries. Perspective uses `sx = 128 + ((x_q5 * inv_z + 65536) >> 17)` and `sy = 72 − ((y_q5 * inv_z + 65536) >> 17)`. The bias rounds the signed offset to the nearest integer, with ties toward positive infinity. Four byte multiplies produce the high word needed for each component. The direct-page merge propagates the carry from the discarded low word and corrects the sign before the final shift. For `x=20, z=50`, the Q5 x value is 640 and the table entry is 8192, which gives a 40-pixel x offset.

## Scene, mesh format, and visibility

The starfield holds 20 seeded points in the wrapping sector. The star renderer subtracts the rounded ship origin with wrapping byte arithmetic and transforms the result with signed-byte Q1.7 dots. It rotates the common fraction between the rounded and actual origin once per frame and subtracts that correction from each dot to preserve fractional translation. It checks depth first. For visible depths it takes the rounded high byte of the nearest Q12 reciprocal entry, giving an unsigned Q4 factor without interpolation. It checks the x coordinate before calculating y and plots one pixel for each visible star. Object centers subtract the player position truncated to Q4 and wrap each relative axis to the signed range from −128 to 127 15/16 units.

Two object centers are transformed and compared as signed camera-space depths. The renderer visits the farther center first. Each mesh is convex and uses outward support planes `n dot p = d`. Culling transforms the center-to-camera displacement into mesh coordinates, then marks faces for which the eye lies strictly outside the face plane. An edge is drawn once if either adjacent face is marked and both of its vertices satisfy the depth guard. A near-plane crossing edge is dropped in this prototype, so edges may pop as a ship passes very close. Wireframe order is per object, with no depth buffer or filled-face occlusion between objects.

Mesh records are concatenated in this order. Words are big-endian.

| Record | Encoding |
|---|---|
| Header | Three unsigned bytes for vertex, face, and edge counts |
| Vertex | Signed x, y, z bytes, up to 16 vertices |
| Face | Signed nx, ny, nz bytes, then signed 16-bit plane constant d, up to 16 faces |
| Edge | Two byte offsets into five-byte projected vertex records, then two unsigned face indices |

Each projected vertex record contains signed 16-bit x and y coordinates and a one-byte status. Status 0 is a rejected depth, 1 is inside the viewport, and 2 calls for clipping. The wedge has 7 vertices. The station uses two connected octagonal rings and 16 vertices. The asset generator derives the support planes and edge adjacency from quantized convex geometry and checks the convex Euler relation.

Edges with two viewport-valid endpoints go directly to Bresenham. For other edges at valid depths, Cohen-Sutherland clipping classifies each endpoint with a four-bit viewport outcode. An edge with a common outcode bit is rejected. For crossing edges, the clipper intersects the endpoint with the selected border, using a 32-bit magnitude product and 16-bit restoring integer division. The clipped line uses inclusive endpoints. The 8-bit major-axis Bresenham kernel keeps the error in register A and specializes the row stride for each direction. Horizontal lines fill whole bytes between masked endpoints. Vertical lines advance by 32 bytes per pixel.

## Cockpit and sound

Rows 144–191 hold the 48-line dashboard. The left instrument shows signed speed around a neutral mark and pitch/roll position. The center scanner is a 2D ellipse with projected x/z contacts and signed camera-y altitude stalks. The right instruments show live laser energy and fixed forward/aft shield indications for the cockpit prototype. The center reticle adds horizontal brackets when an object center is inside the lock window. Space draws converging beams from both lower viewport corners for two render steps, deducts eight of 32 energy units, and starts a five-step firing interval. Energy recovers by one unit every four simulation steps.

The laser uses PA7–PA2 of PIA1 at `$FF20` as the six-bit digital-to-analog converter (DAC). A brief 18-period square-wave sweep increases the sample delay over the pulse and restores the idle level at the end. IRQs remain enabled during playback. The delay loop and sample writes take an estimated 8–9 ms in ROM.

## Frame cycle budget

MAME ROM read taps at stage boundaries measured elapsed emulated time during the verifier's orbit interval. The equivalent clock savings use 1.7898 MHz as a common scale for the mixed-speed RAM and ROM accesses. Scene motion advances per presentation, so the scripted checkpoint visits somewhat different poses at the two rates.

| Work per frame | Baseline (ms) | Optimized (ms) | Fast-clock equivalent saved |
|---|---:|---:|---:|
| Input scan | 0.40 | 0.40 | 0 |
| Movement, model rotation, and repair | 8.80 | 4.92 | 6,950 |
| Hidden viewport clear | 5.28 | 4.87 | 720 |
| Stars | 50.55 | 11.03 | 70,740 |
| Centers, mesh geometry, clipping, and rasterization | 76.06 | 57.63 | 32,990 |
| Cockpit and reticle | 3.76 | 3.77 | Approximately 0 |

The orbit checkpoint in `tools/verify_mame.ps1` measured 13 presentations across 120 jiffies before the changes and 23 across 120 jiffies after them. That is **6.5 to 11.5 frames/s** at 60 jiffies/s on MAME `coco2b -ramsize 16K`. The stage means exclude the wait for the next vertical blank. More heavily clipped scenes and firing can change the rate.

A separate MAME trace confirmed the 180-frame precision results for all 4,140 vertex projections in a copy of the assembled ROM with initial throttle set to zero.

## Build

Run `.\build.ps1` from the project root with lwasm 4.24 available in WSL. It assembles MC6809 raw code, treats warnings as failures, verifies the address map, and outputs the two 16,384-byte cartridge images plus the listing, map, and symbols in `build/`. Run `python tools/gen_assets.py` to regenerate the checked-in mesh, bitmap, and reciprocal assembly tables. Python is optional for a normal build.

Run `python -B tools/test_math3d.py` to verify Q1.14 rotation and repair over 300 frames, Q4 sector wrap, and the Q5/Q12 projector at every integer depth. The 180-frame spawn-view comparison against floating-point projection measured a maximum pre-rounding error of 0.0578 px for Cobra and 0.0378 px for Coriolis. Run `.\tools\verify_mame.ps1` to exercise boot, flight input, firing, and free-flight rotation on `coco2b` with 16 KB RAM. The emulator checks camera and object matrix length and orthogonality at frame publication.
