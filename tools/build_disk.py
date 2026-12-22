"""Build the Step 5 raw CoCo floppy image."""

import argparse
from pathlib import Path
from struct import pack

from gen_assets import SHIPS, mesh_records

SECTOR_SIZE = 256
SECTORS_PER_TRACK = 18
TRACKS = 35
MESH_TRACK, MESH_SECTOR = 1, 2
SAVE_TRACK, SAVE_SECTOR = 34, 1


def mesh_pack():
    payload = bytearray()
    directory = bytearray()
    offset = 8 + 6 * len(SHIPS)
    for hull_id, ship in enumerate(SHIPS.values()):
        vertices, planes, edges = mesh_records(ship["label"], ship["vertices"])
        record = bytearray((len(vertices), len(planes), len(edges)))
        for vertex in vertices:
            record.extend(pack(">bbb", *vertex))
        for plane in planes:
            record.extend(pack(">bbbh", *plane))
        for edge in edges:
            record.extend(bytes(edge))
        directory.extend(pack(">BBHH", hull_id, 0, offset, len(record)))
        payload.extend(record)
        offset += len(record)
    return pack(">4sBBH", b"RRM1", len(SHIPS), 0, offset) + directory + payload


def starter_save():
    # Adder, forward Pulse Laser, 600 credits and zero kills.
    data = bytearray(pack(">4sBIHBBB16B5b", b"CMDR", 1, 600, 0, 1, 1, 0,
                          *([0] * 16), *([0] * 5)))
    data.extend(bytes(SECTOR_SIZE - 2 - len(data)))
    return data + pack(">H", sum(data) & 0xFFFF)


def build_disk(path):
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
    put(SAVE_TRACK, SAVE_SECTOR, starter_save())
    path.write_bytes(image)
    print(f"Wrote {path.name} ({len(image)} bytes), 11 hulls ({len(meshes)} bytes, {sectors} sectors)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    build_disk(parser.parse_args().output)
