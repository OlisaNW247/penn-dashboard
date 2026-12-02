# posters

The generic poster designs made in-house (2026-11-22), as opposed to Marco's
print masters, which are not in git because several carry photos of real
people.

- `src/` — one HTML file per design plus `poster.css`. Fonts and the S mark
  are read from the app's own bundled resources
  (`LowHangingFruitKit/Sources/LowHangingFruitUI/Resources`), so nothing is
  duplicated here. The page is 2376 × 3672 px, the size of Marco's masters
  (11 × 17 in at 216 dpi). Each design ends with a dashed square: the slot
  the QR sticker from the ambassador's stickers page goes in, so one print
  serves every school.
- `previews/` — the 700 px wide JPEGs the ambassador page, the app's gallery
  and `/posters/{school}/{key}.jpg` show. Committed, because the Sites build
  embeds them (`scripts/build-sites.mjs` adds any catalog design the live
  Worker does not have yet, for every school).
- `previews/{school}/{design}.jpg` — the five generic designs again, one
  edition per built-in school, with that school's scan code printed in the
  slot (`node scripts/render-school-posters.mjs --origin https://<host>`;
  each code is decoded back after drawing). The code-free originals stay at
  `previews/{design}.jpg`. They are what a school made by an invite sees, as
  `/posters/generic/{design}.jpg`, because that school's ambassadors put the
  stickers-page code in the slot, and handing them UPenn's edition would
  count their posters for Penn. Why (2026-12-02, Olisa: "some of the harvard
  posters and posters in general do not have qr codes"): a poster put up
  without its sticker counted nothing. `scripts/build-sites.mjs` embeds both
  sets (`setImages`), so a rebuild is needed after either changes.
- `node scripts/render-posters.mjs` re-renders both from `src/` with the
  Google Chrome on this Mac (print PNGs land in `posters/print/`, which is
  git-ignored).

The keys are the catalog's (`worker/catalog.js`); a file name here must be a
`DESIGNS` entry.
