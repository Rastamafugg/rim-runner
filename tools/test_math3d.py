"""Check fixed-point rotation and projection against Euclidean geometry."""

from itertools import combinations, product, takewhile
from math import atan2, cos, floor, sin, sqrt
from struct import unpack_from
import re
import unittest

from build_disk import mesh_pack, starter_save
from gen_assets import (
    ARENA, COBRA_VERTICES, NEAR_Z, Q14_ONE, SRC, VERT_SIZE, VIPER_VERTICES,
    cross, dot, matrix, reciprocal_table, rotation_matrix, subtract,
    SHIPS, hull_descriptor, quarter_sine,
)

CONSTANTS = {
    name: int(value)
    for name, value in re.findall(
        r"(?m)^(\w+)\s+EQU\s+(-?\d+)\b", (SRC / "equates.asm").read_text()
    )
}


SHEARS = {
    name: (int(shift), int(correction), int(bias))
    for name, shift, correction, bias in re.findall(
        r"(?m)^\s+fighter_rotate (\w+),(\d+),(\d+),(\d+)$",
        (SRC / "combat.asm").read_text(),
    )
}

TURN_RATES = [(round(sqrt(Q14_ONE**2 - (128*rate)**2)), 128*rate)
              for rate in range(9)]


def round_q14(numerator):
    return (numerator + (Q14_ONE >> 1)) >> 14


def rotate_rows(rows, first, second, cosine, sine):
    a, b = rows[first], rows[second]
    rows[first] = [round_q14(x * cosine - y * sine) for x, y in zip(a, b)]
    rows[second] = [round_q14(x * sine + y * cosine) for x, y in zip(a, b)]


def rotate_shear(rows, first, second, name, sign):
    shift, correction, bias = SHEARS[name]
    a, b = rows[first], rows[second]
    for i, (x, y) in enumerate(zip(a, b)):
        x -= sign * ((y + bias) >> shift)
        middle = (x + bias // 2) >> (shift - 1)
        if correction:
            correction_shift = 8 + correction
            middle -= (x + (1 << (correction_shift - 1))) >> correction_shift
        y += sign * middle
        a[i] = x - sign * ((y + bias) >> shift)
        b[i] = y


def normalize(row):
    correction = (Q14_ONE - round_q14(dot(row, row))) >> 1
    return [value + round_q14(value * correction) for value in row]


def repair_basis(rows):
    a = normalize(rows[0])
    projection = round_q14(dot(a, rows[1]))
    b = normalize([y - round_q14(x * projection) for x, y in zip(a, rows[1])])
    return [a, b, [round_q14(value) for value in cross(a, b)]]


def repair_roll_basis(rows):
    right, _, forward = rows
    projection = round_q14(dot(forward, right))
    right = normalize([
        r - round_q14(f * projection) for r, f in zip(right, forward)
    ])
    up = [round_q14(value) for value in cross(forward, right)]
    return [right, up, forward]


def compose_model_view(camera_rows, model_rows):
    return [
        [round_q14(dot(camera_row, model_row)) for model_row in model_rows]
        for camera_row in camera_rows
    ]


def project_component(value, reciprocal):
    # Model the 6809 byte products and the carry into the high word.
    value_high, value_low = divmod(value & 0xFFFF, 256)
    recip_high, recip_low = divmod(reciprocal, 256)
    middle = ((value_low * recip_low) >> 8) + value_high * recip_low
    middle += value_low * recip_high
    high = value_high * recip_high + (middle >> 8) + 1
    if value < 0:
        high -= reciprocal
    return high >> 1


def depth_reciprocal(z_q5, table):
    depth = (z_q5 + 16) >> 5
    if not NEAR_Z <= depth <= 255:
        return None
    reciprocal = table[depth]
    offset = z_q5 - 32 * depth
    neighbor = depth + (1 if offset > 0 else -1)
    if offset and NEAR_Z <= neighbor <= 255:
        reciprocal += ((table[neighbor] - reciprocal) * abs(offset) + 16) >> 5
    return reciprocal


def relative_vector_q4(world, ship_q8):
    return [
        ((position * 256 - ship + 15 + 32768) % 65536 - 32768) >> 4
        for position, ship in zip(world, ship_q8)
    ]


def transform_mesh_q5(rows, point):
    return [(dot(row, point) + 256) >> 9 for row in rows]


def read_records(source, label, directive):
    lines = source.split(f"{label}:\n", 1)[1].splitlines()
    return [
        tuple(map(int, line.split()[1].split(",")))
        for line in takewhile(lambda line: line.strip().startswith(directive + " "), lines)
    ]


class Math3DTest(unittest.TestCase):
    def test_orientation_preserves_basis_and_mesh_lengths(self):
        self.assertEqual(CONSTANTS["Q14_ONE"], Q14_ONE)
        camera_cos, camera_sin = CONSTANTS["CAMERA_COS"], CONSTANTS["CAMERA_SIN"]
        self.assertEqual(camera_sin, Q14_ONE // 16)
        self.assertEqual(camera_cos, round(sqrt(Q14_ONE**2 - camera_sin**2)))

        meshes = (
            list(product((-16, 16), repeat=3)),
            [(20 * sign if axis == 0 else 0,
              20 * sign if axis == 1 else 0,
              20 * sign if axis == 2 else 0)
             for axis in range(3) for sign in (-1, 1)],
            COBRA_VERTICES,
            VIPER_VERTICES,
        )
        # Test all vertex pairs, including the mesh edges and internal diagonals.
        segments = []
        for mesh in meshes:
            for a, b in combinations(mesh, 2):
                direction = subtract(a, b)
                segments.append((direction, dot(direction, direction)))

        worst_basis = worst_edge = 0.0
        for initial, repair_slot, rotate, rotations in (
            ((0, 0, 0), "CAMERA_REPAIR", rotate_rows, (
                (1, 2, camera_cos, camera_sin),
                (0, 1, camera_cos, -camera_sin),
                (0, 2, camera_cos, camera_sin),
            )),
            ((-18, 24, -10), "COBRA_REPAIR", rotate_shear, (
                (0, 2, "fighter_turn", 1), (0, 1, "fighter_bank", -1),
            )),
            (ARENA[1][2], "STATION_REPAIR", rotate_rows, (
                (0, 1, *TURN_RATES[CONSTANTS["STATION_ROLL_RATE"]]),
            )),
            ((-9, -24, 18), "VIPER_REPAIR", rotate_shear, (
                (1, 2, "fighter_trim", 1), (0, 1, "fighter_bank", 1),
            )),
        ):
            rows = matrix(*initial)
            for frame in range(1, 301):
                for rotation in rotations:
                    rotate(rows, *rotation)
                if frame & CONSTANTS["REPAIR_MASK"] == CONSTANTS[repair_slot]:
                    repair = repair_roll_basis if repair_slot == "STATION_REPAIR" else repair_basis
                    rows = repair(rows)
                for row in rows:
                    worst_basis = max(worst_basis, abs(sqrt(dot(row, row)) / Q14_ONE - 1))
                for a, b in combinations(rows, 2):
                    worst_basis = max(worst_basis, abs(dot(a, b)) / Q14_ONE**2)
                for direction, length_squared in segments:
                    transformed = [dot(row, direction) for row in rows]
                    scale = sqrt(dot(transformed, transformed) / length_squared) / Q14_ONE
                    worst_edge = max(worst_edge, abs(scale - 1))
        self.assertLess(worst_basis, 0.001)
        self.assertLess(worst_edge, 0.005)
        print(f"300-frame maxima: basis {worst_basis:.4%}, edge length {worst_edge:.4%}")

    def test_projection_at_every_integer_depth(self):
        table = reciprocal_table()
        self.assertEqual(len(table), 256)
        self.assertEqual(table[:NEAR_Z], [0] * NEAR_Z)
        self.assertEqual(max(table), 34133)
        self.assertIsNone(depth_reciprocal(32 * NEAR_Z - 17, table))
        self.assertEqual(depth_reciprocal(32 * NEAR_Z - 16, table), table[NEAR_Z])
        self.assertEqual(depth_reciprocal(32 * 255 + 15, table), table[255])
        self.assertIsNone(depth_reciprocal(32 * 255 + 16, table))
        # Halfway between 12 and 13 the product exceeds signed 16-bit range.
        self.assertEqual(depth_reciprocal(32 * NEAR_Z + 16, table),
                         (table[NEAR_Z] + table[NEAR_Z + 1] + 1) // 2)
        worst_pixel = 0.0
        for depth in range(NEAR_Z, 256):
            for value in range(-8160, 8161):
                actual = project_component(value, table[depth])
                self.assertEqual(actual, (value * table[depth] + 65536) >> 17)
                worst_pixel = max(worst_pixel, abs(actual - 100 * value / (32 * depth)))
        self.assertLessEqual(worst_pixel, 0.54)
        print(f"Integer-depth projector maximum error: {worst_pixel:.4f} px")

    def test_extended_center_projection(self):
        table = reciprocal_table()
        worst_error = 0.0
        for depth_q4 in range(156 * 16, 1020 * 16 + 1):
            for ratio in (-1.27, -0.71, -0.013, 0.013, 0.71, 1.27):
                x_q4 = round(depth_q4 * ratio)
                scale = 1 if depth_q4 >= 256 * 16 else 2
                x, z = x_q4 * scale, depth_q4 * scale
                while z >= 255 * 32:
                    x >>= 1
                    z = (z + 1) >> 1
                reciprocal = depth_reciprocal(z, table)
                self.assertIsNotNone(reciprocal)
                exact = 100 * x_q4 / depth_q4
                worst_error = max(worst_error, abs(x * reciprocal / 131072 - exact))
                self.assertLessEqual(abs(project_component(x, reciprocal) - floor(exact + 0.5)), 1)
        self.assertLess(worst_error, 0.08)
        print(f"Extended center projection through 1020: {worst_error:.4f} px before raster rounding")

    def test_fractional_relative_position_and_sector_wrap(self):
        camera = matrix(0, 90, 0)
        for world, ship_q8, relative, view in (
            ((1, 0, 50), (0x000F, 0xFFFF, 0x0040), (16, 1, 796), (796, 1, -16)),
            ((-128, 127, 0), (0x0001, 0xFEE0, 0x8000),
             (-2048, -2046, -2048), (-2048, -2046, 2048)),
        ):
            self.assertEqual(relative_vector_q4(world, ship_q8), list(relative))
            self.assertEqual([round_q14(dot(row, relative)) for row in camera], list(view))

    def test_station_docking_axis_and_roll(self):
        _, center, angles, *_ = ARENA[1]
        records = read_records((SRC / "models.asm").read_text(), "station_mesh", "FCB")
        corners = records[1 + records[0][0] - 4:1 + records[0][0]]
        self.assertTrue(all(z == 11 for _, _, z in corners))
        rows = matrix(*angles)
        forward = tuple(rows[2])
        approach = tuple(-v for v in center)
        self.assertGreater(dot(forward, approach) / sqrt(dot(forward, forward) * dot(center, center)), 0.99)
        cosine, sine = TURN_RATES[CONSTANTS["STATION_ROLL_RATE"]]
        source = (SRC / "scene.asm").read_text()
        for prefix in ("CAMERA", "STATION_ROLL"):
            source = source.replace(f"{prefix}_COS,{prefix}_SIN",
                                    f'{CONSTANTS[prefix+"_COS"]},{CONSTANTS[prefix+"_SIN"]}')
        self.assertEqual(read_records(source, "turn_rates", "FDB"), TURN_RATES)
        step = -atan2(sine, cosine)  # Local-to-world reverses the row rotation.
        unit_forward = [value / sqrt(dot(forward, forward)) for value in forward]

        # Offset each corner from the center of the local +Z docking face.
        def radii():
            return [[x * r + y * u for r, u in zip(*rows[:2])] for x, y, _ in corners]

        previous = radii()
        worst_step = 0
        for frame in range(1, 181):
            right, up = rows[:2]
            fast = [[r + (((4096-r) >> 7) - u >> 6) for r, u in zip(right, up)],
                    [u + (((4096-u) >> 7) + r >> 6) for r, u in zip(right, up)]]
            rotate_rows(rows, 0, 1, cosine, sine)
            self.assertEqual(rows[:2], fast)
            if frame & CONSTANTS["REPAIR_MASK"] == CONSTANTS["STATION_REPAIR"]:
                rows = repair_roll_basis(rows)
            self.assertEqual(tuple(rows[2]), forward)
            current = radii()
            for before, after in zip(previous, current):
                self.assertLess(abs(dot(after, unit_forward)) / sqrt(dot(after, after)), 0.0005)
                angle = atan2(dot(unit_forward, cross(before, after)), dot(before, after))
                worst_step = max(worst_step, abs(angle - step))
            previous = current
        self.assertLess(worst_step, 0.0002)

    def test_fighter_rendered_nose_matches_velocity(self):
        camera = matrix(16, -34, 21)
        for ship_id, angles in (("cobra", ARENA[0][2]), ("krait", ARENA[0][2]),
                                ("viper", ARENA[2][2])):
            with self.subTest(ship=ship_id):
                ship = SHIPS[ship_id]
                rows = matrix(*angles)
                for axis in (0, 2):
                    rows[axis] = [-v for v in rows[axis]]
                for frame in range(1, 181):
                    rotate_shear(rows, frame % 2, 2, "fighter_trim", 1)
                    if frame % 2 == 0:
                        rotate_shear(rows, 0, 1, "fighter_bank", -1)
                    if frame & 7 == 0:
                        rows = repair_basis(rows)
                    combined = compose_model_view(camera, rows)
                    rendered_nose = [row[2] for row in combined]
                    # The 6809 drops the low product byte, rounds and shifts by three.
                    velocity = [((axis * ship["speed"] >> 8) + 4) >> 3 for axis in rows[2]]
                    camera_velocity = [round_q14(dot(row, velocity)) for row in camera]
                    cosine = dot(rendered_nose, camera_velocity) / sqrt(
                        dot(rendered_nose, rendered_nose) * dot(camera_velocity, camera_velocity)
                    )
                    self.assertGreater(cosine, 0.999)

    def test_rotating_vertices_at_spawn(self):
        models = (SRC / "models.asm").read_text()
        camera = matrix(0, 0, 0)
        table = reciprocal_table()

        for (mesh, center, angles, *_), (name, axes, rate, sign) in zip(ARENA, (
            ("Cobra", (0, 2), "fighter_turn", 1),
            ("Coriolis", (0, 1), None, 1),
            ("Viper", (1, 2), "fighter_trim", 1),
        )):
            records = read_records(models, mesh + "_mesh", "FCB")
            vertices = records[1:1 + records[0][0]]
            rows = matrix(*angles)
            exact_rows = rotation_matrix(*angles)
            if mesh != "station":
                for axis in (0, 2):
                    rows[axis] = [-v for v in rows[axis]]
                    exact_rows[axis] = [-v for v in exact_rows[axis]]
            cosine, sine = TURN_RATES[CONSTANTS["STATION_ROLL_RATE"]]
            step = (2 * atan2(sign, 1 << SHEARS[rate][0])
                    if rate else atan2(sine, cosine))
            relative = relative_vector_q4(center, (0, 0, 0))
            center_q4 = [round_q14(dot(row, relative)) for row in camera]
            previous_errors = {}
            worst_raw = worst_pixel = worst_step = 0.0
            worst_rounded = 0

            # Hold the camera at spawn to isolate the models' own rotations.
            for frame in range(1, 181):
                if rate:
                    rotate_shear(rows, *axes, rate, sign)
                else:
                    rotate_rows(rows, *axes, cosine, sine)
                if frame & CONSTANTS["REPAIR_MASK"] == CONSTANTS[f"{mesh.upper()}_REPAIR"]:
                    rows = repair_roll_basis(rows) if mesh == "station" else repair_basis(rows)
                a, b = (exact_rows[i] for i in axes)
                exact_rows[axes[0]] = [
                    x * cos(step) - y * sin(step) for x, y in zip(a, b)
                ]
                exact_rows[axes[1]] = [
                    x * sin(step) + y * cos(step) for x, y in zip(a, b)
                ]
                combined = compose_model_view(camera, rows)
                for vertex in vertices:
                    x, y, z = [a + b for a, b in zip(
                        (2 * value for value in center_q4), transform_mesh_q5(combined, vertex)
                    )]
                    fx, fy, fz = [c + dot(column, vertex)
                                  for c, column in zip(center, zip(*exact_rows))]
                    reciprocal = depth_reciprocal(z, table)
                    self.assertIsNotNone(reciprocal)
                    for axis, (value, exact) in enumerate(((x, 100 * fx / fz), (y, 100 * fy / fz))):
                        pixel = project_component(value, reciprocal)
                        raw_error = value * reciprocal / 131072 - exact
                        key = (vertex, axis)
                        worst_raw = max(worst_raw, abs(raw_error))
                        worst_pixel = max(worst_pixel, abs(pixel - exact))
                        worst_rounded = max(worst_rounded, abs(pixel - floor(exact + 0.5)))
                        if key in previous_errors:
                            worst_step = max(worst_step, abs(raw_error - previous_errors[key]))
                        previous_errors[key] = raw_error

            with self.subTest(mesh=name):
                self.assertLess(worst_raw, 0.08)
                self.assertLessEqual(worst_rounded, 1)
            print(
                f"{name}, 180 frames: max error {worst_raw:.4f} px before raster rounding, "
                f"{worst_pixel:.4f} px at integer pixels, "
                f"{worst_rounded} px vs rounded reference, "
                f"{worst_step:.4f} px max frame-to-frame change in subpixel error"
            )

    def test_runtime_hull_descriptors(self):
        pack = mesh_pack()
        self.assertEqual(unpack_from(">4sBBH", pack), (b"RRM3", 11, 0, len(pack)))
        for hull_id, (ship_id, ship) in enumerate(SHIPS.items()):
            index, reserved, offset, length = unpack_from(">BBHH", pack, 8 + hull_id * 6)
            self.assertEqual((index, reserved), (hull_id, 0))
            vertices, faces, edges = pack[offset:offset+3]
            start = offset + 3 + vertices * 3 + faces * 5 + edges * 4
            detail_count = pack[start]
            self.assertGreater(detail_count, 0)
            for edge in range(detail_count):
                a, b, face = unpack_from(">BBB", pack, start + 1 + 3 * edge)
                self.assertEqual((a % 11, b % 11), (0, 0))
                self.assertLess(max(a, b), vertices * 11)
                self.assertTrue(face < faces or face == 255)
            start += 1 + 3 * detail_count
            self.assertEqual(offset + length - start, 10)
            gun_x, gun_y, gun_z, radius, speed, turn, hp, bounty, flags = unpack_from(">bbbBBBBHB", pack, start)
            runtime = ship["runtime"]
            self.assertEqual((gun_x, gun_y, gun_z), tuple(runtime["gun"]))
            self.assertEqual((radius, speed, turn, hp, bounty),
                             (runtime["target_radius"], ship["speed"], ship["turn"],
                              runtime["base_hp"], runtime["bounty"]))
            self.assertEqual(flags & 7, runtime["missiles"])
            self.assertEqual(bool(flags & 8), runtime["scoopable"])
            if ship_id in ("cobra", "coriolis", "viper"):
                models = (SRC / "models.asm").read_text()
                label = ship["label"] + "_hull"
                self.assertEqual(bytes(read_records(models, label, "FCB")[0]),
                                 hull_descriptor(ship))

    def test_compound_pack(self):
        legacy, extended = mesh_pack(), mesh_pack(extended=True)
        self.assertEqual(unpack_from(">4sBBH", extended), (b"RRM3", 14, 0, len(extended)))
        for hull_id in range(14):
            row = 8 + 6 * hull_id
            mesh_id, count, start, length = unpack_from(">BBHH", extended, row)
            self.assertEqual(hull_id, mesh_id)
            if hull_id < 11:
                old_start, old_length = unpack_from(">HH", legacy, row + 2)
                self.assertEqual(count, 1)
                self.assertEqual(extended[start:start+length], legacy[old_start:old_start+old_length])
                continue
            self.assertGreater(count, 1)
            self.assertEqual(sum(extended[start + i * 6 + 3] != 0 for i in range(count)),
                             int(hull_id in (11, 12)))
            next_geometry = count * 6
            for i in range(count):
                offset, = unpack_from(">H", extended, start + 6 * i + 4)
                self.assertEqual(offset, next_geometry)
                v, f, e = extended[start + offset:start + offset + 3]
                detail_offset = offset + 3 + 3*v + 5*f + 4*e
                next_geometry = detail_offset + 1 + 3*extended[start + detail_offset]
            self.assertEqual(next_geometry, length - 14)
            self.assertEqual(extended[start + length - 4] & 0x0C, (8, 12, 4)[hull_id - 11])

    def test_orbit_determinism_and_clock_layout(self):
        source = (SRC / "celestials.asm").read_text()
        config = re.findall(r"(?m)^ +FCB +([0-9].*)\n +FDB +([0-9-].*)\n +FCB +(BODY_\w+)", source)
        rows = [(tuple(int(n.replace("$", "0x"), 0) for n in fields.split(",")),
                 tuple(map(int, anchor.split(","))), kind) for fields, anchor, kind in config]
        table = quarter_sine()
        self.assertEqual(len(table), 64)

        def wave(phase):
            index = phase & 63 if phase & 64 == 0 else 63 - (phase & 63)
            return table[index] * (-1 if phase & 128 else 1)

        def place(day, minute, system):
            placed = []
            for (epoch, rate, amplitude_x, amplitude_z, parent), (x, y, z, radius), kind in rows:
                phase = ((180 * day + minute // 8) * rate + 17 * system + epoch) & 255
                origin = (0, 0, 0) if parent == 255 else placed[parent][:3]
                placed.append((origin[0] + x*256 + 4*amplitude_x*wave(phase),
                               origin[1] + y*256,
                               origin[2] + z*256 + 4*amplitude_z*wave(phase+64),
                               radius, kind))
            return placed

        for day, minute, system in [(0, 0, 0), (65535, 1439, 63), (33, 480, 3)]:
            placed = place(day, minute, system)
            self.assertEqual(placed, place(day, minute, system))
            self.assertEqual(tuple(placed[0][i] + placed[1][i] for i in range(3)),
                             tuple(2 * coord * 256 for coord in (850, 480, 1488)))
            self.assertTrue(all(-2**23 <= axis < 2**23 for body in placed for axis in body[:3]))
            self.assertNotEqual(placed, place(day, minute, (system + 1) & 63))
        self.assertEqual(place(0, 0, 0)[0], (282624, 122880, 379904, 112, "BODY_SUN"))
        self.assertNotEqual(place(0, 1439, 0), place(1, 0, 0))
        save = starter_save(0x1234, 1439)
        self.assertEqual(unpack_from(">HH", save, 35), (0x1234, 1439))
        self.assertEqual(unpack_from(">H", save, 254)[0], sum(save[:254]) & 0xFFFF)
        with self.assertRaises(ValueError):
            starter_save(0, 1440)

    def test_viper_convex_mesh_and_edge_offsets(self):
        source = (SRC / "models.asm").read_text().split("viper_mesh:\n")[1].split("viper_mesh_hull:")[0]
        records = [tuple(map(int, line.split()[1].split(",")))
                   for line in source.splitlines() if line.strip()]
        vertex_count, face_count, edge_count = records[0]
        vertices = records[1:1 + vertex_count]
        first_edge = 1 + vertex_count + 2 * face_count
        planes = list(zip(records[1 + vertex_count:first_edge:2],
                          records[2 + vertex_count:first_edge:2]))
        edges = records[first_edge:first_edge + edge_count]
        hull_count = edge_count - face_count + 2
        hull_vertices = vertices[:hull_count]
        detail_count, = records[first_edge + edge_count]
        details = records[first_edge + edge_count + 1:]
        self.assertEqual(hull_vertices, VIPER_VERTICES)
        self.assertEqual(VERT_SIZE, CONSTANTS["VERT_SIZE"])
        self.assertLessEqual(vertex_count, CONSTANTS["MAX_VERTICES"])
        self.assertEqual(detail_count, len(details))
        self.assertTrue(any(face == 255 for _, _, face in details))
        self.assertEqual(len(edges), edge_count)
        for normal, (distance,) in planes:
            offsets = [dot(normal, point) - distance for point in hull_vertices]
            self.assertLess(min(offsets), 0)
            self.assertEqual(max(offsets), 0)
            self.assertGreaterEqual(offsets.count(0), 3)
        for start, end, face_a, face_b in edges:
            self.assertEqual((start % VERT_SIZE, end % VERT_SIZE), (0, 0))
            a, b = vertices[start // VERT_SIZE], vertices[end // VERT_SIZE]
            for face in (face_a, face_b):
                normal, (distance,) = planes[face]
                self.assertEqual(dot(normal, a), distance)
                self.assertEqual(dot(normal, b), distance)
        print(f"Viper hull: {hull_count} corners, {edge_count} hull edges, {face_count} faces, {detail_count} detail edges")


if __name__ == "__main__":
    unittest.main()
