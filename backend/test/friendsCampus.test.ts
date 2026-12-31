// The simulated campus (`scripts/friends-campus.ts`) at a size CI can afford:
// sixty invented students, two fixed seeds, the real handlers, and every
// invariant checked after every round. A violation here is either a server rule
// that broke or an oracle that is wrong, and the message names which rule.
import { strict as assert } from "node:assert";
import { runCampus } from "../scripts/friends-campus.ts";

for (const seed of [1, 2]) {
  Deno.test(`friends campus: 60 students, seed ${seed}, no invariant breaks`, async () => {
    const report = await runCampus({ seed, students: 60 });
    assert.deepStrictEqual(report.violations, []);
    for (const metrics of [report.metrics, report.noNudge, report.noSpent]) {
      assert.deepStrictEqual(Object.keys(metrics).sort(), [
        "behaviour",
        "enumerationSamples",
        "nameCheck",
        "oneSided",
        "opensUntilSeen",
        "requests",
        "rounds",
        "taps",
        "uploads",
      ]);
      assert.strictEqual(metrics.rounds.length, 8);
    }
    // The run is only worth something if it exercised what it claims to.
    assert.ok(report.metrics.enumerationSamples > 100);
    assert.ok(report.metrics.taps.sent > 0 && report.metrics.taps.waiting > 0 && report.metrics.taps.capped > 0);
    assert.ok(report.metrics.behaviour.suspended > 0 && report.metrics.behaviour.left > 0 && report.metrics.behaviour.blocks > 0);
    assert.ok(report.metrics.nameCheck.candidatesDecided > 0);
  });
}
