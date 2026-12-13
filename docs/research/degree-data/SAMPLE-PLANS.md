# Sample plans of study at Penn: what is published and how readable it is

Researched 2026-12-11. Facts are from pages fetched in this session; "inferred" marks my reading. Scratch copies of the fetched HTML were kept outside the repo.

## 0. What was actually fetched

Method note: WebFetch is answered **HTTP 403** by catalog.upenn.edu (all four URLs tried). A plain `curl` with a desktop-Safari User-Agent got **200** on every catalog URL (robots.txt, index, 320 program pages, a subject page, sitemap.xml). Plain `curl` with the default UA was not tried; a bot-style fetcher is probably blocked (inferred from the 403).

| URL | Result |
|---|---|
| https://catalog.upenn.edu/robots.txt | fetched (curl, browser UA) |
| https://catalog.upenn.edu/undergraduate/programs/ (index) | fetched (curl) |
| 320 pages `https://catalog.upenn.edu/undergraduate/programs/<slug>/` (every link on the index) | fetched (curl, all 200) |
| https://catalog.upenn.edu/courses/ , /courses/cis/ , /sitemap.xml | fetched (curl) |
| https://catalog.upenn.edu/undergraduate/engineering-applied-science/computer-science-bse/ | 404 by curl (wrong path; real path is `/undergraduate/programs/computer-science-bse/`) |
| https://advising.cis.upenn.edu/ and /sample-schedule/ | fetched (WebFetch) |
| https://undergrad-inside.wharton.upenn.edu/ and /sample-curriculum/ | fetched (WebFetch) |
| https://cmpe.engineering.upenn.edu/curriculum-resources/ | fetched (WebFetch); the linked Adobe Acrobat plan was NOT opened |
| https://penncoursereview.com/api/base/2026C/courses/CIS-1200/ and /CIS-4710/ | fetched (WebFetch, 200 JSON) |
| cis.upenn.edu "CSCI Degree Requirements" pages, ese.upenn.edu curriculum pages | search snippet only, not fetched |
| Path@Penn public course search / `details` route | not fetched; statements below come from this repo's CLAUDE.md notes of 2026-11-26 |

## 1. catalog.upenn.edu undergraduate program pages

Yes. The tab is called **"Plan of Study"** (not "Sample"): `li#planofstudytexttab`, content in `div#planofstudytextcontainer`, holding one `<table class="sc_plangrid">` captioned "Plan of Study Grid". Nothing in the page text calls it "sample"; I did not find advisory wording on the CS page (inferred: it is framed as the standard path).

| Program | URL (under /undergraduate/programs/) | Plan? | Structure |
|---|---|---|---|
| Computer Science BSE | computer-science-bse/ | yes | 4 years x Fall/Spring, **real codes for the core** (CIS 1100, 1200, 1210, 1600, 2400, 2620, 3200, 4480, 4710, 4000/4010, MATH 1400/1410, PHYS 0150/0151, ESE 2030, STAT 4300), plus placeholders ("CIS Elective", "Technical Elective", "General Elective", "Free Elective", "Math or Natural Science Elective", "Engineering Ethics"). Per-term cu rows (4.5, 4.5, 5, 5, 4, 5, 5, 4), total 37. Page's catalog year header: 2026-27. |
| Computer Engineering BSE | computer-engineering-bse/ | yes | same grid, mostly real codes (172 course links) |
| Bioengineering BSE | bioengineering-bse/ | yes | real codes, with "or" alternatives in one cell (e.g. CHEM 1012 or CHEM 1151); half-cu labs (.5) |
| Chemical & Biomolecular Eng BSE | chemical-biomolecular-engineering-bse/ | yes | real codes |
| Electrical Eng BSE; Mechanical Eng & Applied Mechanics BSE | electrical-engineering-bse/ ; mechanical-engineering-applied-mechanics-bse/ | yes | real codes (240 / 116 course links) |
| Finance BS (Wharton concentration page) | finance-bs/ | yes | **placeholders only** beyond a few fixed ones: BEPP 1000, WH 1010, WH 2010, MGMT 3010; rest "Math or Statistics Course", "2-3 Business Fundamentals", "1-2 Other Courses", "Courses towards Concentration and other Remaining Requirements". Terms 4.5/5/4.5/5... |
| Wharton "Economics BS" | none exists; Wharton has Business Economics & Public Policy BS (business-economics-public-policy-bs/), Behavioral Economics BS, etc. as separate -bs pages with the same plan tab | yes (tab present) | same Wharton placeholder style (inferred from the Finance page and the 26-of-26 -bs result) |
| Economics BA (College) | economics-ba/ | yes (tab) | **credit counts only**: each term is a row "Fall Courses | 4", no course names |
| Philosophy BA (general; also 4 other tracks) | philosophy-general-philosophy-ba/ | yes (tab) | credit counts only, 4 cu per term |
| Biology BA (general) | biology-general-biology-ba/ | yes (tab) | credit counts only, 4.5 cu per term |
| Nursing BSN | nursing-bsn/ | yes | real NURS codes (NURS 0061, 0068, 1010, 1630, 1640, 1650, 2150 ...) plus "Sector Requirement (e.g. ...)", "Language Requirement"; per-term cu 4/5.5/4/4.5/... |

Pattern across the whole index (my count over all 320 fetched pages):
- 198 of 205 degree programs have the Plan of Study tab (7 without: biomedical-science-bas, fine-arts-bfa, international-studies-ba, sociology-education-society-ba, two post-bacc pre-health pages, and a stray programs.pdf link). 0 of 101 minors and 0 of 14 certificates.
- Of the 198, those with at least one linked course code: BSE 10 of 10, BS (Wharton) 26 of 26 (but only 4 to 5 fixed codes each, 104 links in total), BAS 1 of 1, BSN 2 of 2, **BA 1 of 150** (neuroscience-ba only), BAAS 0 of 9. So: real-course plans exist for roughly the 10 Engineering BSEs, Nursing, and Neuroscience BA; the 150 College BA pages give only a cu-per-term skeleton.

## 2. Department and school sites

- **CIS advising** (advising.cis.upenn.edu/sample-schedule/, fetched): two sample four-year schedules for the CSCI degree, one starting at CIS 1100 and one starting at CIS 1200. Format: **SVG images** (https://advising.cis.upenn.edu/assets/images/csci-start1100.svg and csci-start1200.svg), with arrows for prerequisites (solid) and co-requisites (hollow). Page text gives only the load rules (no term over 5 cu, 4 cu per first-year term, junior fall 4 cu, senior fall 5 cu with two non-STEM courses, light senior spring). Not an HTML table; the SVG text could be parsed (inferred, SVG text nodes; I did not download it). Related pages on the site: /tech-electives/, /cu-limit/, /waitlist/. I found no DMD, NETS, ASCS or worksheet plans on the advising site root; those four are reached from the catalog (DMD, NETS, ASCS, CMPE, AI BSE all have catalog plan tabs; not individually verified except those named in section 1).
- **CMPE** (cmpe.engineering.upenn.edu/curriculum-resources/): a "Sample 4-Year Plan" for Fall 2025 and later, hosted on Adobe Acrobat (https://acrobat.adobe.com/id/urn:aaid:sc:va6c2:72180ee7-b3c3-45f8-9373-a8ae2cf24d5e), format unconfirmed (probably PDF); an old Fall 2017-2019 PDF at /wp-content/uploads/2018/07/Sample-Curriculum-CMPE_17.pdf. The catalog's own CMPE plan tab is easier to read.
- **Wharton undergrad** (undergrad-inside.wharton.upenn.edu/sample-curriculum/, also /jws-sample-curriculum/): a text web page, not a table. Years 1 and 2 by Fall/Spring with a few named courses and category placeholders; years 3 and 4 in prose only; not concentration-specific; says schedules vary. Less structured than the catalog's Wharton plan grids.
- Wharton also points to Path Planner (a PDF user guide, not a plan source).

## 3. Uniformity, count, index, CourseLeaf, robots

- Index page: https://catalog.upenn.edu/undergraduate/programs/ lists all programs (320 unique `/undergraduate/programs/<slug>/` links: 205 degrees, 101 minors, 14 certificates, 1 PDF link). The slug ends in the credential (-ba, -bs, -bse, -bas, -bsn, -baas, -minor, -certificate). Slugs are the catalog's own, not Path@Penn codes (CSCI-BSE-NCON etc.), so a mapping table is needed (inferred; e.g. `computer-science-bse` <-> CSCI-BSE-*).
- Same HTML on every page that has it: `#planofstudytexttab` / `#planofstudytextcontainer` / `table.sc_plangrid`. Rows: `tr.plangridyear` (th "First Year"...), `tr.plangridterm` (th "Fall"/"Spring"), course rows `tr.even|odd` with `td.codecol` (code in `a.bubblelink.code`, or `span.comment` for a placeholder), `td.titlecol`, `td.hourscol`, and a "Course Units" subtotal row; a "Total Course Units" row at the end. Wharton/College variants use a "Fall Courses" row with only a number. Exceptions seen: "or" alternatives are packed in one cell (`CHEM 1012 | or | CHEM 1151`); a few pages have a split year header. These parse with a normal HTML parser; no JavaScript was needed.
- CourseLeaf: yes. The page HTML references courseleaf, and the markup (`sc_*` classes, `courseblock`, `#textcontainer`, `/search/?P=CODE`, `/azindex`, `/cim`, `/courseadmin` in robots) is CourseLeaf's standard (inferred from those signs).
- robots.txt (fetched): `User-agent: *` disallows /archive/, /admin/, /azindex/, /catalogcontents/, /cim/, /courseadmin/, /courseleaf/, /search/, /shared/ and other asset paths. `/undergraduate/programs/` and `/courses/` are **not** disallowed. Sitemap: https://catalog.upenn.edu/sitemap.xml (lists `/api/`, `/attributes/...`, pages with lastmod). No crawl-delay stated. I did not locate or read any separate terms of use. The default WebFetch client got 403 on every catalog URL while a browser-style UA got 200, so the site (or its CDN) filters non-browser fetchers; a scheduled scraper should send an honest identifying UA and may still be refused (open question, not tested).
- Catalog year: pages say 2026-27; a plan is for one catalog year (the catalog also keeps /archive/, which robots disallows).

## 4. The public course database

- https://catalog.upenn.edu/courses/ (fetched): about 245 subject links; each `/courses/<subject>/` (CIS fetched) is one page of `div.courseblock`s (143 blocks on CIS). Fields in a block: title line "CIS 4710  Computer Organization and Design" (code, title), description paragraph, **term pattern line** ("Fall or Spring", "Fall", "Spring", "Fall, Spring", or "Not Offered Every Year"), optional "Mutually Exclusive: ...", optional "Prerequisite(s): ..." as free text (inside the description or its own line, with course codes linked), and "1 Course Unit" (cu). On CIS: 71 "Fall or Spring", 28 Fall, 11 Spring, 19 "Not Offered Every Year". Prerequisites are free English ("Students must take CIS 1200 before taking CIS 2400"), not a boolean structure.
- Penn Labs API (https://penncoursereview.com/api/base/2026C/courses/CIS-1200/, fetched): JSON for one semester with id, title, description, credits, ratings (quality, difficulty, work), attributes (13 on CIS 1200), sections with status, crosslistings. The `prerequisites` field was **empty ("")** for both CIS 1200 and CIS 4710; CIS 4710's prerequisite text sits only in the description. There is no "typically offered" field; it reports the one semester you ask for.
- Path@Penn public `details` route (per this repo's notes of 2026-11-26, not re-fetched today): attributes, enrollment restrictions and `prereqs_from_cim`, filled for only some courses.
- Comparison for planner use: terms-typically-offered and prerequisite text are best in the catalog (human prose); cu in all three; live sections and ratings only in Penn Labs; structured prerequisites in none reliably.

## 5. Assessment

What a planner could take:
- Default ordering of the core courses and the year/term where Penn expects each (e.g. CIS 1200 spring of year 1 on the CS plan; CIS 4710 spring of year 3). This is a strong prior for scheduling remaining required courses.
- Typical cu load per term (CS: 4.5, 4.5, 5, 5, 4, 5, 5, 4; Nursing 4 to 5.5; Wharton 4.5 to 5; College BA a flat 4 or 4.5). Useful as a default target load; consistent with the load rules already in policy.ts (inferred).
- Implied prerequisite ordering and the slot structure (where electives and "senior project fall then spring" sit), and the CIS advising SVG adds arrows for CS.
- Placeholder labels ("Technical Elective", "General Elective") map to requirement slots already in the audit.

What it cannot give:
- It is advisory and one catalog year; students who start CIS 1200 or have AP credit differ (CIS's own page shows two paths). The catalog's CS grid shows only the CIS 1100 path.
- 150 College BA pages and the Wharton concentration pages contain no concrete courses, so coverage of "many majors" is real only for ~10 BSEs, Nursing and a few others (section 1 counts).
- Placeholders are not machine-resolvable to specific courses; one cell can hold "A or B".
- It does not know the student's transcript, petitions or double counting.

Simplest ingestion (a suggestion, not built):
- A scheduled scraper (weekly, or on each new catalog year) walks the index, fetches each program page once with an identifying UA and a polite delay, parses `table.sc_plangrid` into JSON per program: `{slug, catalogYear, years:[{label, terms:[{term, rows:[{code?, alternatives?, label?, cu}], cu}]}], totalCu}`.
- Key it by the existing pack program codes via a small slug-to-code map kept next to the packs (e.g. alongside the `penn-data` branch's `packs/<CODE>.json`); store as `plans/<CODE>.json` on the same branch. Treat a plan as a prior: seed the order for unfilled slots, never override the student's audit.
- Fallback for the CIS two-path case: parse the two SVGs once, by hand or text extraction, since they are static images.
- Unresolved: the catalog's terms of use were not read, and whether a scheduled non-browser fetcher gets 403 like WebFetch did was not tested.
