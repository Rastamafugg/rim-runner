#!/usr/bin/env node
"use strict";

const assert = require("node:assert/strict");
const {execFileSync} = require("node:child_process");
const {mkdtempSync, readFileSync, rmSync, writeFileSync} = require("node:fs");
const {tmpdir} = require("node:os");
const {join} = require("node:path");
const vm = require("node:vm");

const html = readFileSync(join(__dirname, "fleet_flythrough.html"), "utf8");
const embedded = html.match(/<script id="geometry" type="application\/json">([^]*?)<\/script>/)[1];
const script = html.match(/<script>\s*([^]*?)<\/script>/)[1];
const temp = mkdtempSync(join(tmpdir(), "fleet-verify-"));
try {
  const file = join(temp, "player.js");
  writeFileSync(file, script);
  execFileSync(process.execPath, ["--check", file], {stdio: "inherit"});
} finally {
  rmSync(temp, {recursive: true});
}

const api = vm.runInNewContext(script + `
  ({geometry, capital, sceneAt, cameraAt, partFrame, local, axes, dot, cross,
    sub, length, rotateZ, stationAngle, render, sceneLayers, rasterBits, dockTime})
`, {
  document: {getElementById: () => ({textContent: embedded})},
});
const {geometry, capital, sceneAt, cameraAt, partFrame, local, axes, dot, cross,
  sub, length, rotateZ, stationAngle, render, sceneLayers, rasterBits, dockTime} = api;

const ids = [
  "cobra", "omega_destroyer", "atlas_carrier", "leonov_cruiser",
  "tanker_tender", "convoy_barge", "shuttle", "starfury_mk1", "viper", "coriolis", "oneill_station",
];
const stationIds = ["coriolis", "oneill_station"];
const modes = ["director", "chase", "cockpit", "overview"];
const samplesPerSecond = 60;
const epsilon = 1e-7;

function finite(values) {
  assert(values.flat(Infinity).every(Number.isFinite), "non-finite transform or projection");
}
function checkBasis(basis) {
  finite(basis);
  for (const [i, axis] of basis.entries()) {
    for (const [j, other] of basis.entries()) {
      assert(Math.abs(dot(axis, other) - Number(i === j)) < epsilon, "invalid orientation");
    }
  }
}

function verifyMeshes() {
  let parts = 0;
  for (const id of ids) {
    assert(geometry[id]?.parts.length, "missing model " + id);
    for (const part of geometry[id].parts) {
      const {vertices, hullCount, planes, edges, details, label} = part;
      assert.equal(hullCount - edges.length + planes.length, 2, label);
      assert(planes.length >= 4 && edges.length >= 6, label);
      finite([vertices, planes, edges, details, part.offset, part.spin]);
      const hull = vertices.slice(0, hullCount);
      planes.forEach(([x, y, z, d], face) => {
        const n = [x, y, z];
        assert(length(n) > 0, label);
        assert(hull.every(v => dot(n, v) <= d), label + " non-supporting face");
        assert(hull.filter(v => dot(n, v) === d).length >= 3, label + " degenerate face");
        assert(edges.filter(edge => edge.slice(2).includes(face)).length >= 3, label);
      });
      for (const [a, b, left, right] of edges) {
        assert(a >= 0 && b < hullCount && a < b && left < right, label);
        for (const face of [left, right]) {
          const [x, y, z, d] = planes[face];
          assert([a, b].every(i => dot([x, y, z], hull[i]) === d), label + " invalid edge");
        }
      }
      for (const [a, b, face] of details) {
        assert(vertices[a] && vertices[b] && a !== b && (face === 255 || planes[face]), label);
      }
      parts++;
    }
  }
  return parts;
}

function worldMesh(object, part, index, t) {
  const frame = partFrame(object, part, index, t);
  const points = part.vertices.slice(0, part.hullCount).map(v => local(frame, v));
  const radius = Math.max(...part.vertices.slice(0, part.hullCount).map(length)) * frame.scale;
  const normals = part.planes.map(([x, y, z]) => axes(frame.b, [x, y, z]));
  const edges = part.edges.map(([a, b]) => sub(points[a], points[b]));
  return {frame, points, radius, normals, edges};
}

// A separating axis is either a hull face normal or the cross product of
// two hull edges. The broad-phase sphere clearance is a lower bound.
function separatingGap(a, b) {
  const sphereGap = length(sub(a.frame.p, b.frame.p)) - a.radius - b.radius;
  if (sphereGap > 50) return sphereGap;
  const axes = [...a.normals, ...b.normals, ...a.edges.flatMap(u => b.edges.map(v => cross(u, v)))];
  let best = -Infinity;
  for (const n of axes) {
    const magnitude = length(n);
    if (magnitude < epsilon) continue;
    const aa = a.points.map(p => dot(n, p)), bb = b.points.map(p => dot(n, p));
    const separation = Math.max(Math.min(...bb) - Math.max(...aa), Math.min(...aa) - Math.max(...bb));
    best = Math.max(best, separation / magnitude);
  }
  return best;
}

function verifyFleetSpacing() {
  const overlaps = (a, b) => a.bounds.every(([lo, hi], i) =>
    lo < b.bounds[i][1] && hi > b.bounds[i][0]);
  for (let i = 0; i <= 45*20; i++) {
    const t = i/20;
    const fleet = sceneAt(t, stationIds[0]).ships.slice(1, -1).map(ship => ({
      id: ship.id,
      hulls: geometry[ship.id].parts.map((part, index) => {
        const mesh = worldMesh(ship, part, index, t);
        mesh.bounds = [0, 1, 2].map(axis => {
          const values = mesh.points.map(point => point[axis]);
          return [Math.min(...values), Math.max(...values)];
        });
        return mesh;
      }),
    }));
    for (const [index, a] of fleet.entries()) {
      for (const b of fleet.slice(index + 1)) {
        const hit = a.hulls.some(u => b.hulls.some(v => overlaps(u, v) && separatingGap(u, v) <= 0));
        assert(!hit, t + " s fleet collision between " + a.id + " and " + b.id);
      }
    }
  }
}

function verifyScene() {
  let samples = 0;
  let minimumClearance = Infinity;
  for (const id of stationIds) {
    let entered = false, fullyInside = false;
    for (let i = 0; i <= 45*samplesPerSecond; i++) {
      const t = i / samplesPerSecond;
      const scene = sceneAt(t, id);
      const {hero, station} = scene;
      assert.equal(scene.ships.length, 16);
      assert.equal(scene.ships.filter(s => s.id === "starfury_mk1").length, 4);
      assert.equal(scene.ships.filter(s => s.id === "viper").length, 3);
      assert.equal(scene.ships.filter(s => s.id === "shuttle").length, 2);
      for (const ship of scene.ships) {
        const {parts} = geometry[ship.id];
        finite([...ship.p, ship.scale]);
        checkBasis(ship.b);
        parts.forEach((part, index) => {
          const frame = partFrame(ship, part, index, t);
          finite(frame.p);
          checkBasis(frame.b);
        });
      }
      for (const mode of modes) {
        const camera = cameraAt(mode, scene);
        finite([...camera.eye, camera.lens]);
        checkBasis(camera.b);
      }
      const player = worldMesh(hero, geometry.cobra.parts[0], 0, t);
      if (id === stationIds[0]) {
        for (const ship of capital) {
          geometry[ship.id].parts.forEach((part, index) => {
            const clearance = separatingGap(player, worldMesh(ship, part, index, t));
            assert(clearance > epsilon, t + " s collision with " + part.label);
            minimumClearance = Math.min(minimumClearance, clearance);
          });
        }
      }
      const {slot, parts} = geometry[id];
      const mouth = partFrame(station, parts[slot.part], slot.part, t);
      if (t >= 42 && t <= 44) {
        assert(1 - Math.abs(dot(mouth.b[1], hero.b[1])) < epsilon, "roll mismatch at " + t);
        const cockpit = cameraAt("cockpit", scene);
        assert(1 - Math.abs(dot(mouth.b[0], cockpit.b[0])) < epsilon, "cockpit slot tilt at " + t);
        assert(Math.abs(dot(mouth.b[1], cameraAt("chase", scene).b[0])) < epsilon, "chase slot tilt at " + t);
      }
      if (t < 42) assert(player.points.every(p => p[2] > 0), "premature docking");
      for (const p of player.points) {
        if (p[2] > 0) continue;
        entered = true;
        const [x, y] = rotateZ(p, -stationAngle(id, t));
        assert(Math.abs(x) < slot.x*station.scale && Math.abs(y) < slot.y*station.scale,
          id + " aperture clearance at " + t);
        assert(p[2] > -148, id + " rear bulkhead clearance");
      }
      if (t === dockTime) fullyInside = player.points.every(p => p[2] < 0);
      samples++;
    }
    assert(entered && fullyInside, id + " docking failed");
    if (id === "oneill_station") {
      const {station} = sceneAt(0, id);
      const frames = geometry[id].parts.map((part, i) => [
        partFrame(station, part, i, 0).b, partFrame(station, part, i, 1).b,
      ]);
      assert.notDeepEqual(...frames[0]);
      assert.notDeepEqual(...frames[1]);
      assert.deepEqual(...frames[2]);
      assert.deepEqual(...frames[4]);
      assert.deepEqual(...frames[5]);
    }
  }
  return {samples, minimumClearance};
}

function verifyRendering() {
  let frames = 0;
  for (const id of stationIds) for (const time of [0, 7, 12, 17, 23, 28, 35, 41, 42, 43, 44, 45]) {
    const scene = sceneAt(time, id);
    for (const mode of modes) for (const style of ["hd", "mono", "ntsc"]) {
      const canvas = {width: 0, height: 0};
      const ctx = {
        fillRect() {}, strokeRect() {}, fillText() {}, beginPath() {}, stroke() {},
        moveTo() {}, lineTo() {}, closePath() {}, fill() {},
        getImageData: (x, y, w, h) => ({data: new Uint8ClampedArray(w*h*4)}),
        putImageData(image) {
          const colors = new Set();
          for (let i = 0; i < image.data.length; i += 4) {
            const [r, g, b, a] = image.data.slice(i, i + 4);
            assert.equal(a, 255);
            colors.add(r + "," + g + "," + b);
          }
          const allowed = style === "mono" ? ["0,0,0", "255,255,255"] :
            ["0,0,0", "255,255,255", "255,149,48", "74,159,255"];
          assert([...colors].every(color => allowed.includes(color)));
        },
      };
      const lines = [...render(canvas, ctx, scene, cameraAt(mode, scene), style, true).values()].flat();
      assert(lines.length, [id, time, mode, style].join(" "));
      finite(lines);
      assert.equal(canvas.width, style === "hd" ? 1280 : 256);
      assert.equal(canvas.height, style === "hd" ? 720 : 192);
      frames++;
    }
  }
  const scene = sceneAt(17.5, "coriolis"), camera = cameraAt("director", scene);
  const solid = rasterBits(256, 192, sceneLayers(256, 192, scene, camera, true, true));
  const transparent = rasterBits(256, 192, sceneLayers(256, 192, scene, camera, true, false));
  assert(transparent.some((lit, pixel) => lit && !solid[pixel]), "Occlusion did not hide any lines");
  return frames;
}

const parts = verifyMeshes();
const {samples, minimumClearance} = verifyScene();
verifyFleetSpacing();
const frames = verifyRendering();
console.log(`Syntax and geometry passed for ${ids.length} models and ${parts} convex parts.`);
console.log(`${samples} scene samples at 60 Hz across both stations passed. ` +
  `Cobra-to-capital separating clearance at sampled poses was at least ${minimumClearance.toFixed(2)} world units.`);
console.log("Capital, support, and fighter hulls had no intersections at 20 Hz.");
console.log("Both stations passed roll matching at 42–44 s, aperture crossing, and full entry by 44 s.");
console.log(`${frames} rendered frames passed across all cameras and render modes.`);
