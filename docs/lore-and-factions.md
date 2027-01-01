# Rim Runner — Lore, Factions & Fleet Doctrine

This document expands the setting and faction context behind the mechanics in [game-design.md](game-design.md) and maps the ship concepts in [ship_concepts.json](../tools/ship_concepts.json) to state navies, commercial fleets, underworld groups, and milestone story missions.

---

## 1. Setting & Technology Anchor

### No Artificial Gravity
Rim Runner takes place across an 8×8 or 8×16 frontier sector connected by fixed hyperlane jumps (9–18 fuel units per hop). **Artificial gravity plating does not exist.** Any vessel or station that houses crews for weeks or months must generate centrifugal gravity via rotation:

- **Orbital Stations** (`coriolis`, `outpost`, `dodo`, `spindle_station`, `oneill_station`, `twin_drum_base`) rotate around their primary `+Z` axis. Pilots docking manually must match the entrance slot's roll rate before thrusting into the bay. Large habitats like the O'Neill cylinder station use a stationary bearing collar to mount non-rotating solar arrays and docking hubs clear of the spinning hull.
- **Capital Warships** (`omega_destroyer`, `leonov_cruiser`, `ring_frigate`, `iron_dreadnought`) mount rotating mid-ship centrifuge drums connected to stationary bow weapon decks and aft drive blocks through narrowed bearing collars.
- **Fighters, Couriers & Freighters** operate in zero-G for short-to-medium sorties. Commercial hulls use flight-assist **coupled drives** (velocity tracks nose heading), while state-funded interceptors (`starfury_mk1`, `vector_twin`, `hammerhead_rcs`) mount four-corner **decoupled Newtonian RCS** pods for rapid attitude flips and lateral strafing.

### Civilian Conversions & Salvage
Military-grade drives and heavy armor are tightly controlled by High-Tech core shipyards (tech 5–7). Outside controlled space, Anarchy shipyards and underworld mechanics strip surplus military craft or bolt weapons, illicit shields, and concealed bays onto mass-produced civilian hulls (`adder`, `cobra`, `shuttle`, `bulk_catamaran`, `rim_smuggler`).

---

## 2. The Four Territorial Factions

Faction IDs, capitals, and border-war mechanics match [game-design.md](game-design.md#galaxy-and-wars).

### Faction 0 — Federation Core (Capital ID `9`)
- **History & Identity**: The oldest governing bloc in the sector, descended from the original colonial charter authority. Controls High-Tech core worlds, enforces strict customs scans (`+15%` scan rate in core systems), and maintains the sector's most standardized professional navy.
- **Political Posture**: Seeks to preserve stable trade lanes and contain Iron Hegemony expansion while suppressing piracy along the rim.
- **Naval Doctrine**: Combined-arms precision. Uses rotating-centrifuge cruisers (`omega_destroyer`) and armored carriers (`atlas_carrier`) as fleet anchors, screened by decoupled-RCS fighters (`starfury_mk1`) and stealth hunter-killers (`aegis_interceptor`, `wraith_stealth`). System security relies on `viper` patrol wings.
- **Visual Silhouette**: Clean geometric symmetry, faceted wedges, standardized octagonal/hexagonal centrifuge drums.

### Faction 1 — Rim Syndicate (Capital ID `14`)
- **History & Identity**: A coalition of outer-rim mining magnates, private security firms, and frontier governors who broke away from Federation taxation decades ago. Tolerates gray-market commerce and hires privateers during border conflicts.
- **Political Posture**: Opportunistic and expansionist toward weak border worlds; frequently clashes with the Free Traders Guild over resource lanes and with the Federation Core over tariffs.
- **Naval Doctrine**: Speed, raiding, and asymmetric disruption. Fields fast interceptors (`krait`, `vector_twin`), blockade-running couriers (`arrowhead_courier`), and privately contracted escort corvettes (`hammerhead_rcs`). Relies on `leonov_cruiser` command ships rather than heavy siege fleets.
- **Visual Silhouette**: Sharp forward-swept darts, twin-boom profiles, and lean frontier hulls.

### Faction 2 — Free Traders Guild (Capital ID `N-15`)
- **History & Identity**: A mercantile confederation of independent ports, shipping houses, and commercial insurers. The player starts here in an `adder` with 600 credits and a Pulse Laser.
- **Political Posture**: Prefers open borders and low friction, but defends its charter lanes fiercely when blockaded. Relies heavily on independent contractors (the player) for war-effort supply runs and convoy escorts.
- **Naval Doctrine**: Defensive convoy protection and armed merchantmen. Its standing fleet centers on `cobra`, `python`, and `bulk_catamaran` haulers escorted by hired `viper` / `krait` wings and long-range `leonov_cruiser` fleet tenders.
- **Visual Silhouette**: Classic wedge traders, wide twin-hull freighters, and standardized Coriolis/Dodo trade hubs.

### Faction 3 — Iron Hegemony (Capital ID `N-10`)
- **History & Identity**: A heavily industrialized, authoritarian breakaway state built around deep-core mining worlds and state-owned shipyards. Treats border expansion as an economic necessity to feed its heavy industry.
- **Political Posture**: High border friction; initiates prolonged siege campaigns and blockades (`pressure >= 96`) to starve neighboring ports into surrender.
- **Naval Doctrine**: Heavy armor, missile saturation, and blockade warfare. Anchors war fronts with `iron_dreadnought` and `ring_frigate` capital hulls, supported by `valkyrie_bomber` assault wings, `hammerhead_rcs` heavy escorts, `convoy_barge` logistics tenders, and fortified `citadel_station` ports.
- **Visual Silhouette**: Slab-sided armored hulls, wide hammerhead prows, and heavy octagonal/hexagonal siege drums.

### ID 4 — Independent Anarchy / Frontier
- **History & Identity**: Unclaimed systems (`>= 5` grid steps from any capital) and lawless Anarchy economies where no state customs authority operates (`5%` patrol scan chance).
- **Role in Gameplay**: Banned goods (`Slaves`, `Narcotics`) trade openly here at steep discounts. Anarchy stations (`outpost`, `tetra_outpost`, `orbital_drydock`) serve as staging grounds for smugglers, pirate clans, crime rings, and black-market contracts.

---

## 3. Fleet Matrix by Faction & Role

| Role | Federation Core (0) | Rim Syndicate (1) | Free Traders Guild (2) | Iron Hegemony (3) | Illegal / Underworld (4) |
|---|---|---|---|---|---|
| **Carrier / Capital** | `omega_destroyer`, `atlas_carrier` | `leonov_cruiser` | `leonov_cruiser` | `iron_dreadnought`, `ring_frigate` | Hijacked `leonov_cruiser` *(story boss)* |
| **Convoy Escort** | `asp`, `hammerhead_rcs` | `krait`, `vector_twin` | `cobra`, `krait` | `hammerhead_rcs`, `valkyrie_bomber` | `razorback_raider`, stolen `viper` |
| **Patrol / Police** | `viper`, `starfury_mk1` | `vector_twin`, `viper` | `viper` | `viper`, `asp` | — |
| **Stealth / Hunter** | `wraith_stealth`, `aegis_interceptor` | `arrowhead_courier` | `aegis_interceptor` *(hired)* | `wraith_stealth` | Modified `arrowhead_courier` |
| **Assault / Bomber** | `valkyrie_bomber` | `razorback_raider` | — | `valkyrie_bomber` | Armed `shuttle` *(insurgent)* |
| **Logistics / Trade** | `convoy_barge`, `tanker_tender` | `rim_smuggler`, `shuttle` | `adder`, `cobra`, `python`, `bulk_catamaran` | `convoy_barge`, `tanker_tender` | `qship_merchant`, `rim_smuggler` |
| **Stations** | `coriolis`, `dodo`, `oneill_station` | `coriolis`, `outpost`, `spindle_station` | `coriolis`, `dodo`, `oneill_station` | `citadel_station`, `twin_drum_base` | `outpost`, `tetra_outpost`, `orbital_drydock` |

---

## 4. Illegal & Non-State Sub-Factions

Illegal actors share no formal territory on the galactic chart, but their behavior and hulls differ sharply:

1. **Smugglers**
   - **Hulls**: `rim_smuggler`, `arrowhead_courier`, stripped `adder` / `cobra`.
   - **Tactics**: Avoid combat, run high thrust/evasive weaves, carry banned or restricted cargo between Anarchy ports and blockaded front worlds.
2. **Pirate Clans**
   - **Hulls**: `sidewinder`, `razorback_raider`, up-gunned civilian `adder` / `cobra`, stolen `krait`.
   - **Tactics**: Joust / boom-and-zoom attacks along unguarded hyperlanes and outside the 48-unit station safe zone; target lone traders and drop scoopable salvage when destroyed.
3. **Organized Crime Rings / Cartels**
   - **Hulls**: `qship_merchant` (disguised freighters with concealed gun pods), `razorback_raider` escorts, surplus `viper` enforcers.
   - **Tactics**: Operate protection rackets in border and Anarchy systems; Q-ships bait attackers or ambush customs patrols.
4. **Terrorists & Insurgent Cells**
   - **Gameplay Link**: Driven directly by each system's `unrest (0–15)` and `capture_notice (0–8)` values from [game-design.md](game-design.md#galaxy-and-wars).
   - **Hulls**: Converted civilian `shuttle`, `adder`, and `arrowhead_courier` hulls rigged with heavy forward ordnance.
   - **Tactics**: Spawn in recently captured or high-unrest systems to ambush occupying patrols and military `convoy_barge` / `tanker_tender` logistics ships, raising local pressure and disrupting war-effort deliveries.

---

## 5. War Simulation & Space-Encounter Tie-Ins

The daily faction simulation in [game-design.md](game-design.md#galaxy-and-wars) translates directly into visible ship traffic:

- **Peace (`friction < 24`, `unrest < 4`)**: Standard `viper` customs patrols, civilian `adder` / `cobra` / `shuttle` / `python` traders, occasional lone `sidewinder` pirates outside the safe zone.
- **High Unrest (`unrest >= 6` or `capture_notice > 0`)**: Insurgent converted shuttles/couriers attack occupying patrols and supply convoys; bounties on insurgents pay double standing with the occupying owner.
- **Active War Front (`front = 1`, `pressure < 96`)**: Military `asp` / `starfury_mk1` / `valkyrie_bomber` patrols, `convoy_barge` / `tanker_tender` supply runs, and war-effort delivery/escort contracts.
- **Blockade (`blockade = 1`, `pressure >= 96`)**: Capital warship (`omega_destroyer`, `iron_dreadnought`, or `ring_frigate`) holds orbit outside the station safe zone with fighter escorts; customs scan rate jumps `+30%`, and war-goods prices spike (`+18%` blockade premium on top of `+20%` front demand).
- **Truce (`12 days`)**: Capital ships withdraw, front/blockade flags clear, and reconstruction demand keeps Machinery, Alloys, and Medical supplies profitable for several days.

---

## 6. Milestone Story-Line Missions

Unlocked by Combat Rank and Faction Standing so the sandbox war simulation has authored turning points:

1. **The Phantom Convoy (Competent / +16 Guild or Federation Standing)**
   - **Brief**: Trade freighters are vanishing along a quiet border lane with no pirate distress calls.
   - **Encounter**: Investigating the flagged system reveals a Cartel **Q-ship** (`qship_merchant`) backed by two `razorback_raider` escorts posing as a stranded merchant. Destroying or disabling the Q-ship yields a high bounty and intel on a hidden Cartel staging point.
2. **Break the Iron Ring (Veteran / +32 Standing with any defending faction)**
   - **Brief**: An enemy blockade (`blockade = 1`) threatens a key border world's imminent capture (`pressure >= 180`).
   - **Encounter**: Escort a friendly `tanker_tender` / `convoy_barge` past a hostile capital ship (`iron_dreadnought` or `omega_destroyer`) and its `valkyrie_bomber` screen to deliver emergency supplies to the station, dropping system pressure by 64 points.
3. **The Hijacked Centrifuge (Veteran / +48 Standing or High Anarchy Bounty Hunter)**
   - **Brief**: A major Crime Ring has seized and refitted a decommissioned `leonov_cruiser` (or hidden `spindle_station` citadel) in a deep Anarchy sector as a mobile smuggling carrier.
   - **Encounter**: Multi-wave assault—clear the `razorback_raider` / stolen `viper` fighter screen, dodge point-defense bolts from the rotating capital hull, and destroy the carrier's bridge/core to collapse the cartel's smuggling network across the sector.
4. **Insurgent Dawn (Elite / Any Faction)**
   - **Brief**: A recently conquered core-adjacent world (`unrest >= 10`) is about to erupt into a full-scale uprising.
   - **Choice**: Side with the occupying state (destroy the insurgent strike wing and protect the military `convoy_barge`) or smuggle `Firearms` and `Medical supplies` past the blockade to trigger an immediate liberation flip and earn permanent hero standing with the original owner.
