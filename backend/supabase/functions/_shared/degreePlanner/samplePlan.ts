// What the planner takes from a published plan of study (planGrid.ts), and
// where the plan file comes from.
//
// A grid is ADVICE about one catalog year and one typical student (the CIS
// advising page itself shows two starting paths), so it only ever becomes an
// ordering preference: which of two courses the schedule should reach first,
// which season a course tends to be taken in, and, when the student named no
// load, roughly how heavy each term tends to be. It never adds a course, never
// makes a requirement, and never overrides a hard rule (prerequisites, load
// caps, registered terms, the senior project pair, summers); the scheduler
// takes the grid-shaped schedule only when it is no worse than the plain one.
// No grid, or a grid that reads badly, is the planner exactly as it was.

import type { Season } from "./types.ts";
import type { SamplePlan } from "./planGrid.ts";

export interface GridSpot {
  /** Position in the grid counting fall and spring terms only; a summer term
   *  sits half a step after the term before it. Lower is earlier. */
  g: number;
  season: Season;
}

export interface SampleHints {
  /** Canonical course key -> where the grid first names it. */
  spots: Map<string, GridSpot>;
  /** The grid's unit count per fall/spring term, by position; null entries
   *  where the page gave none. Only present when exactly one grid applies. */
  units: (number | null)[] | null;
  /** How many fall/spring terms of the grid the student has already lived
   *  through, so grid position `shift` is their next term. */
  shift: number;
}

/** Fall and spring term codes (summers are 20) in `history` up to the current
 *  term: how far along the student is, which the grid is shifted by. A student
 *  who transferred in or started late is not the grid's student; the position
 *  is an estimate and the scheduler's no-worse rule covers a wrong one. */
export function gridShift(history: Record<string, string[]>, currentTerm: string): number {
  const seen = new Set<string>();
  for (const t of Object.keys(history)) {
    if (t <= currentTerm && !t.endsWith("20")) seen.add(t);
  }
  return Math.min(seen.size, 8);
}

export function buildSampleHints(
  plans: SamplePlan[],
  canon: (code: string) => string,
  history: Record<string, string[]>,
  currentTerm: string,
  degreeCount: number,
): SampleHints | null {
  if (plans.length === 0) return null;
  const spots = new Map<string, GridSpot>();
  let units: (number | null)[] | null = null;
  for (const plan of plans) {
    let g = -1;
    const own: (number | null)[] = [];
    for (const term of plan.terms) {
      let at: number;
      if (term.season === "summer") at = Math.max(g, 0) + 0.5;
      else {
        g += 1;
        at = g;
        own.push(term.cu);
      }
      const season = term.season;
      for (const row of term.rows) {
        for (const raw of row.codes ?? []) {
          const key = canon(raw);
          const known = spots.get(key);
          if (!known || at < known.g) spots.set(key, { g: at, season });
        }
      }
    }
    if (plans.length === 1 && degreeCount === 1) units = own;
  }
  if (spots.size === 0 && units === null) return null;
  return { spots, units, shift: gridShift(history, currentTerm) };
}
