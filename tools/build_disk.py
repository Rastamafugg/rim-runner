"""Build the Step 5 raw CoCo floppy image."""

import argparse
from pathlib import Path
from struct import pack

from gen_assets import SHIPS, detailed_mesh_records, hull_descriptor

SECTOR_SIZE = 256
SECTORS_PER_TRACK = 18
TRACKS = 35
MESH_TRACK, MESH_SECTOR = 1, 2
SCENARIO_TRACK, SCENARIO_SECTOR = 2, 1
EVENT_SECTOR, EVENT_SECTORS = 2, 3
SAVE_TRACK, SAVE_SECTOR = 34, 1


def mesh_pack():
    payload = bytearray()
    directory = bytearray()
    offset = 8 + 6 * len(SHIPS)
    for hull_id, ship in enumerate(SHIPS.values()):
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
        record.extend(hull_descriptor(ship))
        directory.extend(pack(">BBHH", hull_id, 0, offset, len(record)))
        payload.extend(record)
        offset += len(record)
    return pack(">4sBBH", b"RRM3", len(SHIPS), 0, offset) + directory + payload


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


def build_disk(path, event_runner=None):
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
    put(1, 1, header)
    put(MESH_TRACK, MESH_SECTOR, meshes)
    put(SCENARIO_TRACK, SCENARIO_SECTOR, inactive_scenario())
    if event_runner is not None:
        capacity = EVENT_SECTORS * SECTOR_SIZE - 2
        if not 0 < len(event_runner) <= capacity:
            raise ValueError("The event runner must fit in track 2, sectors 2-4")
        payload = event_runner.ljust(capacity, b"\0")
        checksum = (sum(payload) & 0xFFFF) ^ 0x4500
        put(SCENARIO_TRACK, EVENT_SECTOR, payload + pack(">H", checksum))
    put(SAVE_TRACK, SAVE_SECTOR, starter_save())
    path.write_bytes(image)
    print(f"Wrote {path.name} ({len(image)} bytes), 11 hulls ({len(meshes)} bytes, {sectors} sectors)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--event-runner", type=Path)
    args = parser.parse_args()
    build_disk(args.output, args.event_runner.read_bytes() if args.event_runner else None)
