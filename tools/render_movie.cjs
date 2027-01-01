"use strict";

const {readFileSync, openSync, writeSync, closeSync} = require("node:fs");
const {join} = require("node:path");
const vm = require("node:vm");

const html = readFileSync(join(__dirname, "fleet_flythrough.html"), "utf8");
const geometry = html.match(/<script id="geometry" type="application\/json">([^]*?)<\/script>/)[1];
const script = html.match(/<script>\s*([^]*?)<\/script>/)[1];
const {duration, sceneAt, cameraAt, sceneLayers, rasterBits, drawHud} = vm.runInNewContext(
  script + "\n({duration, sceneAt, cameraAt, sceneLayers, rasterBits, drawHud})",
  {document: {getElementById: () => ({textContent: geometry})}},
);

const width = 256, height = 192;
const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
// Five columns per glyph, low bit at the top.
const font = Buffer.from([
  "7e1111117e", "7f49494936", "3e41414122", "7f4141221c", "7f49494941", "7f09090901",
  "3e4149497a", "7f0808087f", "00417f4100", "2040413f01", "7f08142241", "7f40404040",
  "7f020c027f", "7f0408107f", "3e4141413e", "7f09090906", "3e4151215e", "7f09192946",
  "4649494931", "01017f0101", "3f4040403f", "1f2040201f", "3f4030403f", "6314081463",
  "0708700807", "6151494543", "3e5149453e", "00427f4000", "4261514946", "2141454b31",
  "1814127f10", "2745454539", "3c4a494930", "0171090503", "3649494936", "064949291e",
].join(""), "hex");

function hudContext(bits) {
  let segments = [], cursor;
  const put = (x, y) => {
    if (x >= 0 && x < width && y >= 0 && y < height) bits[y*width + x] = 1;
  };
  return {
    beginPath() { segments = []; },
    moveTo(x, y) { cursor = [x, y]; },
    lineTo(x, y) { segments.push([...cursor, x, y]); cursor = [x, y]; },
    stroke() {
      const lines = new Map([["mono", segments]]);
      const overlay = rasterBits(width, height, [{faces: [], batches: lines}]);
      overlay.forEach((bit, i) => { bits[i] |= bit; });
    },
    strokeRect(x, y, w, h) {
      for (let i = x; i <= x + w; i++) { put(i, y); put(i, y + h); }
      for (let i = y; i <= y + h; i++) { put(x, i); put(x + w, i); }
    },
    fillText(message, x, y) {
      y = Math.round(y) - 7;
      if (this.textAlign === "center") x -= Math.floor(message.length*6/2);
      for (const letter of message) {
        const index = alphabet.indexOf(letter);
        if (index >= 0) {
          for (let column = 0; column < 5; column++) {
            const dots = font[5*index + column];
            for (let row = 0; row < 7; row++) {
              if (dots & (1 << row)) put(x + column, y + row);
            }
          }
        }
        x += 6;
      }
    },
  };
}

const fps = Number(process.argv[2]);
const output = openSync(process.argv[3], "w");
try {
  for (let frame = 0; frame < duration*fps; frame++) {
    const scene = sceneAt(frame/fps, "coriolis");
    const camera = cameraAt("director", scene);
    const bits = rasterBits(width, height, sceneLayers(width, height, scene, camera, true, true));
    drawHud(hudContext(bits), width, height, scene, camera, true);
    const bitmap = Buffer.alloc(width*height/8);
    for (let i = 0; i < bits.length; i++) bitmap[i >> 3] |= bits[i] << (7 - (i & 7));
    writeSync(output, bitmap);
  }
} finally {
  closeSync(output);
}
