// The `sync` edge function: the manifest exchange and upload steps from
// PROTOCOL.md's "`sync` -- manifest exchange, then upload" section. This
// file is deliberately thin -- request parsing and response shaping only
// -- with every rule that has a "why" behind it (validation, batching,
// the enrollment check, profile staleness) living in `_shared/manifest.ts`
// (pure logic, unit tested without a database) or `_shared/db.ts` (the
// database wrappers), so this file reads as the sequence of steps the
// protocol document already describes.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders, errorResponse, HttpError, json, readJSON } from "../_shared/http.ts";
import { enforceMinimumVersion } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import {
  academicSemester,
  catalogCode,
  fetchCatalogCourse,
  type CatalogCourseRow,
  type CatalogEntryWire,
} from "../_shared/catalog.ts";
import {
  fetchFinalExams,
  finalExamsDue,
  pickFinalExamReads,
  withFinalExams,
  withFinalExamsAttempt,
} from "../_shared/finalExams.ts";
import type { CourseProfileWire } from "../_shared/profile.ts";
import { candidateFromLink, olderThan, SEVEN_DAYS_MS, websitesPendingCourses } from "../_shared/websites.ts";
import {
  markDocumentsGone,
  catalogNeedsFetch,
  documentRowToWire,
  selectCatalogCoursesByCodes,
  selectCatalogEntriesForCourses,
  selectCoursesByIDs,
  selectCoursesForDiscovery,
  selectCourseWebsites,
  selectEnrolledCourseIDs,
  selectFactWiresForCourses,
  selectLiveDocumentIDsForCourse,
  selectLiveDocumentSnapshots,
  selectLiveDocumentsForCourses,
  selectProfileWiresForCourses,
  setCourseCatalogCode,
  setLastFullSyncNow,
  setProfileStale,
  upsertCatalogCourse,
  upsertCourses,
  upsertCourseWebsiteCandidates,
  upsertDocuments,
  upsertEnrollments,
  type NewCourseWebsiteCandidate,
} from "../_shared/db.ts";
import { FACT_ELIGIBLE_KINDS, scheduleFactExtraction } from "../_shared/factsExtraction.ts";
import {
  diffManifest,
  filterByAcceptedKinds,
  freshCourses,
  goneIDs,
  ManifestValidationError,
  MAX_WINDOW_DOWNLOAD_PER_COURSE,
  parseAcceptsKinds,
  parseFactsSince,
  parseSyncClient,
  profileStaleCourses,
  reportListsFiles,
  retirableCollector,
  validateCourse,
  validateDocuments,
  validateDocumentStub,
  validateFullySyncedCourse,
  validateLink,
  type CourseDocumentWire,
  type CourseFactWire,
  type CourseSummaryWire,
  type DocumentKind,
  type DocumentStub,
  type LinkWire,
  type RejectedDocument,
  type SyncClient,
} from "../_shared/manifest.ts";

// Guards against a pathological or malicious request forcing the function
// to do unbounded work in one call; the client-side chunking PROTOCOL.md
// describes (200 documents per upload call) means a well-behaved client
// never approaches these anyway.
const MAX_MANIFEST_COURSES = 60;
const MAX_UPLOAD_DOCUMENTS = 200;
// Per the course-website brief: a well-behaved client sends at most a few
// dozen links per course per run (nav + a handful of in-page ones); 400
// covers even a link-dense course several times over while still bounding
// a single call's work.
const MAX_UPLOAD_LINKS = 400;

// A manifest call's catalog refresh is bounded on two axes at once: at most
// this many Penn Labs fetches per call (a student rarely has more than a
// handful of *distinct* registrar courses linked across all their Canvas
// sites in one manifest, but nothing stops a pathological one from listing
// 60), and each fetch itself capped at this timeout. Run concurrently
// (`Promise.allSettled`, not a loop of `await`s), the two together bound
// the total added latency to roughly the timeout, not the timeout times
// the course count -- the "~3 s total" ceiling the brief for this feature
// sets on top of the manifest response the client is waiting on.
const MAX_CATALOG_FETCHES_PER_MANIFEST = 8;
const CATALOG_FETCH_TIMEOUT_MS = 2500;

// Path@Penn final exam reads (`_shared/finalExams.ts`): a separate, smaller
// budget than the Penn Labs fetch, because each course costs one search plus
// up to 48 details requests (four at a time) and the manifest response is waiting on all of it.
const MAX_FINAL_EXAM_READS_PER_MANIFEST = 4;
const FINAL_EXAM_FETCH_TIMEOUT_MS = 2000;

interface ManifestResult {
  coursesFresh: string[];
  serverManifest: DocumentStub[];
  download: CourseDocumentWire[];
  catalog: CatalogEntryWire[];
  profiles: CourseProfileWire[];
  facts: CourseFactWire[];
  factsCursor: number;
}

interface UploadResult {
  accepted: number;
  rejected: RejectedDocument[];
  profileStale: string[];
  websitesPending: string[];
}

/**
 * Links every course in this manifest call whose Canvas code resolves to a
 * Penn Labs course code, and fetches/upserts a fresh `catalog_courses` row
 * for whichever of those (capped, see `MAX_CATALOG_FETCHES_PER_MANIFEST`)
 * `catalogNeedsFetch` says needs one -- missing entirely, a legacy
 * (pre-meetings) row, or ordinarily stale.
 *
 * This piggybacks on the manifest step rather than running as its own
 * cron for two reasons that both come down to "a cron would just be
 * redoing work this call already does for free": (1) only courses someone
 * is actually enrolled in are worth a Penn Labs request for, and this
 * function already has exactly that list -- the courses in the manifest
 * the caller is currently syncing -- with no separate query needed to
 * rediscover it; (2) every enrolled course reaches this code path at
 * least once an hour regardless (a student's app calls `sync` on its own
 * refresh loop, hourly at minimum per PROTOCOL.md's staleness story), so
 * catalog data can never go stale for longer than a routine cron would
 * tolerate anyway -- there is no gap a cron would close that this doesn't
 * already close on its own.
 *
 * Failures (a 404, a timeout, a transport error -- `fetchCatalogCourse`
 * never throws, it returns `undefined`) are silent to the manifest
 * response's caller and only ever logged as a count: a missing or stale
 * catalog row degrades `ask`'s COURSE STRUCTURE block to simply not
 * mentioning that course's components, not a broken sync.
 */
async function refreshCatalog(serviceClient: SupabaseClient, courses: CourseSummaryWire[]): Promise<void> {
  const catalogCodeByCourseID = new Map<string, string>();
  for (const course of courses) {
    const code = catalogCode(course.code);
    if (code) catalogCodeByCourseID.set(course.courseID, code);
  }
  if (catalogCodeByCourseID.size === 0) return;

  // Linking a course to its catalog code is a single-column write with no
  // network dependency, so it happens for every resolved course this run,
  // independent of which (capped) subset below actually gets a fresh Penn
  // Labs fetch this time.
  await Promise.allSettled(
    [...catalogCodeByCourseID.entries()].map(([courseID, code]) =>
      setCourseCatalogCode(serviceClient, courseID, code)
    ),
  );

  const uniqueCodes = [...new Set(catalogCodeByCourseID.values())];
  const existingByCode = await selectCatalogCoursesByCodes(serviceClient, uniqueCodes);
  const now = new Date();
  const semester = academicSemester(now);
  // `uniqueCodes` keeps first-seen order of the manifest's courses, so the
  // slice is deterministic for a given manifest. A code whose fetch keeps
  // failing (a 404 for a course not offered this semester) is attempted
  // again and occupies one of the capped slots on every call; that is
  // pre-existing, and rarer now that the right semester is asked for.
  const codesToFetch = uniqueCodes
    .filter((code) => catalogNeedsFetch(existingByCode.get(code), now))
    .slice(0, MAX_CATALOG_FETCHES_PER_MANIFEST);

  // The rows this call knows to be current-semester, by code: what is stored
  // plus whatever the Penn Labs step below replaces. The final exam step
  // reads from it, so a row that was just refetched is read in its fresh
  // form (with the previous exam read carried over) and not the stale one.
  const currentByCode = new Map<string, CatalogCourseRow>();
  for (const [code, row] of existingByCode) {
    if (row.semester === semester) currentByCode.set(code, row);
  }

  if (codesToFetch.length > 0) {
    const fetchResults = await Promise.allSettled(
      codesToFetch.map((code) =>
        fetchCatalogCourse({ fetchImpl: fetch, catalogCode: code, semester, timeoutMs: CATALOG_FETCH_TIMEOUT_MS })
      ),
    );

    // A fresh Penn Labs row has no final exam data of its own, so the old
    // read is carried over, never wiped: Path@Penn is a separate source, and
    // a registrar refetch says nothing about whether the exam times changed.
    // Only a read for the same semester is carried (another term's exam
    // times are worse than none, like another term's rooms).
    const rowsToUpsert = fetchResults
      .filter((result): result is PromiseFulfilledResult<Awaited<ReturnType<typeof fetchCatalogCourse>>> =>
        result.status === "fulfilled" && result.value !== undefined
      )
      .map((result) => {
        const fresh = result.value!;
        const previous = existingByCode.get(fresh.catalogCode);
        return previous !== undefined && previous.semester === fresh.semester && previous.finalExams !== undefined
          ? withFinalExams(fresh, previous.finalExams)
          : fresh;
      });
    await Promise.allSettled(rowsToUpsert.map((row) => upsertCatalogCourse(serviceClient, row)));
    for (const row of rowsToUpsert) {
      if (row.semester === semester) currentByCode.set(row.catalogCode, row);
    }

    const failedCount = codesToFetch.length - rowsToUpsert.length;
    if (failedCount > 0) {
      console.error(`sync: catalog refresh had ${failedCount}/${codesToFetch.length} failure(s)`);
    }
  }

  // A course can list ~30 sections, and each is one Path@Penn request, so
  // waiting for the exam read here could add many seconds to the manifest
  // reply the phone is waiting on (the phone has given up on slow manifests
  // before; see CLAUDE.md, "manifest failed"). The read is handed to the
  // runtime to finish after the response instead: the rows it writes are
  // served from the next manifest call, at most an hour later. Without
  // `EdgeRuntime` (the tests) it is simply awaited.
  const examRead = refreshFinalExams(serviceClient, uniqueCodes, currentByCode, semester, now)
    .catch((error) => console.error("sync: final exam refresh failed", error instanceof Error ? error.message : error));
  if (typeof EdgeRuntime !== "undefined" && typeof EdgeRuntime.waitUntil === "function") {
    EdgeRuntime.waitUntil(examRead);
  } else {
    await examRead;
  }
}

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void } | undefined;

/**
 * Reads Path@Penn's final exam times for the courses whose last read is
 * missing or (inside exam season) older than 12 hours, at most
 * `MAX_FINAL_EXAM_READS_PER_MANIFEST` per manifest call, and writes them
 * into each row's components (`withFinalExams`; no new column). Best effort
 * in the strictest sense: it never throws, a failed read keeps the previous
 * value untouched, and failures are only logged as a count, because a
 * missing exam time degrades `ask` to "not known" and must never cost a
 * student their manifest. A read that matched none of the row's Penn Labs
 * sections stores nothing and so is attempted again next call; the cap keeps
 * that bounded.
 */
async function refreshFinalExams(
  serviceClient: SupabaseClient,
  uniqueCodes: string[],
  currentByCode: Map<string, CatalogCourseRow>,
  semester: string,
  now: Date,
): Promise<void> {
  try {
    // Fairness: a course that cannot be read stores no read, so without
    // memory the same few unreadable courses would be "never read" on every
    // call and take every slot, at about 49 requests each, for ever. A failed
    // attempt is remembered beside the read (`finalExamsAttempt`, 24 hours
    // when Path@Penn listed no section at all, one hour otherwise), and the
    // slots go to never-read courses in an order that changes each UTC hour,
    // then to the oldest reads.
    const due = uniqueCodes.filter((code) => {
      const row = currentByCode.get(code);
      return row !== undefined && row.components.length > 0 &&
        finalExamsDue(row.finalExams, row.finalExamsAttempt, now);
    });
    const codes = pickFinalExamReads(
      due.map((code) => ({ code, read: currentByCode.get(code)!.finalExams })),
      now,
      MAX_FINAL_EXAM_READS_PER_MANIFEST,
    );
    if (codes.length === 0) return;

    const missReasons = new Map<string, "search-failed" | "no-section">();
    const reads = await Promise.allSettled(
      codes.map((code) =>
        fetchFinalExams({
          fetchImpl: fetch,
          catalogCode: code,
          semester,
          timeoutMs: FINAL_EXAM_FETCH_TIMEOUT_MS,
          onMiss: (reason) => missReasons.set(code, reason),
        })
      ),
    );
    let failed = 0;
    const writes: Promise<unknown>[] = [];
    reads.forEach((result, index) => {
      const code = codes[index];
      const row = currentByCode.get(code);
      if (row === undefined) {
        failed += 1;
        return;
      }
      const read = result.status === "fulfilled" ? result.value : undefined;
      // A failed read, or one that matched none of the row's Penn Labs
      // sections, keeps whatever the row already holds and only records the
      // attempt, so the course steps back instead of retrying next call.
      let toWrite: CatalogCourseRow;
      if (read !== undefined) {
        // Did the read hold any section the row's Penn Labs components list?
        // (Asked of the row with its old read removed, because a merge with
        // the old read would otherwise make an empty match look stored.)
        const matched = withFinalExams({ ...row, finalExams: undefined }, read).finalExams !== undefined;
        if (matched) toWrite = withFinalExams(row, read);
        else {
          failed += 1;
          toWrite = withFinalExamsAttempt(row, { at: now.toISOString(), noSections: true });
        }
      } else {
        failed += 1;
        toWrite = withFinalExamsAttempt(row, { at: now.toISOString(), noSections: missReasons.get(code) === "no-section" });
      }
      writes.push(upsertCatalogCourse(serviceClient, toWrite).catch(() => {
        failed += 1;
      }));
    });
    await Promise.allSettled(writes);
    if (failed > 0) console.error(`sync: final exam refresh had ${failed}/${codes.length} failure(s)`);
  } catch {
    console.error("sync: final exam refresh failed");
  }
}

/** The request's `client` and, for a manifest, `acceptsKinds`. Failures
 * become 400s here rather than reaching the generic handler (a
 * `ManifestValidationError` thrown from the older validators surfaces as a
 * 500 today; that is pre-existing and left alone so shipped clients see no
 * change). */
function parseClientFields(
  body: Record<string, unknown>,
): { client: SyncClient; acceptsKinds: string[]; factsSince: number } {
  try {
    return {
      client: parseSyncClient(body["client"]),
      acceptsKinds: parseAcceptsKinds(body["acceptsKinds"]),
      // Read for every action so a malformed value is a 400 up front; only
      // the manifest uses it.
      factsSince: parseFactsSince(body["factsSince"]),
    };
  } catch (err) {
    if (err instanceof ManifestValidationError) throw new HttpError(400, "bad_request", err.message);
    throw err;
  }
}

async function handleManifest(
  serviceClient: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  acceptsKinds: string[],
  factsSince: number,
): Promise<ManifestResult> {
  const rawCourses = body["courses"];
  const rawStubs = body["documents"];
  if (!Array.isArray(rawCourses) || !Array.isArray(rawStubs)) {
    throw new HttpError(400, "bad_request", "manifest action requires \"courses\" and \"documents\" arrays");
  }
  if (rawCourses.length > MAX_MANIFEST_COURSES) {
    throw new HttpError(400, "bad_request", `at most ${MAX_MANIFEST_COURSES} courses per manifest call`);
  }

  const courses: CourseSummaryWire[] = rawCourses.map(validateCourse);
  const stubs: DocumentStub[] = rawStubs.map(validateDocumentStub);

  await upsertCourses(serviceClient, courses);
  await upsertEnrollments(serviceClient, userId, courses);
  await refreshCatalog(serviceClient, courses);

  const courseIDs = courses.map((course) => course.courseID);
  const now = new Date();
  const liveRows = await selectLiveDocumentsForCourses(serviceClient, courseIDs, now);
  // Capability-gated kinds (`file`) are withheld from both `download` and
  // `serverManifest` unless the client listed them in `acceptsKinds`; see
  // `filterByAcceptedKinds`. Absent `acceptsKinds` is every shipped phone.
  const liveWireDocs = filterByAcceptedKinds(liveRows.map(documentRowToWire), acceptsKinds);

  // Window kinds are capped in `download` only; `serverManifest` lists them
  // all (see `diffManifest`).
  const { download, serverManifest } = diffManifest(stubs, liveWireDocs, {
    maxWindowPerCourse: MAX_WINDOW_DOWNLOAD_PER_COURSE,
  });

  const courseFreshnessRows = await selectCoursesByIDs(serviceClient, courseIDs);
  const coursesFresh = freshCourses(
    courseFreshnessRows.map((row) => ({ courseID: row.course_id, lastFullSyncAt: row.last_full_sync_at })),
    now,
  );

  // Read after `refreshCatalog` above so a `catalog_code` link (or a fresh
  // Penn Labs fetch) made by *this* call is already reflected here -- a
  // student's very first sync for a newly-added course shouldn't have to
  // wait for a second manifest call before its meeting times show up.
  //
  // The catalog is an enrichment, not part of the manifest exchange the
  // rest of this function and the upload it gates depend on -- so a
  // failure here (a bad `catalog_courses` row shaped in a way
  // `catalogEntryWire` doesn't expect, a transient Postgres error) must
  // never fail the whole manifest call the way it did before this change
  // (a live 500 on every sync for a course with a legacy row, see
  // PROTOCOL.md). Logging only `message`, never the row itself, keeps a
  // student's own catalog/course data out of the function logs.
  let catalog: CatalogEntryWire[] = [];
  try {
    catalog = await selectCatalogEntriesForCourses(serviceClient, courseIDs, academicSemester(new Date()));
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("sync: catalog entries failed", message);
  }

  // Same enrichment-not-exchange posture as the catalog read just above,
  // and for the same reason: a course's extracted profile (or a failure to
  // read it) must never turn an otherwise-successful manifest call into a
  // 500. `courseIDs` is already the caller's own enrolled-this-call list
  // (see `upsertEnrollments` above), so no further enrollment check is
  // needed here -- this mirrors `selectCatalogEntriesForCourses`'s own
  // trust of `courseIDs` for the identical reason.
  let profiles: CourseProfileWire[] = [];
  try {
    profiles = await selectProfileWiresForCourses(serviceClient, courseIDs);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("sync: profile wires failed", message);
  }

  // Facts are the third enrichment, with the same posture and the same
  // reason: a failed read (the table not migrated yet, a transient error)
  // degrades to "no facts this time" and an unmoved cursor, never a 500 on
  // the exchange. Logs the message only, never a row.
  let facts: CourseFactWire[] = [];
  let factsCursor = factsSince;
  try {
    ({ facts, factsCursor } = await selectFactWiresForCourses(serviceClient, courseIDs, factsSince));
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    console.error("sync: facts failed", message);
  }

  return { coursesFresh, serverManifest, download, catalog, profiles, facts, factsCursor };
}

async function handleUpload(
  serviceClient: SupabaseClient,
  userId: string,
  body: Record<string, unknown>,
  client: SyncClient,
): Promise<UploadResult> {
  const rawDocuments = body["documents"];
  const rawFullySynced = body["fullySyncedCourses"];
  if (!Array.isArray(rawDocuments) || !Array.isArray(rawFullySynced)) {
    throw new HttpError(
      400,
      "bad_request",
      "upload action requires \"documents\" and \"fullySyncedCourses\" arrays",
    );
  }
  if (rawDocuments.length > MAX_UPLOAD_DOCUMENTS) {
    throw new HttpError(400, "bad_request", `at most ${MAX_UPLOAD_DOCUMENTS} documents per upload call`);
  }
  // `links` is optional -- older clients, and any call with nothing new to
  // report, simply omit it rather than sending `[]` every time.
  const rawLinks = body["links"];
  if (rawLinks !== undefined && !Array.isArray(rawLinks)) {
    throw new HttpError(400, "bad_request", "\"links\" must be an array when present");
  }
  if (Array.isArray(rawLinks) && rawLinks.length > MAX_UPLOAD_LINKS) {
    throw new HttpError(400, "bad_request", `at most ${MAX_UPLOAD_LINKS} links per upload call`);
  }

  // One bad document (an announcement with an empty title or an image-only
  // body) is reported in `rejected` and the rest of the batch goes through;
  // see `validateDocuments`. A rejected document touches nothing below: its
  // course is not "affected" by it, it is not upserted, and the ids the
  // client lists in `fullySyncedCourses` are the client's, unchanged, so a
  // rejected id is neither added to nor removed from the gone computation.
  const { documents, rejected } = validateDocuments(rawDocuments);
  const fullySyncedCourses = rawFullySynced.map(validateFullySyncedCourse);
  const links: LinkWire[] = Array.isArray(rawLinks) ? rawLinks.map(validateLink) : [];

  const affectedCourseIDs = new Set<string>();
  for (const doc of documents) affectedCourseIDs.add(doc.courseID);
  for (const course of fullySyncedCourses) affectedCourseIDs.add(course.courseID);
  for (const link of links) affectedCourseIDs.add(link.courseID);

  // Enrollment is asserted by the client at the manifest step (see
  // PROTOCOL.md's "Limitations" section), but the upload step still
  // checks the caller has *some* enrollment row for every course it is
  // about to write material for or mark documents gone/stale in -- a
  // client that skipped the manifest call entirely, or that lists a
  // course id it was never enrolled in, is refused here rather than
  // silently accepted.
  const enrolledCourseIDs = await selectEnrolledCourseIDs(serviceClient, userId);
  for (const courseID of affectedCourseIDs) {
    if (!enrolledCourseIDs.has(courseID)) {
      throw new HttpError(403, "not_enrolled", `not enrolled in course ${courseID}`);
    }
  }

  // Snapshot the live (id -> contentHash) and (id -> kind) state for every
  // affected course *before* this call's writes land, so
  // `profileStaleCourses` below can tell what actually changed. Taken
  // before `upsertDocuments`/gone-marking on purpose -- diffing against a
  // state already mutated by this same request would compare a value
  // against itself for every document this call touches.
  const now = new Date();
  const beforeRows = await selectLiveDocumentSnapshots(serviceClient, [...affectedCourseIDs], now);
  const beforeHashByID = new Map<string, string>();
  const kindByID = new Map<string, DocumentKind>();
  for (const row of beforeRows) {
    beforeHashByID.set(row.id, row.content_hash);
    kindByID.set(row.id, row.kind);
  }
  for (const doc of documents) {
    kindByID.set(doc.id, doc.kind);
  }

  await upsertDocuments(serviceClient, documents, client);

  // Which courses just received eligible material that is new or changed,
  // decided from the same before-snapshot the profile staleness uses.
  // Computed here, after the upsert has succeeded and before anything else
  // can throw, but only ACTED on at the very end (below), so a failure
  // anywhere in the rest of the upload can never leave extraction running
  // for a request that answered 500.
  const factCourseIDs = new Set<string>();
  for (const doc of documents) {
    if (FACT_ELIGIBLE_KINDS.includes(doc.kind) && beforeHashByID.get(doc.id) !== doc.contentHash) {
      factCourseIDs.add(doc.courseID);
    }
  }

  const nowFullySyncedCourseIDs: string[] = [];
  for (const course of fullySyncedCourses) {
    // A phone's complete set only speaks for the rows a phone collected;
    // the extension's speaks for all of them (`retirableCollector`).
    const liveIDsNow = await selectLiveDocumentIDsForCourse(
      serviceClient,
      course.courseID,
      retirableCollector(client),
      reportListsFiles(course.documentIDs),
    );
    const idsToMarkGone = goneIDs(liveIDsNow, course.documentIDs);
    await markDocumentsGone(serviceClient, idsToMarkGone);
    nowFullySyncedCourseIDs.push(course.courseID);
  }
  await setLastFullSyncNow(serviceClient, nowFullySyncedCourseIDs);

  const afterRows = await selectLiveDocumentSnapshots(serviceClient, [...affectedCourseIDs], now);
  const afterHashByID = new Map<string, string>();
  for (const row of afterRows) {
    afterHashByID.set(row.id, row.content_hash);
    kindByID.set(row.id, row.kind);
  }

  const staleCourseIDs = profileStaleCourses(beforeHashByID, afterHashByID, (id) => kindByID.get(id));
  await setProfileStale(serviceClient, [...staleCourseIDs]);

  // Course info (Canvas code, own URL, resolved catalog code) for every
  // affected course -- needed both to score this call's `links` into
  // `course_websites` candidates and, below, to decide `websitesPending`.
  // One query serves both, fetched even when `links` is empty because
  // `websitesPending` still has to reflect documents/fullySyncedCourses-
  // only calls.
  const courseInfoByID = new Map(
    (await selectCoursesForDiscovery(serviceClient, [...affectedCourseIDs])).map((info) => [info.courseID, info]),
  );

  if (links.length > 0) {
    const newCandidates: NewCourseWebsiteCandidate[] = [];
    for (const link of links) {
      const info = courseInfoByID.get(link.courseID);
      // Canvas rich content links are almost always already absolute; the
      // course's own Canvas URL is used only as the base for the rare
      // relative one, since `LinkWire` carries no page URL of its own (see
      // `_shared/manifest.ts`'s `LinkWire` comment).
      const candidate = candidateFromLink({
        href: link.href,
        text: link.text,
        origin: info?.url ?? "https://canvas.upenn.edu/",
        courseCode: info?.code ?? "",
      });
      if (!candidate) continue;
      newCandidates.push({
        courseID: link.courseID,
        url: candidate.url,
        source: candidate.source,
        confidence: candidate.confidence,
        anchorText: link.text.length > 0 ? link.text : undefined,
      });
    }
    await upsertCourseWebsiteCandidates(serviceClient, newCandidates);
  }

  const websitesPending = await computeWebsitesPending(serviceClient, [...affectedCourseIDs], courseInfoByID);

  scheduleFactExtraction(serviceClient, [...factCourseIDs]);

  return { accepted: documents.length, rejected, profileStale: [...staleCourseIDs], websitesPending };
}

/**
 * `websitesPending` in the upload response: the affected courses that
 * don't yet have a website verified within the last week, and are worth a
 * `discover-websites` call because there's a candidate waiting or the
 * course is CIS/CIT (see `_shared/websites.ts`'s `websitesPendingCourses`
 * for the exact rule -- this function is only the database read that
 * feeds it). Fetched *after* this call's own candidate upserts above, so
 * a link scored just now already counts toward `hasCandidate`.
 */
async function computeWebsitesPending(
  serviceClient: SupabaseClient,
  courseIDs: string[],
  courseInfoByID: Map<string, { catalogCode: string | null }>,
): Promise<string[]> {
  if (courseIDs.length === 0) return [];

  const websiteRows = await selectCourseWebsites(serviceClient, courseIDs);
  const rowsByCourseID = new Map<string, typeof websiteRows>();
  for (const row of websiteRows) {
    const existing = rowsByCourseID.get(row.courseID);
    if (existing) {
      existing.push(row);
    } else {
      rowsByCourseID.set(row.courseID, [row]);
    }
  }

  const now = new Date();
  const inputs = courseIDs.map((courseID) => {
    const rows = rowsByCourseID.get(courseID) ?? [];
    return {
      courseID,
      hasCandidate: rows.length > 0,
      recentlyVerified: rows.some(
        (row) => row.status === "verified" && !olderThan(row.verifiedAt, now, SEVEN_DAYS_MS),
      ),
      catalogCode: courseInfoByID.get(courseID)?.catalogCode ?? undefined,
    };
  });

  return websitesPendingCourses(inputs);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  try {
    // The Chrome extension calls this function and never sends the version
    // header, so only a present-and-below-floor header is refused here;
    // never the "header required" switch (headerOptional).
    await enforceMinimumVersion(req, { headerOptional: true });

    if (req.method !== "POST") {
      throw new HttpError(405, "method_not_allowed", "sync only accepts POST");
    }

    const { userId, deviceOwnerLinked, serviceClient } = await requireUser(req);
    const body = await readJSON<Record<string, unknown>>(req);
    const action = body["action"];
    const { client, acceptsKinds, factsSince } = parseClientFields(body);

    // The extension pairs before it syncs, so it is one student with the
    // phone. An unpaired caller claiming to be the extension would
    // otherwise become a second, separate student with its own pool of
    // enrollments and quota. This cannot prove the caller really is the
    // extension (PROTOCOL.md, Limitations); it only refuses the unpaired.
    if (client === "extension" && !deviceOwnerLinked) {
      throw new HttpError(403, "not_paired", "the extension must be paired with a phone before it syncs");
    }

    if (action === "manifest") {
      const result = await handleManifest(serviceClient, userId, body, acceptsKinds, factsSince);
      return json(200, result);
    }

    if (action === "upload") {
      const result = await handleUpload(serviceClient, userId, body, client);
      return json(200, result);
    }

    throw new HttpError(400, "bad_request", `unknown action "${String(action)}"`);
  } catch (err) {
    if (err instanceof HttpError) {
      // Deliberately never logs the request body: per the brief, document
      // text, titles and user ids beyond a bare count must never appear
      // in logs, and the simplest way to guarantee that is for the error
      // path to only ever touch the error's own code/message/status.
      console.error(`sync error: ${err.code} (${err.status})`);
      return errorResponse(err.code, err.message, err.status);
    }
    console.error("sync error: unexpected", err instanceof Error ? err.message : String(err));
    return errorResponse("internal_error", "unexpected server error", 500);
  }
});
