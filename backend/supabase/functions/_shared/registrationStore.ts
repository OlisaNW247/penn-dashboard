// The database access for `registration`, behind a small interface so the
// handler is tested against memory (the `courseReviewsStore.ts` split).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.115.0";
import { normalizeStoredSections, type RegisteredRow, type TermSection, type TermSectionsStoredRow } from "./termSections.ts";

export interface RegistrationStore {
  /** Replaces ALL of the user's rows with `rows` (an empty list clears them). */
  replaceRows(userId: string, rows: RegisteredRow[]): Promise<void>;
  deleteRows(userId: string): Promise<void>;
  /** Stored section lists for the given (catalog code, term) pairs. */
  findSections(pairs: Array<{ catalogCode: string; term: string }>): Promise<TermSectionsStoredRow[]>;
  upsertSections(catalogCode: string, term: string, sections: TermSection[], now: Date): Promise<void>;
  /** Adds one to the user's put count for `day` (YYYY-MM-DD) and answers the new total. */
  bumpPuts(userId: string, day: string): Promise<number>;
}

export class MemoryRegistrationStore implements RegistrationStore {
  rows = new Map<string, RegisteredRow[]>();
  sections = new Map<string, TermSectionsStoredRow>();
  counts = new Map<string, number>();
  replaceRows(userId: string, rows: RegisteredRow[]): Promise<void> {
    this.rows.set(userId, rows);
    return Promise.resolve();
  }
  deleteRows(userId: string): Promise<void> {
    this.rows.delete(userId);
    return Promise.resolve();
  }
  findSections(pairs: Array<{ catalogCode: string; term: string }>): Promise<TermSectionsStoredRow[]> {
    const out: TermSectionsStoredRow[] = [];
    for (const p of pairs) {
      const row = this.sections.get(`${p.catalogCode}|${p.term}`);
      if (row) out.push(row);
    }
    return Promise.resolve(out);
  }
  upsertSections(catalogCode: string, term: string, sections: TermSection[], now: Date): Promise<void> {
    this.sections.set(`${catalogCode}|${term}`, { catalogCode, term, sections, fetchedAt: now.toISOString() });
    return Promise.resolve();
  }
  bumpPuts(userId: string, day: string): Promise<number> {
    const key = `${userId}|${day}`;
    const n = (this.counts.get(key) ?? 0) + 1;
    this.counts.set(key, n);
    return Promise.resolve(n);
  }
}

export class PostgrestRegistrationStore implements RegistrationStore {
  constructor(private readonly client: SupabaseClient) {}

  async replaceRows(userId: string, rows: RegisteredRow[]): Promise<void> {
    // One RPC so the delete and the insert are one transaction: a failure
    // between them must not leave a student with no registration at all.
    const payload = rows.map((r) => ({
      term: r.term,
      course_code: r.courseCode,
      section_ref: r.sectionRef,
      section_no: r.sectionNo,
      activity: r.activity,
    }));
    const { error } = await this.client.rpc("replace_registered_sections", { p_user: userId, p_rows: payload });
    if (error) throw error;
  }

  async deleteRows(userId: string): Promise<void> {
    const { error } = await this.client.from("registered_sections").delete().eq("user_id", userId);
    if (error) throw error;
  }

  async findSections(pairs: Array<{ catalogCode: string; term: string }>): Promise<TermSectionsStoredRow[]> {
    if (pairs.length === 0) return [];
    const codes = [...new Set(pairs.map((p) => p.catalogCode))];
    const terms = [...new Set(pairs.map((p) => p.term))];
    const { data, error } = await this.client.from("term_sections").select("*").in("catalog_code", codes).in("term", terms);
    if (error) throw error;
    const wanted = new Set(pairs.map((p) => `${p.catalogCode}|${p.term}`));
    const out: TermSectionsStoredRow[] = [];
    for (const row of (data ?? []) as Array<Record<string, unknown>>) {
      const code = String(row["catalog_code"]);
      const term = String(row["term"]);
      if (!wanted.has(`${code}|${term}`)) continue;
      out.push({ catalogCode: code, term, sections: normalizeStoredSections(row["sections"]), fetchedAt: String(row["fetched_at"]) });
    }
    return out;
  }

  async upsertSections(catalogCode: string, term: string, sections: TermSection[], now: Date): Promise<void> {
    const { error } = await this.client
      .from("term_sections")
      .upsert({ catalog_code: catalogCode, term, sections, fetched_at: now.toISOString() }, { onConflict: "catalog_code,term" });
    if (error) throw error;
  }

  async bumpPuts(userId: string, day: string): Promise<number> {
    const { data, error } = await this.client.rpc("bump_registration_puts", { p_user: userId, p_day: day });
    if (error) throw error;
    return Number(data ?? 0);
  }
}
