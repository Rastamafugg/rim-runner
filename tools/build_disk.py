"""Build the Step 5 raw CoCo floppy image."""

import argparse
import json
from pathlib import Path
from struct import pack

from build_sprites import FACINGS, HULLS, build_sprites
from gen_assets import SHIPS, detailed_mesh_records, hull_descriptor

SECTOR_SIZE = 256
SECTORS_PER_TRACK = 18
TRACKS = 35
MESH_TRACK, MESH_SECTOR = 1, 2
RRM3_TRACK, RRM3_SECTOR = 5, 1
RRM3_CAPACITY = 0x7000 - 0x5800
FAR_TRACK, FAR_SECTOR, FAR_SECTORS = 3, 1, 30
FAR_BOOT_OFFSET = 32
SCENARIO_TRACK, SCENARIO_SECTOR = 2, 1
EVENT_SECTOR, EVENT_SECTORS = 2, 3
SAVE_TRACK, SAVE_SECTOR = 34, 1


TRACK2_HULLS = ("omega_destroyer", "oneill_station", "starfury_mk1")
TRACK2_RUNTIME = (
    (0x5B, 0x01, 0, 2, 36, 12, 100),
    (0x0F, 0x05, 7, 2, 36, 20, 0),
    (0x24, 0x01, 2, 1, 26, 4, 35),
)


def geometry(ship):
    vertices, planes, edges, details = detailed_mesh_records(ship)
    record = bytearray((len(vertices), len(planes), len(edges)))
    for vertex in vertices:
        record.extend(pack(">bbb", *vertex))
    for plane in planes:
        record.extend(pack(">bbbh", *plane))
    for edge in edges:
        record.extend(bytes(edge))
    record.append(len(details))
    for detail in details:
        record.extend(bytes(detail))
    return record


def compound_record(ship, metadata):
    class_drive, factions, role, slots, radius, hp, bounty = metadata
    parts = ship["parts"]
    headers = bytearray()
    payload = bytearray()
    for part in parts:
        spin = part.get("spin", {})
        if spin and spin["axis"] != "z":
            raise ValueError("RRM3 supports rotation about local +Z")
        # Signed rates are in half-units of the 16-bit phase accumulator.
        degrees = spin.get("rate", 0)
        rate = round(degrees * 32768 / 360)
        # The gallery models some parts in parent coordinates. Center the
        # geometry for depth sorting, retaining the rotor's original XY axis.
        center = [(min(axis) + max(axis)) // 2 for axis in zip(*part["vertices"])]
        if spin:
            center[:2] = [0, 0]

        def local(point):
            return [value - origin for value, origin in zip(point, center)]

        offset = [a + b for a, b in zip(part.get("offset", (0, 0, 0)), center)]
        headers.extend(pack(">bbbbH", *offset, rate,
                            6 * len(parts) + len(payload)))
        local_part = dict(part, vertices=[local(point) for point in part["vertices"]],
                          details=[dict(path, points=[local(point) for point in path["points"]])
                                   for path in part["details"]])
        payload.extend(geometry(local_part))
    runtime = dict(gun=(0, 0, 15), target_radius=radius, base_hp=hp,
                   bounty=bounty, missiles=0, scoopable=False)
    descriptor = hull_descriptor(dict(ship, runtime=runtime))
    return headers + payload + descriptor + bytes((class_drive, factions, role, slots))


def mesh_pack(*, extended=False):
    records = [(int(extended), geometry(ship) + hull_descriptor(ship))
               for ship in SHIPS.values()]
    if extended:
        concepts = json.loads(Path(__file__).with_name("ship_concepts.json").read_text(encoding="utf-8"))
        records.extend((len(concepts[key]["parts"]), compound_record(concepts[key], metadata))
                       for key, metadata in zip(TRACK2_HULLS, TRACK2_RUNTIME))
    payload = bytearray()
    directory = bytearray()
    offset = 8 + 6 * len(records)
    for hull_id, (part_count, record) in enumerate(records):
        directory.extend(pack(">BBHH", hull_id, part_count, offset, len(record)))
        payload.extend(record)
        offset += len(record)
    return pack(">4sBBH", b"RRM3", len(records), 0, offset) + directory + payload


def starter_save(day=0, minute=0):
    # Adder, forward Pulse Laser, 600 credits and zero kills.
    data = bytearray(pack(">4sBIHBBB16B5b", b"CMDR", 1, 600, 0, 1, 1, 0,
                          *([0] * 16), *([0] * 5)))
    if not 0 <= minute < 1440:
        raise ValueError("Minute of day must be in 0..1439")
    data.extend(pack(">HH", day, minute))
    data.extend(bytes(SECTOR_SIZE - 2 - len(data)))
    return data + pack(">H", sum(data) & 0xFFFF)


def inactive_scenario():
    data = bytearray(SECTOR_SIZE)
    data[:8] = pack(">4sBBBB", b"RRSN", 1, 0, 0xFF, 1)
    for slot in range(3):
        data[16 + slot * 16] = 0xFF
    data[-2:] = pack(">H", sum(data) & 0xFFFF)
    return data


def build_disk(path, event_runner=None, far_boot=None, far_overlay=None, *, docked=None):
    image = bytearray(TRACKS * SECTORS_PER_TRACK * SECTOR_SIZE)

    def put(track, sector, data):
        offset = (track * SECTORS_PER_TRACK + sector - 1) * SECTOR_SIZE
        image[offset:offset + len(data)] = data

    meshes = mesh_pack()
    sectors = (len(meshes) + SECTOR_SIZE - 1) // SECTOR_SIZE
    if len(SHIPS) != 11 or not 1 <= sectors <= SECTORS_PER_TRACK - MESH_SECTOR + 1:
        raise ValueError("The 11-hull pack must fit in the remainder of track 1")
    header = pack(">4sBBBBBHH", b"RIM1", MESH_TRACK, MESH_SECTOR, sectors,
                  SAVE_TRACK, SAVE_SECTOR, len(meshes), sum(meshes) & 0xFFFF)
    extended = mesh_pack(extended=True)
    extended_sectors = (len(extended) + SECTOR_SIZE - 1) // SECTOR_SIZE
    if extended_sectors * SECTOR_SIZE > RRM3_CAPACITY:
        raise ValueError("The full RRM3 pack exceeds CoCo 3 overlay RAM")
    header = header.ljust(16, b"\0") + pack(
        ">4sBBBHH", b"RRM3", RRM3_TRACK, RRM3_SECTOR, extended_sectors,
        len(extended), sum(extended) & 0xFFFF)
    if (far_boot is None) != (far_overlay is None):
        raise ValueError("Far fleet requires both its bootstrap and overlay")
    if far_boot is not None:
        sprites, radii, hull_info = build_sprites()
        # Metadata is indexed by on-disk hull ID. Missing hulls have no radius.
        metadata = bytearray(2 * len(SHIPS))
        for sheet, (hull, radius) in enumerate(hull_info):
            metadata[2*hull:2*hull+2] = bytes((sheet, radius))
        total = FAR_SECTORS * SECTOR_SIZE
        payload = far_overlay + metadata + radii + sprites
        if len(payload) > total - 8 or not 0 < len(far_boot) <= 254 - FAR_BOOT_OFFSET:
            raise ValueError("Far fleet exceeds its reserved disk or RAM area")
        used = len(payload) + 8
        payload = payload.ljust(total - 8, b"\0")
        header = header.ljust(FAR_BOOT_OFFSET, b"\0")
        bootstrap = far_boot.ljust(254 - FAR_BOOT_OFFSET, b"\0")
        header += bootstrap + pack(">H", (sum(bootstrap) & 0xFFFF) ^ 0x5300)
        put(FAR_TRACK, FAR_SECTOR, pack(">4sBBH", b"RRSP", len(HULLS), 1,
                                      sum(payload) & 0xFFFF) + payload)
        print(f"RRSP: {len(HULLS)} hulls, {FACINGS} facings, {len(sprites)} sprite bytes, "
              f"{used}/{total} RAM bytes, tracks 3–4 ({FAR_SECTORS} sectors).")
    put(1, 1, header)
    put(MESH_TRACK, MESH_SECTOR, meshes)
    put(RRM3_TRACK, RRM3_SECTOR, extended)
    put(SCENARIO_TRACK, SCENARIO_SECTOR, inactive_scenario())
    if event_runner is not None:
        capacity = EVENT_SECTORS * SECTOR_SIZE - 2
        if not 0 < len(event_runner) <= capacity:
            raise ValueError("The event runner must fit in track 2, sectors 2-4")
        payload = event_runner.ljust(capacity, b"\0")
        checksum = (sum(payload) & 0xFFFF) ^ 0x4500
        put(SCENARIO_TRACK, EVENT_SECTOR, payload + pack(">H", checksum))
    if docked is not None:
        if len(docked) != 4:
            raise ValueError("The dock directory requires four overlays")
        directory = bytearray(b"RRD1\x01\x04\x00\x00")
        for app_id, (track, overlay) in enumerate(zip((8, 10, 12, 14), docked)):
            sectors = (len(overlay) + SECTOR_SIZE - 1) // SECTOR_SIZE
            if not 1 <= sectors <= SECTORS_PER_TRACK or overlay[:6] != b"RRO1" + bytes((app_id, 1)):
                raise ValueError("Invalid RRO1 overlay")
            directory += pack(">BBH", track, sectors, len(overlay))
            put(track, 1, overlay)
        put(7, 1, directory)
    put(SAVE_TRACK, SAVE_SECTOR, starter_save())
    path.write_bytes(image)
    print(f"Wrote {path.name} ({len(image)} bytes), 11 legacy hulls ({len(meshes)} bytes), "
          f"14 CoCo 3 hulls ({len(extended)} bytes)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--event-runner", type=Path)
    parser.add_argument("--far-boot", type=Path)
    parser.add_argument("--far-overlay", type=Path)
    parser.add_argument("--docked", nargs=4, type=Path)
    args = parser.parse_args()
    build_disk(args.output, *(path.read_bytes() if path else None
                              for path in (args.event_runner, args.far_boot, args.far_overlay)),
               docked=[path.read_bytes() for path in args.docked] if args.docked else None)
