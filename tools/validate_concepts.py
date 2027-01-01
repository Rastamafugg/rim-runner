"""Check the gallery using the actual ROM generator's exact integer hull routines."""
import json
import math
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from gen_assets import detailed_mesh_records

HERE = Path(__file__).resolve().parent
ROTORS = {"omega_destroyer": 0.9, "leonov_cruiser": -1.1,
          "ring_frigate": 0.7, "spindle_station": 0.5, "oneill_station": 0.6,
          "iron_dreadnought": 0.8, "orbital_drydock": 0.4,
          "cartel_carrier": -1.1, "guild_trading_post": 0.45}
FACTIONS = {"Federation Core", "Iron Hegemony", "Free Traders Guild",
            "Rim Syndicate", "Illegal / Underworld"}
ROLES = {"Carrier / Capital", "Convoy Escort", "Patrol / Police", "Stealth / Hunter",
         "Assault / Bomber", "Logistics / Trade", "Stations"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def budget(part):
    # Generator enumerates supporting planes from vertex triples, reduces by
    # gcd, verifies true corners, signed limits, radius and Euler characteristic.
    vertices, planes, edges, details = detailed_mesh_records(part)
    v, f, e = len(part["vertices"]), len(planes), len(edges)
    require(v <= 16 and f <= 16 and v - e + f == 2, "invalid convex hull")
    require(all(math.gcd(*n) == 1 and max(map(abs, n)) <= 127
                for *n, d in planes), "bad primitive normal")
    offset = part.get("offset", [0, 0, 0])
    require(len(offset) == 3 and all(type(x) is int for x in offset), "bad offset")
    for point in vertices:
        require(all(type(x) is int and abs(x) <= 30 and abs(x + dx) <= 30
                    for x, dx in zip(point, offset)), f"out of bounds {point}")
    for path in part["details"]:
        require(type(path["closed"]) is bool, "invalid closed flag")
        n = path["normal"]
        if n is not None:
            # These designs require exact coplanarity even though the editor
            # permits up to one unit of quantization.
            d = next(d for *normal, d in planes if normal == n)
            for p in path["points"]:
                require(sum(x*y for x, y in zip(n, p)) == d, f"off plane {p}")
    size = 4 + 3*len(vertices) + 5*f + 4*e + 3*len(details)
    return v, f, e, size


def bounds(part, degrees):
    """World-space bounding box including wire details and fixed translation."""
    angle = math.radians(degrees)
    c, s = math.cos(angle), math.sin(angle)
    dx, dy, dz = part.get("offset", (0, 0, 0))
    points = part["vertices"] + [v for path in part["details"] for v in path["points"]]
    rotated = ((c*x - s*y + dx, s*x + c*y + dy, z + dz) for x, y, z in points)
    return [(min(axis), max(axis)) for axis in zip(*rotated)]


def check_joints(parts):
    # Equal rates form one rigid assembly. Also check opposed drums against
    # each other. Shared bearing faces are permitted, penetration is not.
    pairs = 0
    for speed in {p["spin"]["rate"] for p in parts if "spin" in p}:
        rotor = [p for p in parts if p.get("spin", {}).get("rate") == speed]
        fixed = [p for p in parts if "spin" not in p]
        def radius_sq(p):
            dx, dy, _ = p.get("offset", (0, 0, 0))
            return max((x+dx)**2 + (y+dy)**2 for x,y,z in p["vertices"])
        radius = max(map(radius_sq, rotor))
        aft = min(bounds(p, 0)[2][0] for p in rotor)
        fore = max(bounds(p, 0)[2][1] for p in rotor)
        # End-mounted drums need a bearing only on the inboard side.
        behind = [p for p in fixed if bounds(p, 0)[2][1] <= aft]
        ahead = [p for p in fixed if bounds(p, 0)[2][0] >= fore]
        for end, index, neighbors in [(aft, 1, behind), (fore, 0, ahead)]:
            if neighbors:
                require(any("collar" in p["name"].lower() and radius_sq(p) < radius
                            and bounds(p, 0)[2][index] == end for p in neighbors),
                        f"{rotor[0]['label']} missing narrowed bearing at z={end}")
    for moving in parts:
        if "spin" not in moving:
            continue
        rate = moving["spin"]["rate"]
        for other in parts:
            other_rate = other.get("spin", {}).get("rate", 0)
            if other_rate and other_rate >= rate:
                continue
            pair = moving["label"] + " / " + other["label"]
            pairs += 1
            for degrees in range(0, 360, 10):
                a = bounds(moving, degrees)
                b = bounds(other, degrees * other_rate / rate)
                require(any(hi <= low or high <= lo
                            for (lo, hi), (low, high) in zip(a, b)),
                        f"{pair} overlapping bounds at {degrees} degrees")
            # Z is invariant under every allowed rotation. Enforce separation
            # continuously, including orientations between sampled angles.
            require(a[2][1] <= b[2][0] or b[2][1] <= a[2][0],
                    f"{pair} lacks continuous axial clearance")
    return pairs


def main():
    raw = (HERE / "ship_concepts.json").read_bytes()
    catalog = json.loads(raw)
    required = ROTORS.keys() | {"twin_drum_base", "fed_cutter", "syndicate_corsair",
                               "guild_superhauler", "hegemony_dropship",
                               "insurgent_gunshuttle", "syndicate_stealth",
                               "starfury_mk1", "vector_twin", "hammerhead_rcs",
                               "arrowhead_courier", "rim_smuggler", "bulk_catamaran",
                               "convoy_barge", "razorback_raider", "aegis_interceptor",
                               "valkyrie_bomber", "tetra_outpost", "citadel_station",
                               "atlas_carrier", "wraith_stealth", "qship_merchant",
                               "tanker_tender"}
    require(len(catalog) == 32 and required <= catalog.keys(),
            "catalog incomplete")
    labels = set()
    checks = 0
    print(f"{'Concept':22} Parts   V   F   E  Bytes  Pairs  Hits  Result")
    for key, ship in catalog.items():
        require(isinstance(ship["factions"], list) and ship["factions"]
                and set(ship["factions"]) <= FACTIONS and ship["fleet_role"] in ROLES,
                f"{key} invalid faction or role")
        for faction, roles in ship.get("roles_by_faction", {}).items():
            require(faction in ship["factions"] and roles and set(roles) <= ROLES
                    and len(set(roles)) == len(roles), f"{key} invalid fleet matrix")
        parts = ship.get("parts", [ship])
        rates = []
        totals = []
        for part in parts:
            label = part["label"]
            require(label not in labels, f"duplicate label {label}")
            labels.add(label)
            if "spin" in part:
                require(part["spin"]["axis"] == "z", f"{label} spin axis")
                rates.append(part["spin"]["rate"])
            try:
                totals.append(budget(part))
            except ValueError as error:
                raise ValueError(f"{label} | {error}") from error
        expected = {ROTORS[key]} if key in ROTORS else set()
        if key == "twin_drum_base":
            expected = {-0.7, 0.7}
        require(set(rates) == expected and len(rates) < len(parts),
                f"{key} rotor mismatch")
        pairs = check_joints(parts)
        checks += 36 * pairs
        v, f, e, size = map(sum, zip(*totals))
        print(f"{key:22} {len(parts):5} {v:3} {f:3} {e:3} {size:6} {pairs:6}     0  PASS")
    html = (HERE / "ship_gallery.html").read_bytes()
    start = b'<script id="catalog" type="application/json">'
    embedded = html.partition(start)[2].partition(b"</script>")[0]
    require(embedded == raw, "embedded catalog differs from ship_concepts.json")
    print(f"{len(catalog)}/32 passed | {len(labels)} convex parts | {checks} pair-angle checks"
          " | zero intersections | embedded catalog identical")


if __name__ == "__main__":
    main()

