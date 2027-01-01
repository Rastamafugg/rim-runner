# Rim Runner engine architecture

Rim Runner is a PMODE 4 cartridge prototype for the NTSC TRS-80 Color Computer 1 and 2 with an MC6809E, MC6847 video display generator (VDG), MC6883 synchronous address multiplexer (SAM), and at least 16 KB of RAM. The CoCo 3 Game Master Cartridge (GMC) build uses native four-color graphics and supports both the MC6809E and HD6309E. The opening arena places a neutral Coriolis station to the left, a hostile Cobra near the reticle, and a hostile Viper interceptor on the right. On a 32 KB MAME CoCo 2 with a Multi-Pak Interface (MPI) and the Rim Runner floppy, the center fighter is a disk-loaded Krait.

## Controls

| Action | CoCo keys |
|---|---|
| Pitch up / down | W / S or Up / Down |
| Roll left / right | A / D or Left / Right |
| Yaw left / right | Z / X |
| Translate left / right | M / L |
| Translate up / down | I / K |
| Increase / decrease forward or reverse throttle | Q / E or + / − |
| Pulse laser | Space |
| Cycle level of detail | O |
| Impulse cruise | J |
| Save / reload Commander on floppy | V / N |

PIA0 is the first peripheral interface adapter. The scanner writes one active-low column to its port B at `$FF02` and samples the active-low row bits at port A, `$FF00`. Rows and columns are numbered from zero. The dash key is row 5, column 5. Plus is Shift (row 6, column 7) held with semicolon (row 5, column 3). The arrow keys and Space are on row 3 at columns 3 through 7. These bindings follow the MAME CoCo keyboard matrix and the reference cartridge scanner. [MAME CoCo 1/2 keyboard definition](https://github.com/mamedev/mame/blob/master/src/mame/trs/coco12.cpp)

## Memory map

| Address range | Use |
|---|---|
| `$0000–$0108` | Color BASIC low RAM |
| `$0109–$010B` | NMI hook, temporarily redirected to RAM during floppy access |
| `$010C–$010E` | Color BASIC IRQ hook, a three-byte extended `JMP irq_handler` installed by the cartridge |
| `$010F–$01FF` | System stack reservation, growing down from `S=$0200` |
| `$0200–$02FF` | Active direct-page state with `DP=$02` during flight |
| `$0300–$04D0` | Matrices, object data, projected vertices, face flags and combat scratch |
| `$0600–$063A` | Commander fields and disk state |
| `$0900–$09FF` | Save readback buffer |
| `$0A00–$0A96` | Eight 12-byte celestial slots, 24-bit player position, impulse scratch, clock and flight state |
| `$0C00–$0CFF`, `$0D00–$0DFF` | Disk directory and Commander sector buffers |
| `$0E00–$0F53` (CoCo 1/2), `$0E00–$0F6C` (CoCo 3) | Copied disk shim and, on CoCo 3, the bank-switch and MMU routines |
| `$0F6D–$0F9E` (CoCo 3) | Packed constellation coordinates and cache end pointer |
| `$1000–$27FF` | CoCo 1/2 FB0, viewport at `$1000–$21FF`, cockpit at `$2200–$27FF` |
| `$2800–$3FFF` | CoCo 1/2 FB1, viewport at `$2800–$39FF`, cockpit at `$3A00–$3FFF` |
| `$1800–$19FF` (CoCo 3) | Undo lists, with one 256-byte slot per page |
| `$1A00–$1C4B` (CoCo 3) | Static HUD bytes for restoring dynamic instruments |
| `$2000–$3555` (CoCo 3) | Bank 1 code copied to RAM |
| `$4000–$7FFF` | Disk mesh overlay window on hybrid systems, with undo lists at `$5200–$53FF` on CoCo 1/2 |
| `$8000–$BFFF` | System ROM on CoCo 1/2 and the mapped back page on CoCo 3, with pixels at `$8000–$AFFF` |
| `$C000–$FEFF` | Cartridge ROM window, with entry at `$C000` |
| `$FF00–$FFEF` | Hardware I/O and SAM controls |
| `$FFF0–$FFFF` | System interrupt and reset vectors |

The CoCo 1/2 cartridge is 16,384 bytes on disk. It uses 16,066 bytes through
exclusive end `$FEC2` and has 62 bytes available before `$FF00`. The CoCo 3 GMC
cartridge is 65,536 bytes on disk. Bank 0 uses 10,580 bytes through exclusive end
`$E954`, leaving 5,804 bytes of padding, of which 5,292 bytes are available before
the GIME vector page at `$FE00`. Bank 1 uses 6,041 bytes and has 10,343 bytes of
padding. Banks 2 and 3 are empty. Direct page ends at `$0300` on both builds.
Extended RAM ends at `$0F54` on CoCo 1/2 and `$0F9F` on CoCo 3.

## Video and frame ownership

CoCo 1/2 uses 6,144-byte PMODE 4 pages with 32 bytes per row. SAM video mode 6
and VDG control byte `$F8` select 256×192 at one bit per pixel. CoCo 3 uses 12,288-byte
GIME pages with 64 bytes per row and two bits per pixel. GIME `VMODE=$80` and
`VRES=$11` select graphics with one scanline per row, 192 rows, and four colors.

The renderer owns the hidden page. When a frame is ready it sets `swap_req` and
waits. The vertical blank interrupt acknowledges the PIA0 CB1 falling edge, trades
the front and back page IDs, updates the display, and clears the request. On CoCo 1/2
the IRQ selects the SAM display offset. On CoCo 3 it writes the front page's offset
to `$FF9D/$FF9E` and maps the other page through the memory management unit (MMU)
registers `$FFA4/$FFA5`. Physical blocks `$30/$31` and `$32/$33` back the two
pages. The CPU draw window is fixed at `$8000`.

Full Pilot mode uses rows 0–143 for flight and rows 144–191 for instruments.
God Mode draws through row 191. The CoCo 3 cockpit decoder expands the same packed
1-bit source to cyan directly on both pages. The RGB palette uses `$00` for black,
`$1B` for cyan, `$26` for red-orange, and `$3F` for white. Cyan marks friendly
ships, stations, planets and the static cockpit. Red-orange marks hostile ships and
bolts, suns and selection marks. White marks stars, moons, explosions, pulse lasers,
the reticle and live instruments.

Boot identifies the HD6309E and executes the raw encoding of `LDMD #$01` on that CPU.
CoCo 3 keeps the cartridge and constant GIME vector mapping while enabling the MMU.
It writes `$FFD9` at startup and after disk transfers and defaults to detail level 2.
CoCo 1/2 uses address-dependent clock speed and exposes detail levels 0 and 1.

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

The rotation update computes both rows from the old pair as `a' = c*a − s*b` and `b' = s*a + c*b`. The sine and cosine are signed Q1.14 constants. Each component accumulates two products at full precision and rounds once. Camera pitch and roll select sine and cosine from nine pairs with signed rates of −8 through +8 and `s = rate/128`. Ramped controls approach the requested rate by one step on odd simulation frames and damp toward zero every fourth released frame. A held direction coasts through the damping frame, allowing feathering to sustain a low roll rate. Easy caps roll at magnitude 2 while holding `F` with a direction. Coriolis uses the magnitude-2 pair to spin about the slot's local +Z axis at approximately 0.90° per step. Its fixed coefficients allow a shift implementation with the same rounding as the camera rotation. Hostiles choose their larger pitch or yaw error and steer using the hull's turn rate, with fine trim near alignment. They bank during yaw.

Modified Gram-Schmidt normalizes the first row, subtracts its projection from the second row, normalizes the second, and rebuilds the third with a cross product. The normalization applies one Newton correction with gain `1 + (1 − dot(row,row))/2`. Repair runs at distinct step numbers modulo eight. Cobra uses 0, the camera uses 2 if it has rotated since its previous repair, Coriolis uses 4, and Viper uses 6. Coriolis repair projects the right row off the fixed forward row, normalizes right, and rebuilds up as forward cross right.

The object basis stores world-space right, up, and forward in its rows. The renderer uses these rows directly to transform the world-space center displacement for culling. It composes the local-to-camera transform by dotting each camera row with each object row, which calculates `camera_matrix * OBJ_MATRIX^T`. The signed word multiply combines four unsigned byte products in direct-page scratch and applies sign corrections to the high word. Each mesh dot skips zero coordinates and uses two inline byte multiplies per nonzero coefficient and vertex component. It adds the partial products directly to a signed 24-bit accumulator and rounds with `(dot + 256) >> 9` to retain five fractional bits. The renderer doubles the Q4 camera-space center before adding the Q5 mesh offset. Camera-space centers use Q1.14 matrix dots with Q4 inputs and outputs. The culling transform rounds its mesh-space coordinates to whole units for the face planes. Normal components of +1 and −1 use the corresponding addition or subtraction directly.

The mesh and center projector uses `(z_q5 + 16) >> 5` to select the reciprocal table entry and rejects rounded depths outside 12–255. It uses the remaining depth fraction to linearly interpolate with the adjacent entry, clamping at the table boundaries. Perspective uses `sx = 128 + ((x_q5 * inv_z + 65536) >> 17)` and `sy = 72 − ((y_q5 * inv_z + 65536) >> 17)`. The bias rounds the signed offset to the nearest integer, with ties toward positive infinity. Four byte multiplies produce the high word needed for each component. The direct-page merge propagates the carry from the discarded low word and corrects the sign before the final shift. For `x=20, z=50`, the Q5 x value is 640 and the table entry is 8192, which gives a 40-pixel x offset.

## Scene, mesh format, and visibility

The starfield holds 20 seeded points in the wrapping sector. The star renderer subtracts the rounded ship origin with wrapping byte arithmetic and transforms the result with signed-byte Q1.7 dots. It rotates the common fraction between the rounded and actual origin once per frame and subtracts that correction from each dot to preserve fractional translation. It checks depth first. For visible depths it takes the rounded high byte of the nearest Q12 reciprocal entry, giving an unsigned Q4 factor without interpolation. It checks the x coordinate before calculating y and plots one pixel for each visible star. Object centers subtract the player position truncated to Q4 and wrap each relative axis to the signed range from −128 to 127 15/16 units.

The engine transforms the three centers once per simulation step. Targeting, enemy range checks, rendering, and the scanner share those centers. Three comparisons sort object indices by signed camera-space depth, farthest first. Each mesh is convex and uses outward support planes `n dot p = d`. Culling transforms the center-to-camera displacement into mesh coordinates, then uses a signed 24-bit sum to mark faces for which the eye lies strictly outside the face plane. An edge is eligible if either adjacent face is marked. Before matrix composition and projection, the renderer marks the endpoints of eligible edges and skips every unreferenced vertex. Sorting orders entire wireframes, with no filled-face occlusion or depth buffer.

Ship and station detail follows the projected radius `radius_px = floor(HULL_RADIUS * 100 / z)`, using the fixed-point approximation of the center reciprocal. The renderer rounds that reciprocal to an 8-bit mantissa, multiplies it by the hull descriptor's radius in one hardware multiply, then shifts the product back to pixel units. Markers reuse the full reciprocal to place their centers. The hardware detail setting controls celestial rendering separately.

| Projected radius | Projected diameter | Ship and station rendering |
|---|---|---|
| 14 px or larger | 28 px or larger | 3D hull and surface details |
| 3–13 px | 6–27 px | 3D hull with back-face culling |
| 2 px | 4–5 px | Three-pixel-wide cross for small hulls or diamond for large hulls and stations |
| Under 2 px | Under 4 px | One pixel at the projected center |

The hull path uses signed Q5 vertices with five fractional bits. Starting at a center depth of 512 units, it halves the vertex transform and uses the Q4 center directly as a scaled Q5 input. This keeps off-axis endpoints in range through the 1020-unit draw limit. The projector halves each vertex further as needed to use the reciprocal table.

| Hull | First hull-only depth | First compact marker depth | First glint depth |
|---|---:|---:|---:|
| Viper | 100.0625 | 466.6875 | 699.1875 |
| Cobra | 171.3125 | 800.1875 | Beyond draw limit |
| Coriolis | 178.4375 | 834.4375 | Beyond draw limit |

The RAM object array at `objects` holds three 39-byte records. The engine copies their initial data from ROM on boot and after a hull breach.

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
| 37 | Active hull descriptor pointer, 2 bytes |

Mesh records are concatenated in this order. Words are big-endian.

| Record | Encoding |
|---|---|
| Header | Three unsigned bytes for vertex, face, and edge counts |
| Vertex | Signed x, y, z bytes, up to 16 vertices |
| Face | Signed nx, ny, nz bytes, then signed 16-bit plane constant d, up to 16 faces |
| Edge | Two byte offsets into eleven-byte vertex records, then two unsigned face indices |
| Hull | Ten bytes for gun xyz, target radius, speed, turn rate, HP, bounty word and flags |

Each vertex record contains signed 16-bit screen x/y, a one-byte status, and signed Q5 camera x/y/z. Status 0 is a rejected depth, 1 is inside the viewport, and 2 calls for viewport clipping. The Cobra wedge has 7 vertices. The station uses two connected octagonal rings and 16 vertices. The Viper interceptor uses a tapered nose and a deep rear fin, with 6 vertices, 11 edges, and 7 faces. The asset generator derives support planes and edge adjacency from quantized convex geometry and checks `V − E + F = 2` for each mesh.

Edges against the near plane use the stored camera vectors. Two hidden endpoints reject the edge. For a crossing edge, eight restoring division steps calculate the fraction `(12 − z_hidden) / (z_visible − z_hidden)` in unsigned Q0.8. The engine interpolates x and y, sets z to 12 exactly, and projects this temporary endpoint. It handles an endpoint on the plane directly. The resulting pair then goes through the viewport clipper. A shared vertex record keeps its original camera coordinates for subsequent edges.

Edges with two viewport-valid endpoints go directly to Bresenham. For other edges at valid depths, Cohen-Sutherland clipping classifies each endpoint with a four-bit viewport outcode. An edge with a common outcode bit is rejected. For crossing edges, the clipper intersects the endpoint with the selected border, using a 32-bit magnitude product and 16-bit restoring integer division. The clipped line uses inclusive endpoints. The 8-bit major-axis Bresenham kernel keeps the error in register A and specializes the row stride for each direction. Horizontal lines fill whole bytes between masked endpoints. Vertical lines advance by the framebuffer row stride. CoCo 3 X-major lines accumulate a mask and replace the selected pixel pairs together when they cross a byte or scanline. Line recording is decided once at entry. The replay loops clear the same inclusive endpoints, and the viewport clear falls back to a rectangle when the journal overflows.

## Long-range scene and clock

The orbital table at `$0A00` has eight slots. The first five hold binary suns, two planets and a moon. Each position stores three signed 16.8 values and each record also has a radius word and a type byte. Placement occurs only on arrival, save load, arena restart or successful impulse. The orbital phase is `((180 * day + floor(minute/8)) * rate + system_id * 17 + epoch) & 255`. The 64-byte midpoint-sampled sine table supplies the other three quadrants through reflection and sign.

Projection subtracts the full player position from each body position and applies one power-of-two rescale to xyz and radius. Two signed-byte dots per axis rotate the integer and fractional parts through the cached camera basis. The viewport uses the shared Q12 reciprocal projector. LOD 0 draws hollow bodies with a planet chord and four solar flares. LOD 1 adds a radius-gated meridian and 24 fixed stars. LOD 2 fills the sun with clipped horizontal spans from midpoint circle extents, changes the rim by one pixel across frames, and draws planet meridians at all radii. The fixed stars are seeded, rounded unit vectors and receive camera rotation only. CoCo 3 caches their packed screen coordinates until the Q7 camera or viewport changes. Cached stars use the regular pixel writer and its undo handling. The planet meridian reuses the outline's clipped mirrored pixel writer. Sun spans enter the horizontal byte-fill routine with their endpoints already clipped and ordered.

The clock words are `game_day` at `$0A91` and `game_minute` at `$0A93`. The save sector uses offsets 35–38, strictly limits minutes to 0–1439, and includes the clock in the checksum. Impulse walks 16 intervals of about four units along the current heading, testing expanded object and body bounds at both ends and each interior sample. Success commits the position and 90 minutes. The mass-lock and solar-hazard paths roll back the position and charge no time.

## Combat, AI, and respawn

Cobra and Viper start with two hit points. Space fires a five-step pulse cycle, costs eight of 32 laser energy units, and draws converging beams for two steps. Energy recovers by one unit every four simulation steps. The lock brackets use the closest active hostile with a center beyond the near plane and within its projected target radius on both axes, with a ten-pixel minimum. A hit deducts one hit point and draws a three-step cross at the reticle. A kill increments the 16-bit `kills` counter.

Hostiles steer toward the player's wrapped world position. Per axis, the controller takes one sixteenth of the displacement, caps desired velocity at the active hull's speed rating divided by 32 local units per step, then applies one quarter of the difference between desired and current velocity. When all three world deltas are within 24 units, the hostile commits to a 36-step lateral peel while keeping the sign of its depth velocity. Pursuit resumes after the peel. The camera-space engagement box extends 49 units on x, 38 on y, and 76 on z in either direction. Cobra and Viper use 24- and 29-step firing cooldowns, respectively.

On destruction, the hostile stops at its world position. Ten fixed world directions are rotated into camera space. Each projected streak uses an expanding head and a tail lagging six steps, both passed through the normal near-plane and screen clippers. The explosion renders for 18 steps, followed by a six-step respawn delay. The fighter returns with the active hull's base hit points at a flank offset transformed from camera-local to world coordinates. Exploding and respawning fighters are excluded from targeting, firing, and the scanner.

## Cockpit, shields, and DAC

Rows 144–191 hold the dashboard. The left instrument shows signed speed and pitch/roll. The scanner maps active contacts onto an x/z ellipse and draws their camera-y altitude stalks. Distant contacts clamp to the interior of the ellipse. The right instrument has live laser energy and separate 32-unit forward and aft shield bars. Each shield fills a single pixel row. The renderer restores the five touched bytes on each row from the static bitmap before painting the current fill.

Hostile bolts start at the hull's local gun hardpoint transformed into world coordinates and travel along the forward row. An incoming shot applies eight damage to `shield_fwd` for nonnegative camera z or `shield_aft` for negative z. Each shield recharges one unit every eight steps. A shot on an already empty shield freezes the arena and flashes the hull-breach marker for 12 steps. The reset restores the player, shields, flight attitude, and arena while preserving the kill tally.

The six-bit DAC uses PA7–PA2 of PIA1 at `$FF20`. Misses use a descending square pulse. Hits, shield impacts, and explosions use linear-feedback shift register noise at distinct sample rates or durations. The DAC returns to its idle value of `$80` after playback. IRQs remain enabled.

| Symbol | Address | Use |
|---|---|---|
| `target_lock` | `$020F` | Hostile inside reticle window |
| `kills` | `$029C` | 16-bit kill tally |
| `shield_fwd`, `shield_aft` | `$029E`, `$029F` | Live shield units |
| `hit_flash`, `enemy_flash` | `$02A0`, `$02A1` | Flash duration counters |
| `enemy_side`, `hull_breach` | `$02A2`, `$02A3` | Front/aft bolt selection and breach countdown |
| `scanner_contacts`, `near_clip_count` | `$02A8`, `$02AA` | Contact and near-plane intersection counts for the rendered frame |
| `easy_mode`, `roll_rate`, `pitch_rate` | `$02FB`, `$02FC`, `$02FD` | Difficulty flag and signed roll and pitch rates |
| `dock_count` | `$02FE` | 16-bit count of successful docks |

## Build and verification

Run `.\build.ps1` with Python 3 and lwasm 4.24 in WSL. It builds both cartridges by
default. Pass `-Target coco2` or `-Target coco3` to select a single platform. The build
rejects assembler warnings and checks the ROM, RAM, object, and framebuffer bounds.
Both targets use the 161,280-byte `rimrunner.dsk`. The game reads both RRM2 and RRM3
mesh packs. The disk builder currently emits the 11-hull RRM3 pack with face-attached
detail edges.

Run `python -B tools/test_math3d.py` for 11 tests covering mesh, rotation, projection, orbital and save determinism, and descriptor layout. The 180-step tests check the fixed docking axis, the alignment of hostile velocity with the rendered nose, and maximum pre-rounding projection error. The measured maxima were 0.0365 px for Cobra, 0.0418 px for Coriolis, and 0.0432 px for Viper. The extended center projection error through 1020 units was 0.0764 px before rounding.

### CoCo 1/2 hybrid far fleet

Track 1 holds the legacy mesh pack and the disk directory. Directory bytes 32–255 carry a checksummed bootstrap for 32 KiB CoCo 1/2. Track 2 holds the scenario sector and its event runner. The 30 RRSP sectors span track 3 sectors 1–18 and track 4 sectors 1–12, loading at `$6000–$7DFF`. The CoCo 3 mesh pack starts at track 5 sector 1 on new disks. The CoCo 3 reader also accepts legacy disks with the pack at track 3 sector 1. Track 34 retains the Commander save.

The eight-byte RRSP header holds the signature, hull count, version and 16-bit payload checksum. The executable and state precede a hull index, facing radii and 5,120 bytes of sprite rows. Each of the eight hulls has eight yaw octants in each of two pitch bands. Each facing stores an 8-byte 8×8 mask followed by a 32-byte 16×16 mask. A facing’s radius is that of a circle with the same area as the projected silhouette. The larger mask is selected when that radius projects to at least six pixels.

The far fleet runs in the default hybrid arena. Each 12-byte record carries a hull ID, side, flags, three signed Q8.8 positions and three signed Q4.4 velocities. These formats have eight and four fractional bits respectively. A ship with a camera depth below 80 units can exchange tiers with an eligible wireframe ship at least 16 units deeper. Demotion quantizes velocity to 1/16 world unit per frame and clamps it to ±127/16. The blitter clips to the active viewport and marks the page for a rectangle clear on reuse. The five camera-relative centers also feed the Pilot scanner.

The CoCo 2 symbol files expose `far_fleet_loaded` (byte), `far_fleet_drawn` (byte), `far_fleet_small` (byte), `far_fleet_large` (byte) and `far_promotions` (word). Use `tools/verify_far_fleet.lua` in MAME with `coco2b -ramsize 32K -ext multi`, the cartridge in Slot 1 and the floppy controller in Slot 4. Set `RIMRUNNER_VERIFY_SYMBOLS` to the CoCo 2 symbol file and `RIMRUNNER_FAR_SCREENSHOT` to the PNG name.

### Full Pilot rendering profile

Paired write probes bracketed four renderer stages across 48 opening-arena Full
frames in MAME 0.277. Times are emulated milliseconds per presented frame. The
vertex window starts after matrix composition and ends at edge setup. The sky
window includes both nearby stars and fixed constellations.

| Machine | Vertices, before → after | Edges, before → after | Celestials, before → after | Stars, before → after |
|---|---:|---:|---:|---:|
| `coco2b`, 16 KB standalone | 32.851 → 29.807 | 23.793 → 23.208 | 24.743 → 23.609 | 8.324 → 7.913 |
| `coco2b`, 32 KB MPI | 30.902 → 28.066 | 24.959 → 24.218 | 24.755 → 23.621 | 8.837 → 8.425 |
| `coco3`, 512 KB GMC + FDC | 31.777 → 28.892 | 22.564 → 18.985 | 38.478 → 30.259 | 13.882 → 8.746 |
| `coco3h`, 512 KB GMC + FDC | 15.847 → 13.080 | 18.075 → 15.457 | 29.005 → 22.751 | 11.058 → 7.032 |

On stock CoCo 2, the Batch 1 profile concentrated work in the software
Q1.14 vertex transform, reciprocal projection and per-pixel edge loops. The
rotated-camera flight also paid about 12.5 ms per frame for mesh matrix
composition in the starting checkout. On CoCo 3, LOD 2 added clipped solid
sun spans, planet meridians and fixed-star projection on top of mesh work.
The fast paths retain the original Q5 sums and reciprocal rounding, use a
single unsigned byte product for narrow clip intersections, keep the other
endpoint's outcode during a clip, and use native multiply-accumulate on the
6309. The CoCo 3 span and constellation changes reduce repeated per-row
clipping and projection.

### 480-VSYNC benchmarks

The uninstrumented viewport harness measures presented frames over 480 video
interrupts at 60 Hz in the opening arena. CoCo 3 and CoCo 3H run LOD 2 with the
GMC and floppy controller. The pre-Batch-1 column records the historical
Full figures. Before and after use the same current harness. MAME models both
SAM fast modes with the same CPU clock. Figures apply to the emulator.

| Machine and Pilot viewport | Pre-Batch-1 FPS | Before FPS | After FPS |
|---|---:|---:|---:|
| `coco2b`, 16 KB Full, 256×144 | 6.750 | 7.000 | 7.500 |
| `coco2b`, 16 KB Medium, 208×120 | | 8.250 | 8.875 |
| `coco2b`, 16 KB Compact, 160×96 | | 11.625 | 11.750 |
| `coco3`, 512 KB Full, 256×144 | 6.000 | 6.125 | 7.000 |
| `coco3h`, 512 KB Full, 256×144 | 7.375 | 8.750 | 10.500 |

The hybrid flight harness measured 7.500 FPS on `coco2b`, 7.125 FPS on
`coco3`, and 10.500 FPS on `coco3h`. The separate 16 KB
`verify_mame.ps1` flight applies pitch, roll and throttle before its sample.
It improved from 49 to 50 frames in 480 interrupts (6.125 to 6.250 FPS).
Functional checks passed. The 8.000 FPS gate still fails.

Run `.\tools\verify_hybrid.ps1`, `.\tools\verify_scenario.ps1` and
`.\tools\verify_viewport.ps1` with `-Machine coco2b`, `-Machine coco3`, or
`-Machine coco3h`. The hybrid harness compares all 2,329 mesh bytes with the
disk and checks Commander save/load, missing media and corrupt checksums.
Scenario verifies possession, God Mode, camera controls, and projected hull
radius boundaries, including the radius-2 marker. Viewport verifies the
`U` cycle, Bresenham octants and ghost-free undo erasure on both pages.
`.\tools\verify_enhanced.ps1` checks CPU flags, LOD cycling, sun shimmer and
impulse travel. A comparison against the starting build matched all 6,144
framebuffer bytes for each of the first 72 Full frames on all four
configurations in the profile table.
