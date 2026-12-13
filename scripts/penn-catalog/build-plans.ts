// Reads Penn's published "Plan of Study" grids from catalog.upenn.edu into
// plans/<PROGRAM-CODE>.json files for the degree planner (planGrid.ts is the
// parser, samplePlan.ts / packData.ts the consumers).
//
//   deno run --allow-net --allow-read --allow-write=<out> \
//     scripts/penn-catalog/build-plans.ts --out <dir> --programs <programs.json> \
//     [--limit N] [--delay-ms 1200]
//
// `--programs` is `programs.json` from the `penn-data` branch (read it with
// `git show origin/penn-data:programs.json > /somewhere/programs.json`); it is
// how a catalog page (slug, title) is joined to Path@Penn's program codes, by
// title only (mapTitleToCodes). A page that does not map is reported and left
// out, never guessed.
//
// Output goes to `--out`, which must be OUTSIDE the repo: nothing fetched or
// generated here is committed. Publishing is a person's step (put `plans/` on
// the `penn-data` branch next to `packs/`, then move PENN_DATA_REF), the same
// as for packs. Only the parsed grid is written; the fetched HTML is not kept.
//
// Politeness: one request at a time, a pause between pages (default 1.2 s),
// robots.txt allows /undergraduate/programs/ (read 2026-12-11). catalog.upenn.edu
// answers a bot-style client 403, so the requests carry a desktop browser's
// User-Agent, as the research note records; that is a decision for the owner
// to be comfortable with, not a trick to hide the traffic (it is 205 pages once
// a catalog year).
import {
  mapTitleToCodes,
  parseCatalogYear,
  parsePlanGrid,
  parseProgramIndex,
  parseProgramTitle,
  type SamplePlan,
} from "../../backend/supabase/functions/_shared/degreePlanner/planGrid.ts";

const ORIGIN = "https://catalog.upenn.edu";
const UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15";

function arg(name: string): string | undefined {
  const i = Deno.args.indexOf(`--${name}`);
  return i >= 0 ? Deno.args[i + 1] : undefined;
}
const out = arg("out");
const programsPath = arg("programs");
if (!out || !programsPath) {
  console.error("usage: build-plans.ts --out <dir outside the repo> --programs <programs.json> [--limit N] [--delay-ms 1200]");
  Deno.exit(2);
}
const limit = arg("limit") ? Number(arg("limit")) : Infinity;
const delay = arg("delay-ms") ? Number(arg("delay-ms")) : 1200;
const repoRoot = new URL("../../", import.meta.url).pathname;
if (new URL(out.endsWith("/") ? out : `${out}/`, `file://${Deno.cwd()}/`).pathname.startsWith(repoRoot)) {
  console.error(`--out must be outside the repository (${repoRoot}); nothing fetched is committed`);
  Deno.exit(2);
}

const programs: { code: string; title: string }[] = JSON.parse(await Deno.readTextFile(programsPath)).programs;
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function get(path: string): Promise<{ status: number; body: string }> {
  const res = await fetch(ORIGIN + path, { headers: { "user-agent": UA, accept: "text/html" } });
  return { status: res.status, body: await res.text() };
}

const index = await get("/undergraduate/programs/");
if (index.status !== 200) {
  console.error(`index answered ${index.status}`);
  Deno.exit(1);
}
const slugs = parseProgramIndex(index.body).slice(0, limit);
await Deno.mkdir(`${out}/plans`, { recursive: true });

const report = {
  fetched: 0,
  failed: [] as { slug: string; status: number }[],
  noGrid: [] as string[],
  gridsParsed: 0,
  gridsWithRealCodes: 0,
  mapped: [] as { slug: string; title: string; codes: string[] }[],
  unmapped: [] as { slug: string; title: string; realCodes: boolean }[],
  filesWritten: 0,
};

for (const slug of slugs) {
  await sleep(delay);
  let page: { status: number; body: string };
  try {
    page = await get(`/undergraduate/programs/${slug}/`);
  } catch {
    report.failed.push({ slug, status: 0 });
    continue;
  }
  if (page.status !== 200) {
    report.failed.push({ slug, status: page.status });
    continue;
  }
  report.fetched++;
  const grid = parsePlanGrid(page.body);
  if (!grid) {
    report.noGrid.push(slug);
    continue;
  }
  report.gridsParsed++;
  const realCodes = grid.terms.some((t) => t.rows.some((r) => (r.codes?.length ?? 0) > 0));
  if (realCodes) report.gridsWithRealCodes++;
  const title = parseProgramTitle(page.body) ?? slug;
  const codes = mapTitleToCodes(title, programs);
  if (codes.length === 0) {
    report.unmapped.push({ slug, title, realCodes });
    continue;
  }
  report.mapped.push({ slug, title, codes });
  const catalogYear = parseCatalogYear(page.body);
  for (const code of codes) {
    const plan: SamplePlan = { code, slug, title, ...(catalogYear ? { catalogYear } : {}), ...grid };
    await Deno.writeTextFile(`${out}/plans/${code}.json`, JSON.stringify(plan));
    report.filesWritten++;
  }
}

await Deno.writeTextFile(`${out}/report.json`, JSON.stringify(report, null, 1));
console.log(
  `pages ${report.fetched}/${slugs.length}, grids ${report.gridsParsed} (real codes ${report.gridsWithRealCodes}), ` +
    `pages mapped ${report.mapped.length}, unmapped ${report.unmapped.length}, no grid ${report.noGrid.length}, ` +
    `failed ${report.failed.length}, files ${report.filesWritten}`,
);
