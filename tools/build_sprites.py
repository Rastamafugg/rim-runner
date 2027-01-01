"""Rasterize the core hull silhouettes as MSB-first CoCo bitmap rows."""

import json
from math import cos, pi, sin, sqrt
from pathlib import Path


HULLS = ("cobra", "adder", "krait", "python", "viper", "sidewinder", "shuttle", "coriolis")
FACINGS = 16


def cross(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def convex_outline(points):
    ordered = sorted(set(points))

    def half(sequence):
        result = []
        for point in sequence:
            while len(result) >= 2 and cross(*result[-2:], point) <= 1e-9:
                result.pop()
            result.append(point)
        return result[:-1]

    return half(ordered) + half(reversed(ordered))


def facing(vertices, index):
    yaw = (index & 7) * pi / 4
    pitch = pi / 6 if index & 8 else 0
    for x, y, z in vertices:
        depth = z * cos(yaw) + x * sin(yaw)
        yield x * cos(yaw) - z * sin(yaw), -y * cos(pitch) + depth * sin(pitch)


def rasterize(outline, size, diameter):
    center = (size - 1) / 2
    scale = (size - 1) / diameter
    polygon = [(center + x * scale, center + y * scale) for x, y in outline]
    edges = list(zip(polygon, polygon[1:] + polygon[:1]))
    result = bytearray()
    for y in range(size):
        row = 0
        for x in range(size):
            # A small coverage sample keeps narrow level facings visible.
            covered = any(
                all(cross(a, b, (x + dx, y + dy)) >= -1e-9 for a, b in edges)
                for dx in (-0.25, 0, 0.25) for dy in (-0.25, 0, 0.25)
            )
            row = (row << 1) | covered
        result.extend(row.to_bytes(size // 8, "big"))
    if not any(result):
        raise ValueError("Empty hull silhouette")
    return result


def build_sprites():
    ships = json.loads(Path(__file__).with_name("ships.json").read_text(encoding="utf-8"))
    sheets = bytearray()
    radii = bytearray()
    hull_info = []
    for name in HULLS:
        ship = ships[name]
        vertices = ship["vertices"]
        outlines = [convex_outline(facing(vertices, i)) for i in range(FACINGS)]
        diameter = 2 * max(abs(axis) for outline in outlines for point in outline for axis in point)
        for outline in outlines:
            # The radius of a disk with the same area measures the visible
            # silhouette without inflating edge-on profiles to hull width.
            area = sum(a[0] * b[1] - a[1] * b[0]
                       for a, b in zip(outline, outline[1:] + outline[:1])) / 2
            radii.append(max(1, round(sqrt(area / pi))))
            for size in (8, 16):
                sheets.extend(rasterize(outline, size, diameter))
        hull_info.append((list(ships).index(name), ship["runtime"]["target_radius"]))
    return bytes(sheets), bytes(radii), hull_info
