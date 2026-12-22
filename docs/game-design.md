# Rim Runner hybrid game design

Rim Runner is a single-player trading and combat game for a 32 KiB or 64 KiB TRS-80 Color Computer 1 or 2. The engine cartridge in Multi-Pak Interface (MPI) slot 1 runs flight, combat, navigation, disk I/O, and save validation. The floppy disk controller (FDC) in slot 4 supplies system meshes and docked applications on a 161,280-byte disk image. Start in an Adder at the Free Traders Guild capital with a Pulse Laser, 600 credits and a full tank. Earn credits trading, hauling contracts, or collecting bounties. Spend them on hulls and equipment, and build faction standing to unlock better contracts and access to wartime ports.

## Memory and disk overlays

Use the same layout on both RAM sizes and leave the CoCo in ROM/RAM mapping mode. The slot 1 cartridge is a 16 KiB image with executable space at `$C000–$FEFF` (16,128 bytes) and the entry at `$C000`. The upper page belongs to I/O and hardware vectors. Phase 2 uses address-dependent SAM speed, nominally 1.79 MHz at ROM addresses and 0.895 MHz at RAM addresses. Return to single-speed mode for disk I/O and budget transfer loops at 0.895 MHz. Keep `$8000–$BFFF` mapped to the resident system ROM.

| Address | Allocation |
|---|---|
| `$0000–$011F` | System low RAM and hooks. The IRQ hook is a three-byte `JMP` at `$010C`. The NMI hook is at `$0109`. Leave unrelated system vectors intact. |
| `$0120–$01FF` | 224-byte downward stack, initial S = `$0200`. Include the full interrupt frame in the high-water test. |
| `$0200–$02FF` | Direct page (DP) for frame scheduling, input and renderer scratch. |
| `$0300–$05FF` | Flight, combat and projection workspace. Start with the Phase 2 structures and three active render objects. |
| `$0600–$06FF` | Commander, faction relations, contract and active market. These fields are serialized explicitly. |
| `$0700–$08FF` | Galaxy, up to 128 four-byte system records. Only the first 256 bytes are used for a 64-system galaxy. |
| `$0900–$09FF`, `$0C00–$0CFF` | Step 5 save readback and disk directory buffers. The planned two-bank save format uses `$0900–$0CFF` as staging space. |
| `$0D00–$0DFF` | One disk sector for directory, allocation table and transfer staging. |
| `$0E00–$0FFF` | Copied resident RAM disk shim, its parameter block and controller scratch. |
| `$1000–$27FF`, `$2800–$3FFF` | PMODE 4 FB0 and FB1, 256×192 at 1 bit per pixel, 6,144 bytes each. Present a completed page at vertical sync (VSYNC). Flight uses 144 viewport rows and 48 cockpit rows. |
| `$4000–$7FFF` | 16 KiB overlay window. Flight owns it for the current mesh pack. While docked it holds one app, including its local scratch. |
| `$C000–$FEFF` | Engine cartridge, or slot 4 ROM while the RAM disk shim owns the bus. |

Render the same three active mesh objects as Phase 2 initially. NPCs beyond that limit use simulation counters or scanner contacts until promoted to a render slot. Keep the existing vertex and face scratch. When expanding the asset set, evaluate `n·eye − d` with a signed 24-bit accumulator so near-limit signed byte normals cannot wrap the Phase 2 16-bit accumulation. Render planets, moons and suns separately from ship meshes. Project the center and radius using `r_px = round(100 × R / z)`, clip spans and generate circle or crescent arcs with integer midpoint stepping. Draw the illuminated arc opposite the local sun vector. For a sun, the scoop works at distance `R + 8` through `R + 16`, inclusive, with scoop fitted and speed at most 12. Take one fuel unit every 30 simulation steps up to tank capacity. Inside `R + 8` apply 4 shield/hull damage per step, independent of scooping.

### Disk layout and loading

Step 5 uses a 161,280-byte raw JVC image with 35 tracks, one side, 18 sectors per track and 256 bytes per sector. Tracks start at zero and sectors start at one. The host byte offset is `(track * 18 + sector - 1) * 256`. The cartridge uses a fixed-sector directory.

| Track | Sectors | Contents |
|---|---|---|
| 1 | 1 | `RIM1` directory. Offsets 4–8 hold mesh start track, mesh start sector, mesh sector count, save track, and save sector. Offsets 9–10 hold the mesh pack byte length and 11–12 hold the sum of its bytes modulo 65,536. Both words are big-endian. |
| 1 | 2–7 | `RRM1` mesh pack with 11 hulls, 1,533 bytes in six sectors, zero-padded in the final sector. |
| 34 | 1 | One 256-byte Commander record. |

The planned docked applications use a Disk Extended Color BASIC (DECB) filesystem on the same geometry. Track 17 contains the granule allocation table in sector 2 and the directory in sectors 3–11. The remaining tracks hold 68 granules of nine sectors each. Granule `g` starts at track `g / 2` (skip track 17), sector 1 for even `g` and 10 for odd `g`. Follow the directory entry's first granule through the allocation table. A terminal `$C1–$C9` gives the number of sectors in the final granule. The directory gives the byte count in the final sector. Validate bounds, loops and lengths before exposing the file. Disk file fields and in-game multi-byte fields are big-endian.

| File | Purpose |
|---|---|
| `MESHES.BIN` | Flight mesh pack. Contains the starter catalog for v1. Later builds may load per-tier packs in its place. |
| `MARKET.OVL` | Compare prices, buy and sell cargo, refuel and review legal restrictions. |
| `SHIPYD.OVL` | Buy hulls, buy and remove modules, repair hull and purchase missiles. |
| `GALAXY.OVL` | Chart all systems and show routes, controlling factions and jump costs. |
| `WAR.OVL` | Show fronts, blockades, war events and available contracts. |
| `CMDR.SAV` | Preallocated 2,048-byte binary file with two fixed-size save banks. Sector writes leave directory and allocation metadata intact. |

Mesh pack layout begins with four bytes `RRM1`, a one-byte mesh count, one reserved byte and a two-byte total file size. Follow with `count` directory rows, each `id:u8, reserved:u8, offset:u16, length:u16`, then the mesh payloads. IDs match the catalog order below, numbered from zero. Offsets are relative to the start of the file. The ROM checks unique IDs, bounded non-overlapping ranges and exact record lengths. A payload begins with `V,F,E` bytes, then xyz signed-byte triplets, outward plane records `nx:s8,ny:s8,nz:s8,d:s16`, and edge records `v0×11,v1×11,face0,face1`. Validate endpoint alignment and face indices before making the pack active. Size is `3 + 3V + 5F + 4E` bytes per hull. The full pack must fit the 16 KiB window.

An overlay file begins at `$4000` with `RRO1` followed by `app_id:u8, ABI_version:u8, image_size:u16, entry_offset:u16, zero_size:u16, payload_checksum:u16, reserved:u16`. App IDs 0–3 follow the table order from Market through War. Image size includes the 16-byte header. Require `image_size + zero_size ≤ $4000`, entry offset inside the executable payload and ABI version 1. Sum payload bytes modulo 65,536. Zero the trailing scratch before entry. Assemble overlays to run at `$4000` and expose engine services through a JMP table at `$C003` after a three-byte boot jump. In order, the entries are `wait_frame`, `poll_input`, `draw_text`, `query` and `mutate`. Use A for the service selector for query/mutate, X for input/output buffer and B for its size. Use carry for failure and A for an error code. Engine services own balance, inventory and game state. Overlays return with an action in A (0 lobby, 1 launch, 2 save, 3–6 open app). The engine performs any disk I/O and replaces an overlay only after control returns to ROM.

Keep DP at `$02` across calls and preserve S and U. `wait_frame` requests a page swap and returns after VSYNC. `poll_input` returns edge-triggered bits in A (bits 0–3 up/down/left/right, bit 4 confirm, bit 5 back). `draw_text` takes X pointing to a zero-terminated ASCII string and A/B as the pixel column and row in the back buffer. For query, selector 0 reads the 128-byte commander section, 1 takes a commodity ID in byte 0 and returns `id,law,stock,buy:u16,sell:u16`, and 2 takes a system ID in byte 0 and returns its four-byte record. For mutate, selectors 0/1 buy/sell a two-byte `id,quantity` order, 2–5 take a one-byte hull, weapon, module or contract ID, and 6–7 refuel or settle bounty with a zero-length buffer. IDs for weapon operations pack mount in bit 2 and weapon code in bits 1–0. Module operations toggle the status of a slot by its bit index. Reserve errors 1–4 for invalid request, denied, insufficient credits and capacity. Use the lobby to choose an app, launch, save, or take shore leave.

At a mode change stop publishing new frames and drain the outstanding swap before loading. Clear any mesh pointers before reusing the window. Load, validate and activate the target as one transition. A failed app load falls back to a ROM dock lobby. A failed mesh load uses the Phase 2 ROM meshes for a recovery or retry screen. Commit the jump destination, fuel cost and day tick only after the target pack validates. Enter flight only after the active scene has received fresh pointers. The full game will permit saving in the dock lobby, including while an app is returning from a save request.

### MPI handoff and sector transfer

1. Boot with the MPI selector on slot 1. Read `$FF7F` and keep bits 5–4 (CTS, cartridge ROM select) and 1–0 (SCS, cartridge I/O select). Slot numbers in the register are zero-based. `$00` selects both paths in slot 1 and `$33` selects both in slot 4.
2. Copy the shim to `$0E00`. On entry, save the caller condition code, direct page, non-maskable interrupt (NMI) hook at `$0109`, and PIA0 port B control. Mask IRQ and FIRQ with `ORCC #$50`, disable CB1 interrupts in bit 0 of `$FF03`, and acknowledge pending CB1 via `$FF02`. Install the RAM NMI handler and select single speed via `$FFD8` then `$FFD6`.
3. Write `$33` to `$FF7F` and verify the masked selector readback. Use drive 0, side 0. Latch `$29` at `$FF40` enables the motor, double density and disk NMI while leaving HALT off. Poll the WD1793 at `$FF48–$FF4B` with direct page `$FF`. The RAM NMI handler returns with `RTI` and the foreground status read acknowledges completion. Require 256 byte transfers and a successful final status. The shim uses a spin-up delay, bounded waits, and one restore-and-seek retry for transient failures.
4. Terminate the FDC command, clear the drive latch, and select slot 1 with `$00`. Restore the NMI hook, acknowledge stale CB1 and select address-dependent SAM speed with `$FFD8` then `$FFD7`. Restore CB1 control, direct page and the caller's interrupt masks. Disk I/O pauses simulation time until normal frame presentation resumes.

MAME 0.277 on `coco2b` verified both slot selections, sector reads and writes, the address-dependent SAM setting during flight, and ROM mesh fallback with an empty drive. Physical drive timing remains unverified. [MPI source](https://github.com/mamedev/mame/blob/master/src/devices/bus/coco/coco_multi.cpp) · [FDC source](https://github.com/mamedev/mame/blob/master/src/devices/bus/coco/coco_fdc.cpp) · [Engine verification](3d-engine-architecture.md#build-and-verification)

## Hulls, stations and modules

Use `tools/ships.json` as the source for geometry and stats. Each key is a stable ship identifier. Each entry contains a name, category, role, assembly label, numeric hull statistics and ordered integer vertices. Mass is in tonnes. Turn is the maximum change of heading in units of 1/256 revolution per simulation step. Speed is the cap in 1/256 sector unit per step. Base shield capacity applies separately fore and aft. Cargo is in one-tonne lots and slots count installed modules, including fitted weapons. The price column uses whole credits. A price of 0 marks hulls and station types that the shipyard does not sell.

| ID | Hull / role | Mass | Turn | Speed | Shields | Cargo | Slots | Price |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| 0 | Cobra Mk III / multirole trader | 130 | 5 | 44 | 38 | 20 | 7 | 8500 |
| 1 | Adder / light trader and scout | 75 | 6 | 38 | 24 | 10 | 5 | 4200 |
| 2 | Krait / fast interceptor and courier | 60 | 8 | 58 | 26 | 6 | 6 | 7200 |
| 3 | Python / heavy freighter | 220 | 3 | 31 | 56 | 48 | 8 | 19600 |
| 4 | Viper / system police | 82 | 8 | 54 | 32 | 0 | 5 | 0 |
| 5 | Sidewinder / pirate raider | 65 | 7 | 47 | 23 | 4 | 4 | 0 |
| 6 | Shuttle / orbital transporter | 92 | 3 | 24 | 18 | 12 | 2 | 0 |
| 7 | Asp / military interceptor | 112 | 7 | 55 | 44 | 4 | 7 | 0 |
| 8 | Coriolis / octagonal hub | 0 | 0 | 0 | 96 | 0 | 0 | 0 |
| 9 | Frontier Outpost / hexagonal port | 0 | 0 | 0 | 64 | 0 | 0 | 0 |
| 10 | Dodo / truncated high-tech hub | 0 | 0 | 0 | 112 | 0 | 0 | 0 |

Outposts serve tech levels 0–2 and Coriolis hubs levels 3–5. Dodo stations serve levels 6–7. Station forward is +Z. Manual docking requires closing to within 8 world units of the docking marker on the station's +Z face, heading within 1/16 revolution of the approach axis and speed at most 8. A docking computer can align and approach the marker below speed 12 and within 48 world units. Both paths require port clearance. Hold the launch transition if dockside cargo or equipment would violate the departing hull's capacity.

| Slot | Options and effects | Min. tech / price in credits |
|---|---|---|
| Forward and aft weapons | Each mount fits one Pulse, Beam or Military Laser. Damage per pulse is 4/6/9 with energy cost 2/4/6 and cooldown 8/5/5 steps. Adder supports forward only. | 0 / 200, 3 / 650, 6 / 1600 |
| Shield generator | +16 to each shield bank. | 3 / 750 |
| Cargo expansion | +8 tonnes. | 1 / 300 |
| Hyperdrive / tank | Base jump drive is integral. Extended tank increases jump fuel cap from 30 to 42. | 2 / 450 |
| Fuel scoop | Refuels in the sun-skimming band. | 2 / 500 |
| ECM jammer | Electronic countermeasures clear inbound missiles within 24 units for 8 energy with 30 steps of cooldown. | 4 / 950 |
| Docking computer | Performs the standard approach after clearance. | 4 / 850 |
| Missile pylons | Two missiles. A reload costs 70 credits each. | 2 / 400 |
| Escape pod | Consumed on breach. Resume at the last dock with half the current credits and an Adder with a Pulse laser. Cargo is lost. | 3 / 900 |
| Thruster upgrade | +1 turn and +6 maximum speed. | 4 / 1000 |

Store one weapons byte with forward bits 1–0 and aft bits 3–2 (0 empty, 1 Pulse, 2 Beam, 3 Military). A module byte holds eight flags in the order of the table after weapons. Reserve the weapon byte's upper four bits. Each installed weapon and flag costs one hull slot. Check tech, fit, cash and spare slots before any transaction. Disallow removal if the transaction would strand cargo in excess of capacity, missile count above pylon capacity or fuel above the resulting tank cap. Hull changes transfer compatible modules only and require the player to sell or remove any incompatible cargo or equipment before purchase. A standard hull purchase trades in the old hull for half its base price. The replacement hull price excludes modules. On breach without an escape pod, return to the title with the last valid dock save available.

## Markets

Prices are in integer credits and quantities in one-tonne lots. The columns A, I, M, H and X give signed price biases for agricultural, industrial, mining, high-tech and anarchy economies respectively. A negative bias indicates local supply. The tech minimum controls market visibility. Restricted goods remain tradable in controlled systems only for players with a legal permit. Banned goods trade only at Anarchy markets.

| Commodity ID / good | Base | A | I | M | H | X | Min. tech | Law class |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| 0 Food | 12 | -28 | +15 | +22 | +16 | +10 | 0 | Legal |
| 1 Textiles | 18 | -20 | +8 | +12 | +10 | 0 | 0 | Legal |
| 2 Radioactives | 45 | +20 | -8 | -25 | +8 | +10 | 1 | Restricted |
| 3 Slaves | 80 | +8 | +12 | +12 | +24 | -30 | 0 | Banned |
| 4 Liquor/Wines | 29 | -18 | +7 | +10 | +17 | 0 | 0 | Legal |
| 5 Luxuries | 110 | +12 | -7 | +22 | -20 | +30 | 2 | Legal |
| 6 Narcotics | 125 | +10 | +12 | +10 | +30 | -28 | 0 | Banned |
| 7 Computers | 130 | +23 | -10 | +15 | -28 | +22 | 3 | Legal |
| 8 Machinery | 74 | +20 | -23 | +8 | -13 | +15 | 1 | Legal |
| 9 Alloys | 63 | +16 | -12 | -22 | -8 | +8 | 0 | Legal |
| 10 Firearms | 96 | +12 | -15 | +10 | -18 | -10 | 2 | Restricted |
| 11 Furs | 58 | -23 | +12 | +8 | +15 | +7 | 0 | Legal |
| 12 Minerals | 25 | +10 | +14 | -30 | +10 | +4 | 0 | Legal |
| 13 Gold | 190 | +14 | +8 | -25 | +15 | +23 | 0 | Legal |
| 14 Gems | 225 | +15 | +8 | -25 | +12 | +28 | 0 | Legal |
| 15 Medical supplies | 72 | +8 | -8 | +18 | -20 | +22 | 1 | Legal |

Use signed intermediates of at least 16 bits and truncate divisions toward zero. `clamp(lo, hi, x)` limits x to the inclusive range. For eligible goods, compute the open stock and prices as follows:

```text
jitter = (H(seed, system_id, day, commodity_id) & 7) - 3
war_demand = at_front ? (war_goods ? 20 : 6) : 0
blockade = blockaded ? 18 : 0
open_stock = clamp(0, 63, 20 - bias/2 + tech - war_demand/2 - blockade/2 + jitter)
scarcity = (open_stock - remaining_stock)/2
buy = clamp(1, 999, base + base*(bias + 2*(3-tech) + war_demand + blockade)/100
                   + jitter + scarcity)
sell = max(0, buy - max(2, (buy+9)/10))
```

War goods are Food, Radioactives, Machinery, Alloys, Firearms and Medical supplies. A blockaded Industrial tech 3 market at the front with jitter 0 starts with 15 lots of Machinery and charges 85 credits before stock changes. Quotes are recalculated for each lot in a multi-lot trade. For a sale compute the payout against the stock after that lot is added. Check a batch against cash, stock, law and cargo capacity before applying any part of the batch. Reject purchases that exceed available stock and sales that would take stock above 63. Save the 16 remaining stocks for the active station and current day. Reset stocks on a successful jump or a new day. A valid local permit is standing ≥32 with the controlling faction and a zero bounty there.

Patrols scan once per approach attempt and once after an illegal system entry. Roll `H(seed, system_id, day, scan_serial) % 100` against a 20% base chance, +30 if blockaded, +15 at a faction core, or 5% total in Anarchy. Increment the persisted scan serial after each draw. In controlled space, detected banned cargo or unpermitted restricted cargo is confiscated, adds 25 credits per banned lot or 10 per restricted lot to the local bounty, and reduces local standing by 12. A faction port denies docking at bounty ≥100 or standing ≤−64. Departing or otherwise eligible commanders can pay a local bounty at the lobby. Smuggling buys cheaply at Anarchy ports and sells via smuggling contracts rather than the ordinary controlled market.

## Galaxy and wars

Generate an 8×8 or 8×16 system chart from one 16-bit seed. Use IDs in row-major order with zero-based coordinates `x = id & 7, y = id >> 3`. Position is `(12*x+(hash0&3), 12*y+(hash1&3))`. Seeded hash arguments are words, folded in order by `h = (25173 × (h XOR arg) + 13849) & $FFFF` starting at the seed, then return `h XOR (h >> 7)`. Define `hash0 = H(seed,id,0)`, `hash1 = H(seed,id,1)`. Economy is `H(seed,id,2)%5` in table order, tech is `H(seed,id,3)&7`, and generated names pair two syllables from a fixed 16-entry list using low and high nibbles of `H(seed,id,4)`. Display the system ID alongside the name so repeated names remain navigable. Cardinal grid neighbors are hyperlane links. A jump costs the Manhattan distance between the two displayed coordinates (9–18 fuel units for adjacent systems). Space is connected, and every adjacent jump fits the base tank. Show a multi-hop chart route with a breadth-first search over the chart. Use the overlay scratch for the queue and predecessor array.

Faction IDs 0–3 are Federation Core, Rim Syndicate, Free Traders Guild and Iron Hegemony. ID 4 marks independent Anarchy. Pirates and smugglers are encounter roles without formal borders. Capital IDs are `9, 14, N−15, N−10` for a galaxy of N systems. Assign initial control to the nearest capital by Manhattan grid distance (ties go to the lower faction ID), except non-capitals become independent when the nearest capital is at least five grid steps away or the economy is Anarchy. Capitals retain the owner and use High-Tech economy, tech 7. Core systems are capitals and their initially adjacent systems of the same affiliation. The four faction relations use the six distinct unordered pairs. A four-byte system record stores:

| Byte | Fields |
|---|---|
| 0 | Bits 2–0 current owner, bits 5–3 original owner, bit 6 core, bit 7 active front. |
| 1 | Local pressure, 0–255. |
| 2 | Bits 2–0 current challenger (0–3, 7 none), bit 3 blockade, bits 7–4 unrest (0–15). |
| 3 | Capture notice days remaining, 0–8. |

Initialize pressure, unrest, blockade and capture notice to zero and challenger to 7. Advance the galactic day on a successful hyperjump or when the player takes a day of shore leave. Flight, rendering and disk time leave the day fixed. Simulate daily in ascending system and faction-pair order:

1. Count cardinal border links between each pair using the previous day's owners. Increase friction by `min(4,links)` when there is a border and subtract 1 otherwise, clamping to 0–31. At friction 24+ declare war if the pair shares a border and both factions have at least three ports. Start duration at 0 and increment on subsequent days. In a truce, decrement its remaining days while holding friction at 0 and resume peace when the counter reaches zero.
2. Record each war's previous front from the system flags, then clear front and blockade flags. Retain that war's defender while it remains eligible. Otherwise select one defender using a circular scan from `H(seed,day,pair_id)%N`. Skip capitals and systems already selected by an earlier pair. A defender must have a neighbor owned by the pair's other faction. If a different challenger last held that defender, reset pressure to zero. Set the challenger and front, then apply pressure `clamp(0,255,pressure + 12 + (H(seed,day,system_id,pair_id)&7) + unrest - (core?8:0))`. A blockade begins at 96. Defenders not selected lose 8 pressure (floor 0) and clear the challenger at 0. Resolve captures after selection so a capture cannot create a new front until the next day.
3. At pressure 224 or more, transfer control to the challenger, clear pressure, challenger, front and blockade, set unrest and capture notice to 8. Other non-front systems lose one unrest per day. Decrement existing capture notices before setting new ones. Negotiate peace after 20 war days if there is no remaining border, or after 48 days regardless. Start a 12-day truce. Clear pressure, challenger, front and blockade at borders where that war pair supplied the current owner and challenger. Post the treaty with its remaining days.

Spawner priority at a front is one Asp military patrol, then one Viper patrol for a blockade, then one civilian or pirate chosen by lawful/Anarchy weighting. Station and player scene reference slots take precedence over population within the three-render-object budget. Use the day and current system as the seed for entrant selection. The bulletin displays active front/control flags, active capture notices, and current wars/truces. A war-effort contract offers delivery of 4 lots of supplies to an owned front in four days for 240 credits and +6 standing, or an escort to an adjacent front for 180 credits and +4 standing. Accept one contract at a time. Recheck owner on delivery, or cancel without penalty if the port changed hands. Expiry costs 2 standing. Anarchy ports offer delivery of 2 lots of banned goods to a designated unblocked controlled port for 300 credits if the commander reaches the dock before the four-day deadline.

Standing is signed −128–+127 per faction. Bounties are unsigned 16-bit credit amounts, clamped at 65,535. Killing a lawfully hostile pirate pays 30 credits and +2 local standing. Attacking a neutral or an officer adds 80 bounty and costs 16 standing. Combat rank is derived from confirmed lawful kills (0 Novice, 8 Competent, 32 Veteran, 96 Elite), with the kill count saturated at 65,535. Preserve the criminal record as a bit per faction once a bounty has been issued, including after paying it.

## Commander save format

Step 5 stores `CMDR.SAV` in track 34, sector 1. It loads on boot. During the Step 5 arena, V saves and N reloads. The cartridge checks the directory before a manual save or load, verifies writes by reading the sector back, and changes live Commander fields only after a valid load. Multi-byte fields are big-endian.

| Sector offset | Fields |
|---|---|
| 0–4 | ASCII `CMDR`, version `1` |
| 5–10 | Credits (32 bits), kills (16 bits) |
| 11–13 | Ship class, fitted equipment byte, system ID |
| 14–29 | 16 cargo quantities in commodity order |
| 30–34 | Five signed reputation bytes in faction order |
| 35–253 | Reserved, zero on save |
| 254–255 | Sum of bytes 0–253 modulo 65,536 |

### Planned two-bank format

The full-game `CMDR.SAV` will contain two 1,024-byte banks at offsets 0 and 1024. Each bank starts with a 16-byte header containing four ASCII bytes `RRS1`, version byte (1), system count byte (64 or 128), generation word, payload length word (640), checksum word and four zero bytes. Use CRC-16/CCITT-FALSE (polynomial `$1021`, initial `$FFFF`, no reflection or final XOR) over all 1,024 bytes with checksum bytes 10–11 treated as zero. The CRC check value for ASCII `123456789` is `$29B1`. The 640-byte payload has a 128-byte commander section followed by the 512-byte system area. Zero unused system records, reserved fields and bank padding.

| Payload offset | Fields |
|---|---|
| 0–11 | seed:u16, day:u16, credits:u32, current_system:u8, last_dock:u8, hull_id:u8, fuel:u8 |
| 12–19 | weapons:u8, modules:u8, missiles:u8, hull_integrity:u8 (0–100), fore_shield:u8, aft_shield:u8, scan_serial:u16 |
| 20–35 | cargo[16]:u8 in commodity order |
| 36–52 | standing[5]:s8, bounty[5]:u16, lawful_kills:u16 |
| 53–59 | criminal_record bitset:u8, market_system:u8, market_day:u16, contract_type:u8 (0 none, 1 supply, 2 escort, 3 smuggling), contract_faction:u8, contract_destination:u8 |
| 60–77 | Six 3-byte faction-pair records in ascending lexicographic faction-ID order. Each is status (0 peace, 1 war, 2 truce), friction 0–31, then days at war or truce days remaining. |
| 78–93 | remaining_stock[16]:u8 |
| 94–99 | contract_commodity:u8, contract_quantity:u8, deadline:u16, reward:u16 |
| 100–127 | Reserved, zero. |
| 128–639 | 128 system records in ID order, four bytes each. |

Use system ID `$FF` for no saved market. Compute deadline comparisons modularly. Compare generation words modulo 65,536 with a half-range test. On load, validate both banks' signatures, lengths, checksums and field ranges, then select the newest valid generation. Stage saves in RAM. Update the invalid or older bank by writing its three trailing sectors first, then its header sector. Read the bank back and verify before reporting success. On failed I/O keep the current game in RAM and use the other bank on re-entry. If both banks are invalid, offer a new Commander. Write-protected media supports flight and docking but reports save failure.

## Integration checks

Validate all hulls in the asset generator and regenerate the Phase 2 ROM assets from the canonical three meshes. In the hybrid implementation, test 32 KiB and 64 KiB CoCo 1/2 configurations with a slot 1 cartridge, slot 4 FDC, and the disk inserted, removed and write-protected. Check RAM shim/stack bounds, consecutive slot switches, a pending VSYNC at entry, sector I/O errors and repeated failed loads. Interrupt saves after each sector write. The previous valid bank should still load. Run a fixed-seed replay through trade, a scan, war declaration, blockade, capture, treaty and save/reload, comparing resulting prices, stock and political state with an independent host calculation.
