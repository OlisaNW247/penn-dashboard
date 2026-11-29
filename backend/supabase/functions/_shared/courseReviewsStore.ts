// The database access for `course-reviews`, behind a small interface so the
// handler is tested against memory (the `sweeperWake.ts` split).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.115.0";
import { mergeUpload, type ReviewRow, type ReviewUpload, rowMatches, shouldKeepExisting } from "./courseReviews.ts";

export interface CourseReviewStore {
  /** Rows whose code or aliases match any of `codes` (valid, normalized codes). */
  findByCodes(codes: string[]): Promise<ReviewRow[]>;
  /** Upserts by canonical code, merging aliases and counting the upload. Data only fills a missing or stale row (`shouldKeepExisting`). */
  upsert(up: ReviewUpload, now: Date): Promise<"stored" | "kept">;
  /** Adds `by` to the user's count for `day` (YYYY-MM-DD) and answers the new total. */
  bumpUploads(userId: string, day: string, by: number): Promise<number>;
}

export class MemoryCourseReviewStore implements CourseReviewStore {
  rows = new Map<string, ReviewRow>();
  counts = new Map<string, number>();
  findByCodes(codes: string[]): Promise<ReviewRow[]> {
    return Promise.resolve([...this.rows.values()].filter((r) => codes.some((c) => rowMatches(r, c))));
  }
  upsert(up: ReviewUpload, now: Date): Promise<"stored" | "kept"> {
    const existing = this.rows.get(up.code) ?? null;
    if (shouldKeepExisting(existing, up, now)) return Promise.resolve("kept");
    this.rows.set(up.code, mergeUpload(existing, up, now));
    return Promise.resolve("stored");
  }
  bumpUploads(userId: string, day: string, by: number): Promise<number> {
    const key = `${userId}|${day}`;
    const n = (this.counts.get(key) ?? 0) + by;
    this.counts.set(key, n);
    return Promise.resolve(n);
  }
}

export class PostgrestCourseReviewStore implements CourseReviewStore {
  constructor(private readonly client: SupabaseClient) {}

  async findByCodes(codes: string[]): Promise<ReviewRow[]> {
    if (codes.length === 0) return [];
    // Codes are regex-validated upstream (letters, digits, one dash), so they
    // are safe inside the filter string.
    const list = codes.join(",");
    const { data, error } = await this.client
      .from("course_reviews")
      .select("*")
      .or(`code.in.(${list}),aliases.ov.{${list}}`);
    if (error) throw error;
    return (data ?? []) as ReviewRow[];
  }

  async upsert(up: ReviewUpload, now: Date): Promise<"stored" | "kept"> {
    const { data, error } = await this.client.from("course_reviews").select("*").eq("code", up.code).maybeSingle();
    if (error) throw error;
    const existing = (data ?? null) as ReviewRow | null;
    if (shouldKeepExisting(existing, up, now)) return "kept";
    const { error: writeError } = await this.client.from("course_reviews").upsert(mergeUpload(existing, up, now), { onConflict: "code" });
    if (writeError) throw writeError;
    return "stored";
  }

  async bumpUploads(userId: string, day: string, by: number): Promise<number> {
    const { data, error } = await this.client.rpc("bump_course_review_uploads", { p_user: userId, p_day: day, p_by: by });
    if (error) throw error;
    return Number(data ?? 0);
  }
}
