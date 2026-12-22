"""Check fixed-point rotation and projection against Euclidean geometry."""

from itertools import combinations, product, takewhile
from math import atan2, cos, floor, sin, sqrt
import re
import unittest

from gen_assets import (
    ARENA, COBRA_VERTICES, NEAR_Z, Q14_ONE, SRC, VERT_SIZE, VIPER_VERTICES,
    cross, dot, matrix, reciprocal_table, rotation_matrix, subtract,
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
            ((29, -32, 13), "STATION_REPAIR", rotate_shear, (
                (0, 1, "fighter_trim", -1),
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
                    rows = repair_basis(rows)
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
        table_source = (SRC / "tables.asm").read_text().split("cockpit_bitmap:", 1)[0]
        self.assertEqual(
            table,
            [value for row in read_records(table_source, "reciprocal_z", "FDB")
             for value in row],
        )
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

    def test_fractional_relative_position_and_sector_wrap(self):
        camera = matrix(0, 90, 0)
        for world, ship_q8, relative, view in (
            ((1, 0, 50), (0x000F, 0xFFFF, 0x0040), (16, 1, 796), (796, 1, -16)),
            ((-128, 127, 0), (0x0001, 0xFEE0, 0x8000),
             (-2048, -2046, -2048), (-2048, -2046, 2048)),
        ):
            self.assertEqual(relative_vector_q4(world, ship_q8), list(relative))
            self.assertEqual([round_q14(dot(row, relative)) for row in camera], list(view))

    def test_rotating_vertices_at_spawn(self):
        models = (SRC / "models.asm").read_text()
        camera = matrix(0, 0, 0)
        table = reciprocal_table()

        for (mesh, center, angles, *_), (name, axes, rate, sign) in zip(ARENA, (
            ("Cobra", (0, 2), "fighter_turn", 1),
            ("Coriolis", (0, 1), "fighter_trim", -1),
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
            step = 2 * atan2(sign, 1 << SHEARS[rate][0])
            relative = relative_vector_q4(center, (0, 0, 0))
            center_q4 = [round_q14(dot(row, relative)) for row in camera]
            previous_errors = {}
            worst_raw = worst_pixel = worst_step = 0.0
            worst_rounded = 0

            # Hold the camera at spawn to isolate the models' own rotations.
            for frame in range(1, 181):
                rotate_shear(rows, *axes, rate, sign)
                if frame & CONSTANTS["REPAIR_MASK"] == CONSTANTS[f"{mesh.upper()}_REPAIR"]:
                    rows = repair_basis(rows)
                a, b = (exact_rows[i] for i in axes)
                exact_rows[axes[0]] = [
                    x * cos(step) - y * sin(step) for x, y in zip(a, b)
                ]
                exact_rows[axes[1]] = [
                    x * sin(step) + y * cos(step) for x, y in zip(a, b)
                ]
                combined = [
                    [round_q14(dot(row, column)) for column in zip(*rows)]
                    for row in camera
                ]
                for vertex in vertices:
                    x, y, z = [a + b for a, b in zip(
                        (2 * value for value in center_q4), transform_mesh_q5(combined, vertex)
                    )]
                    fx, fy, fz = [c + dot(row, vertex) for c, row in zip(center, exact_rows)]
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

    def test_viper_convex_mesh_and_edge_offsets(self):
        source = (SRC / "models.asm").read_text().split("viper_mesh:\n")[1]
        records = [tuple(map(int, line.split()[1].split(",")))
                   for line in source.splitlines() if line.strip()]
        vertex_count, face_count, edge_count = records[0]
        vertices = records[1:1 + vertex_count]
        first_edge = 1 + vertex_count + 2 * face_count
        planes = list(zip(records[1 + vertex_count:first_edge:2],
                          records[2 + vertex_count:first_edge:2]))
        edges = records[first_edge:]
        self.assertEqual(vertices, VIPER_VERTICES)
        self.assertEqual(VERT_SIZE, CONSTANTS["VERT_SIZE"])
        self.assertIn(vertex_count, range(6, 9))
        self.assertEqual(vertex_count - edge_count + face_count, 2)
        self.assertEqual(len(edges), edge_count)
        for normal, (distance,) in planes:
            offsets = [dot(normal, point) - distance for point in vertices]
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
        print(f"Viper hull: {vertex_count} vertices, {edge_count} edges, {face_count} faces")


if __name__ == "__main__":
    unittest.main()
