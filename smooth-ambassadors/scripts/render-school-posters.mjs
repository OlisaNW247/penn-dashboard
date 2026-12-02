#!/usr/bin/env node
// Renders each generic poster (posters/src) once per school, with that
// school's scan code printed where the dashed sticker slot was.
//
// Why: the five generic designs of 2026-11-22 were drawn with an empty slot so
// one print served every school, the ambassador sticking a QR from the
// stickers page into it. In practice the posters went up without the sticker
// (Olisa, 2026-12-02: "some of the harvard posters and posters in general do
// not have qr codes"), and a poster with no code counts nothing. So every
// built-in school now gets its own edition, like Marco's designs already have.
//
// The code is the same URL the per-school photo posters carry,
// {origin}/scan/{school}/{design} (bare /scan/{design} for UPenn, the legacy
// key), so a scan counts in the existing `scans` row for that school and
// design and redirects to the App Store. Nothing new on the server.
//
// Output, per school and design: a print PNG at the master size (2376 x 3672,
// 11 x 17 in at 216 dpi) in posters/print/{school}/ (git-ignored), and the
// 700 px preview JPEG the site serves in posters/previews/{school}/. Every
// preview is decoded back with jsQR and must read exactly its URL, or this
// stops.
//
//   node scripts/render-school-posters.mjs --origin https://host [--schools a,b] [--designs x,y]
//
// The origin is an argument on purpose: no hostname is written into the repo.
// Uses Playwright's Chromium (the cloud container has it; on a Mac set
// CHROMIUM to a Chrome binary if Playwright's browser is not installed).
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createRequire } from "node:module";
import qrcode from "qrcode-generator";
import sharp from "sharp";
import jsQR from "jsqr";
import { GENERIC, SCHOOLS, scanKey } from "../worker/catalog.js";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const args = Object.fromEntries(
  process.argv.slice(2).reduce((acc, a, i, all) => (a.startsWith("--") ? [...acc, [a.slice(2), all[i + 1]]] : acc), []),
);
const origin = (args.origin || "").replace(/\/+$/, "");
if (!/^https:\/\/[a-z0-9.-]+$/i.test(origin)) {
  console.error("usage: render-school-posters.mjs --origin https://host [--schools a,b] [--designs x,y]");
  process.exit(2);
}
const schools = args.schools ? args.schools.split(",") : Object.keys(SCHOOLS);
const designs = args.designs ? args.designs.split(",") : GENERIC;
for (const s of schools) if (!SCHOOLS[s]) throw new Error(`unknown school ${s}`);
for (const d of designs) if (!GENERIC.includes(d)) throw new Error(`${d} is not a generic design`);

// The symbol as an SVG of dark squares on white, quiet zone included.
export function qrSvg(url) {
  const qr = qrcode(0, "M");
  qr.addData(url);
  qr.make();
  const n = qr.getModuleCount();
  const quiet = 4;
  const size = n + quiet * 2;
  let rects = "";
  for (let y = 0; y < n; y++)
    for (let x = 0; x < n; x++) if (qr.isDark(y, x)) rects += `<rect x="${x + quiet}" y="${y + quiet}" width="1" height="1"/>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" shape-rendering="crispEdges" width="100%" height="100%"><rect width="${size}" height="${size}" fill="#fff"/><g fill="#1b1714">${rects}</g></svg>`;
}

const require = createRequire(import.meta.url);
let chromium;
try {
  ({ chromium } = require("playwright"));
} catch {
  ({ chromium } = require("/opt/node22/lib/node_modules/playwright"));
}
const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});
const page = await browser.newPage({ viewport: { width: 2376, height: 3672 }, deviceScaleFactor: 1 });

let made = 0;
for (const school of schools) {
  const printDir = join(root, "posters/print", school);
  const previewDir = join(root, "posters/previews", school);
  mkdirSync(printDir, { recursive: true });
  mkdirSync(previewDir, { recursive: true });
  for (const design of designs) {
    const url = `${origin}/scan/${scanKey(school, design)}`;
    await page.goto(pathToFileURL(join(root, "posters/src", `${design}.html`)).href);
    await page.evaluate(async (svg) => {
      const slot = document.querySelector(".qr");
      if (!slot) throw new Error("no .qr slot");
      // The slot keeps its size and place; the dashed rule and its words go.
      slot.style.border = "none";
      slot.style.background = "#fff";
      slot.style.display = "block";
      slot.innerHTML = svg;
      await document.fonts.ready;
    }, qrSvg(url));
    const png = await page.screenshot({ type: "png", fullPage: false });
    writeFileSync(join(printDir, `${design}.png`), png);
    const jpeg = await sharp(png).resize({ width: 700 }).jpeg({ quality: 82, mozjpeg: true }).toBuffer();
    writeFileSync(join(previewDir, `${design}.jpg`), jpeg);
    // Read it back from the small preview, the hardest copy to scan.
    const { data, info } = await sharp(jpeg).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const read = jsQR(new Uint8ClampedArray(data.buffer, data.byteOffset, data.length), info.width, info.height);
    if (!read || read.data !== url) throw new Error(`${school}/${design}: the preview reads ${read ? JSON.stringify(read.data) : "nothing"}, not ${url}`);
    made++;
    console.log(`${school}/${design} -> ${url}`);
  }
}
await browser.close();
console.log(`${made} posters rendered and read back`);
