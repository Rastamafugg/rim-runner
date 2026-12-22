"""Regenerate the ROM lookup, cockpit bitmap, and convex mesh data."""

from itertools import combinations
import json
from math import cos, gcd, pi, sin
from pathlib import Path
from random import Random

TOOLS = Path(__file__).resolve().parent
SRC = TOOLS.parent / "src"
Q14_ONE = 1 << 14
NEAR_Z = 12
SHIPS = json.loads((TOOLS / "ships.json").read_text(encoding="utf-8"))
COBRA_VERTICES = [tuple(vertex) for vertex in SHIPS["cobra"]["vertices"]]
VIPER_VERTICES = [tuple(vertex) for vertex in SHIPS["viper"]["vertices"]]
ROM_MESH_ORDER = ("cobra", "coriolis", "viper")
ARENA = (
    ("cobra", (-6, 0, 74), (-18, 24, -10), "HOSTILE", 2, 23),
    ("station", (-60, 20, 108), (29, -32, 13), "STATION", 0, 0),
    ("viper", (31, 12, 89), (-9, -24, 18), "HOSTILE", 2, 37),
)
VERT_SIZE = 11


def records(rows, directive="FCB"):
    return "".join(
        "        " + directive + " " + ",".join(map(str, row)) + "\n"
        for row in rows
    )


def subtract(a, b):
    return tuple(x - y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    u, v, w = b
    return (y * w - z * v, z * u - x * w, x * v - y * u)


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def mesh_records(label, vertices):
    if not 4 <= len(vertices) <= 16:
        raise ValueError(f"{label}: expected 4–16 vertices")
    if any(len(v) != 3 or any(type(n) is not int or not -30 <= n <= 30 for n in v)
           for v in vertices):
        raise ValueError(f"{label}: coordinates must be integers in [-30, 30]")
    vertices = [tuple(vertex) for vertex in vertices]
    if len(set(vertices)) != len(vertices):
        raise ValueError(f"{label}: duplicate vertices")
    if any(dot(v, v) > 32**2 for v in vertices):
        raise ValueError(f"{label}: radius exceeds 32")

    planes = set()
    for a, b, c in combinations(vertices, 3):
        normal = cross(subtract(b, a), subtract(c, a))
        divisor = gcd(*normal)
        if not divisor:
            continue
        normal = tuple(n // divisor for n in normal)
        distance = dot(normal, a)
        offsets = [dot(normal, vertex) - distance for vertex in vertices]
        if max(offsets) <= 0 and min(offsets) < 0:
            planes.add((*normal, distance))
        elif min(offsets) >= 0 and max(offsets) > 0:
            planes.add((*(-n for n in normal), -distance))

    planes = sorted(planes)
    if not 4 <= len(planes) <= 16:
        raise ValueError(f"{label}: expected 4–16 supporting faces, found {len(planes)}")
    if any(not -127 <= n <= 127 for *normal, _ in planes for n in normal):
        raise ValueError(f"{label}: exact face normal exceeds signed 8-bit range")
    if any(not -32768 <= plane[3] <= 32767 for plane in planes):
        raise ValueError(f"{label}: plane distance exceeds signed 16-bit range")

    # Every listed point must be a corner, rather than lying inside a face,
    # edge, or the volume. At a corner the incident normals span three axes.
    for vertex in vertices:
        normals = [p[:3] for p in planes if dot(p[:3], vertex) == p[3]]
        if not any(dot(cross(a, b), c) for a, b, c in combinations(normals, 3)):
            raise ValueError(f"{label}: {vertex} is not a hull corner")

    edges = []
    for i, j in combinations(range(len(vertices)), 2):
        incident = [
            face for face, (*normal, distance) in enumerate(planes)
            if dot(normal, vertices[i]) == dot(normal, vertices[j]) == distance
        ]
        if len(incident) == 2:
            edges.append((i * VERT_SIZE, j * VERT_SIZE, *incident))

    if len(vertices) - len(edges) + len(planes) != 2:
        raise ValueError(f"{label}: V - E + F must equal 2")
    return vertices, planes, edges


def mesh(label, vertices):
    vertices, planes, edges = mesh_records(label, vertices)
    plane_text = "".join(
        records([normal]) + records([(distance,)], "FDB")
        for *normal, distance in planes
    )
    return (
        f"{label}:\n"
        + records([(len(vertices), len(planes), len(edges))])
        + records(vertices) + plane_text + records(edges)
    )


def rotation_matrix(pitch, yaw, roll):
    a, b, c = (angle * pi / 180 for angle in (pitch, yaw, roll))
    cx, cy, cz = cos(a), cos(b), cos(c)
    sx, sy, sz = sin(a), sin(b), sin(c)
    # Rz * Ry * Rx, row-major.
    return [
        (cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx),
        (sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx),
        (-sy, cy * sx, cy * cx),
    ]


def matrix(pitch, yaw, roll):
    return [
        [round(value * Q14_ONE) for value in row]
        for row in rotation_matrix(pitch, yaw, roll)
    ]


def make_models(meshes):
    stars = Random(6809)
    # Alternate depths to seed the first view; the remaining points fill
    # the rest of the wraparound volume for maneuvers away from spawn.
    star_positions = [
        (stars.randrange(-z, z), stars.randrange(-z * 2 // 3, z * 2 // 3), z)
        for z in (27, 42, 53, 62, 73, 81, 89, 96, 104, 115, 124, 68, 84, 102)
    ]
    star_positions.extend(
        tuple(stars.randrange(-128, 128) for _ in range(3)) for _ in range(6)
    )
    data = (
        "; Generated by tools/gen_assets.py. See the architecture for the format.\n"
        "star_world:\n" + records(star_positions)
        + "initial_objects:\n"
    )
    for name, position, angles, flags, hp, cooldown in ARENA:
        data += records([(f"{name}_mesh",)], "FDB")
        data += records(matrix(*angles), "FDB")
        data += records([tuple(axis * 256 for axis in position), (0, 0, 0)], "FDB")
        data += records([(flags, hp, cooldown, 0, 0)])
    data += "initial_objects_end:\n\n"
    data += "\n".join(meshes[ship_id] for ship_id in ROM_MESH_ORDER)
    (SRC / "models.asm").write_text(data, encoding="ascii")


def update_editor_catalog():
    editor = TOOLS / "ship_editor.html"
    source = editor.read_text(encoding="utf-8")
    opening = '<script id="starter-catalog" type="application/json">\n'
    head, marker, tail = source.partition(opening)
    _, closing, rest = tail.partition("\n</script>")
    if not marker or not closing:
        raise ValueError("ship_editor.html: missing embedded starter catalog")
    entries = [
        "  " + json.dumps(ship_id) + ": " + json.dumps(ship, ensure_ascii=True)
        for ship_id, ship in SHIPS.items()
    ]
    catalog = ("{\n" + ",\n".join(entries) + "\n}").replace("<", "\\u003c")
    updated = head + marker + catalog + closing + rest
    if updated != source:
        editor.write_text(updated, encoding="utf-8")


FONT = {
    "A": ("010", "101", "111", "101", "101"),
    "C": ("111", "100", "100", "100", "111"),
    "D": ("110", "101", "101", "101", "110"),
    "E": ("111", "100", "110", "100", "111"),
    "F": ("111", "100", "110", "100", "100"),
    "I": ("111", "010", "010", "010", "111"),
    "L": ("100", "100", "100", "100", "111"),
    "M": ("101", "111", "111", "101", "101"),
    "N": ("101", "111", "111", "111", "101"),
    "O": ("111", "101", "101", "101", "111"),
    "P": ("110", "101", "110", "100", "100"),
    "R": ("110", "101", "110", "101", "101"),
    "S": ("111", "100", "111", "001", "111"),
    "T": ("111", "010", "010", "010", "010"),
    "U": ("101", "101", "101", "101", "111"),
    "V": ("101", "101", "101", "101", "010"),
    "W": ("101", "101", "111", "111", "101"),
    "/": ("001", "001", "010", "100", "100"),
    "-": ("000", "000", "111", "000", "000"),
    " ": ("000",) * 5,
}


def cockpit_bitmap():
    bitmap = [[0] * 32 for _ in range(48)]

    def pixel(x, y):
        bitmap[y - 144][x // 8] |= 0x80 >> (x % 8)

    def line(x, y, x2, y2):
        steps = max(abs(x2 - x), abs(y2 - y), 1)
        for step in range(steps + 1):
            pixel(round(x + (x2 - x) * step / steps),
                  round(y + (y2 - y) * step / steps))

    def rect(x, y, x2, y2):
        line(x, y, x2, y)
        line(x, y2, x2, y2)
        line(x, y, x, y2)
        line(x2, y, x2, y2)

    def label(x, y, text):
        for letter in text:
            for row, pattern in enumerate(FONT[letter]):
                for column, bit in enumerate(pattern):
                    if bit == "1":
                        pixel(x + column, y + row)
            x += 4

    line(0, 144, 255, 144)
    line(0, 146, 255, 146)
    rect(3, 149, 78, 187)
    rect(177, 149, 252, 187)
    line(4, 190, 251, 190)
    label(7, 153, "VEL")
    label(7, 172, "P/R")
    label(181, 153, "LASER")
    label(181, 166, "FWD")
    label(181, 176, "AFT")
    label(115, 183, "SCANNER")
    rect(28, 153, 70, 159)
    rect(210, 153, 245, 159)
    rect(210, 166, 245, 172)
    rect(210, 176, 245, 182)
    for x in range(32, 70, 6):
        pixel(x, 160)
    line(43, 169, 43, 181)
    line(58, 169, 58, 181)
    line(39, 175, 47, 175)
    line(54, 175, 62, 175)
    ellipse = [
        (round(128 + 42 * cos(i * pi / 48)),
         round(169 + 11 * sin(i * pi / 48)))
        for i in range(97)
    ]
    for (x, y), (x2, y2) in zip(ellipse, ellipse[1:]):
        line(x, y, x2, y2)
    for x in range(92, 165, 4):
        pixel(x, 169)
    for y in range(160, 179, 3):
        pixel(128, y)
    line(126, 170, 128, 166)
    line(128, 166, 130, 170)
    line(126, 170, 130, 170)
    return [row[i:i + 16] for row in bitmap for i in (0, 16)]


def reciprocal_table():
    return [
        0 if z < NEAR_Z else (100 * 4096 + z // 2) // z
        for z in range(256)
    ]


def make_tables():
    reciprocal = reciprocal_table()
    data = (
        "; Generated by tools/gen_assets.py.\n"
        "identity_matrix:\n" + records(matrix(0, 0, 0), "FDB")
        + "pixel_masks:\n" + records([[0x80 >> i for i in range(8)]])
        + "left_masks:\n" + records([[0xFF >> i for i in range(8)]])
        + "right_masks:\n" + records([[0xFF ^ (0x7F >> i) for i in range(8)]])
        + "reciprocal_z:\n"
        + records([reciprocal[i:i + 8] for i in range(0, 256, 8)], "FDB")
        + "cockpit_bitmap:\n" + records(cockpit_bitmap())
        + "cockpit_bitmap_end:\n"
    )
    (SRC / "tables.asm").write_text(data, encoding="ascii")


if __name__ == "__main__":
    meshes = {ship_id: mesh(ship["label"], ship["vertices"]) for ship_id, ship in SHIPS.items()}
    make_models(meshes)
    make_tables()
    update_editor_catalog()
    print(f"Validated {len(meshes)} hulls; generated Phase 2 assets and embedded the editor catalog.")
