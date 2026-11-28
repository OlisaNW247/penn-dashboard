import Foundation

/// JavaScript BODIES for `WKWebView.callAsyncJavaScript(_:arguments:in:contentWorld:)`,
/// run on a `https://penncoursereview.com` document (same origin, so the
/// session cookie goes with each fetch and CORS never applies). Like
/// `PathScripts`, each is the body of an async function and returns a JSON
/// string, and each rebuilds its answer from an allowlist: the course payload
/// also holds per-person data and the account answer holds the student's
/// PennKey and name, none of which may reach Swift. The `courses` script never
/// names the per-person object at all, which `CourseReviewTests` pins.
public enum PCRScripts {
    /// The status of `/accounts/me/` and nothing else: the body is the
    /// student's PennKey and name and is never read.
    public static let signedIn: String = """
    try {
      var r = await fetch('/accounts/me/', { credentials: 'same-origin' });
      return JSON.stringify({ status: r.status });
    } catch (e) {
      return JSON.stringify({ status: 0 });
    }
    """

    /// Takes `codes`, an array of at most 15 codes like "CIS-1200".
    public static let courses: String = """
    var out = [];
    var list = Array.isArray(codes) ? codes.slice(0, 15) : [];
    var shape = /^[A-Z]{2,5}-[0-9]{3,4}[A-Z]?$/;
    var num = function (v) { return (typeof v === 'number' && isFinite(v)) ? v : null; };
    var str = function (v) { return (typeof v === 'string') ? v.slice(0, 200) : null; };
    var pause = function (ms) { return new Promise(function (resolve) { setTimeout(resolve, ms); }); };
    var names = {
      rCourseQuality: 'courseQuality',
      rInstructorQuality: 'instructorQuality',
      rDifficulty: 'difficulty',
      rWorkRequired: 'workRequired',
      rAmountLearned: 'amountLearned',
      rFinalEnrollment: 'finalEnrollment',
      rPercentOpen: 'percentOpen',
      rNumOpenings: 'numOpenings',
      rFilledInAdvReg: 'filledInAdvReg',
      rSemesterCount: 'semesterCount'
    };
    var pick = function (src) {
      var o = {};
      if (!src || typeof src !== 'object') { return o; }
      Object.keys(names).forEach(function (k) {
        var v = num(src[k]);
        if (v !== null) { o[names[k]] = v; }
      });
      return o;
    };
    var strings = function (arr) {
      var o = [];
      if (!Array.isArray(arr)) { return o; }
      arr.slice(0, 40).forEach(function (v) { var s = str(v); if (s) { o.push(s); } });
      return o;
    };
    var historical = function (arr) {
      var o = [];
      if (!Array.isArray(arr)) { return o; }
      arr.slice(0, 40).forEach(function (h) { if (h && typeof h === 'object') { var s = str(h.full_code); if (s) { o.push(s); } } });
      return o;
    };
    var curve = function (arr) {
      var o = [];
      if (!Array.isArray(arr)) { return null; }
      arr.slice(0, 120).forEach(function (p) {
        if (Array.isArray(p) && p.length === 2 && num(p[0]) !== null && num(p[1]) !== null) { o.push([p[0], p[1]]); }
      });
      return o.length ? o : null;
    };
    for (var i = 0; i < list.length; i++) {
      var code = list[i];
      if (typeof code !== 'string' || !shape.test(code)) { continue; }
      if (i > 0) { await pause(150); }
      try {
        var r = await fetch('/api/review/course/' + encodeURIComponent(code), { credentials: 'same-origin' });
        if (r.status === 403) { return JSON.stringify({ signedOut: true, results: out }); }
        if (r.status === 404) { out.push({ requested: code, missing: true }); continue; }
        if (r.status !== 200) { out.push({ requested: code, error: r.status }); continue; }
        var d = await r.json();
        var item = {
          requested: code,
          code: str(d.code),
          name: str(d.name),
          aliases: strings(d.aliases),
          historical_codes: historical(d.historical_codes),
          latest_semester: str(d.latest_semester),
          num_semesters: num(d.num_semesters),
          num_sections: num(d.num_sections),
          num_sections_recent: num(d.num_sections_recent),
          registration_metrics: d.registration_metrics === true,
          average: pick(d.average_reviews),
          recent: pick(d.recent_reviews)
        };
        if (item.registration_metrics) {
          try {
            var pr = await fetch('/api/review/course_plots/' + encodeURIComponent(code), { credentials: 'same-origin' });
            if (pr.status === 200) {
              var pd = await pr.json();
              var ap = (pd && pd.average_plots) || {};
              item.plots = { percentOpen: curve(ap.percent_open_plot), demand: curve(ap.pca_demand_plot) };
            }
          } catch (pe) { }
        }
        out.push(item);
      } catch (e) {
        out.push({ requested: code, error: 0 });
      }
    }
    return JSON.stringify({ results: out });
    """
}
