import Foundation

// Degree progress, v12. Path@Penn's advising page runs the audit itself; this
// app loads that page in a hidden WebView, lets the page sign in, and calls the
// page's own functions through `callAsyncJavaScript`. What follows is the
// contract on both sides of that bridge: the page addresses, the script bodies
// (which are the privacy boundary) and the lenient decoder for what they
// return. See docs/DEGREE_PROGRESS_V12_BUILD_SPEC.md, "The rewrite contract".

public enum PathPage {
    public static let host = "courses.upenn.edu"
    public static let homeURL = URL(string: "https://courses.upenn.edu/")!
    public static let authHost = "3scale-public-prod-path-authentication-anon.apps.k8s.upenn.edu"

    /// Where the student can see Penn's own audit. Path@Penn's advising page
    /// has no deep link, so this is the home page.
    public static let officialAuditURL = homeURL

    /// Cloudflare's interstitial titles. A hidden WebView that lands on one
    /// cannot proceed, and the caller should say so rather than wait.
    public static func looksLikeChallenge(title: String) -> Bool {
        let lowered = title.lowercased()
        return lowered.contains("just a moment") || lowered.contains("attention required")
    }
}

/// JavaScript BODIES for `WKWebView.callAsyncJavaScript(_:arguments:in:contentWorld:)`.
///
/// Each is the body of an async function: it may `await` and `return`, receives
/// its arguments as named variables, and returns a JSON string. These strings
/// are the privacy boundary of the feature. The student's record also holds an
/// id, an id proof, a first name, flags and per-term course lists, and the
/// audit response carries Penn's rendered HTML and a translator's debug trail;
/// none of that may reach Swift, so each script rebuilds its answer from an
/// allowlist instead of deleting what it dislikes. A denylist would pass
/// through whatever Penn adds next. The scripts avoid even naming the dropped
/// fields, which is what `PathBridgeTests` pins.
public enum PathScripts {
    /// Reports whether the page's three globals exist and whether sign-in has
    /// produced a token (a boolean only, never the token). Deliberately has no
    /// "page not ready" guard: it exists to say so.
    public static let readiness: String = """
    try {
      var pageReady = typeof sam !== "undefined" && typeof fose !== "undefined" && typeof foseDgwClient !== "undefined";
      var tokenReady = false;
      if (pageReady) { tokenReady = !!(sam.auth && sam.auth.token); }
      return JSON.stringify({ page: pageReady, token: tokenReady, title: String(document.title || "").slice(0, 80) });
    } catch (e) {
      return JSON.stringify({ page: false, token: false, title: "" });
    }
    """

    /// Opens the page's own sign-in popup, exactly as its Sign in button does,
    /// so the popup keeps its opener and can hand the token back.
    public static let openSignIn: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      var popup = window.open(sam.config.authURL, "sam-authenticate", sam.config.authWindowFeatures);
      return JSON.stringify({ opened: popup ? true : false });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// Copies the page's in-memory token into a cookie that outlives the app
    /// run (2026-12-12). Penn's own `saveToken` writes `samauthtoken` as a
    /// session cookie, which WebKit drops when the app quits, so every launch
    /// meant a fresh PennKey sign-in and often a Duo push. The token is read
    /// and written INSIDE the page and only the word "kept" comes back: the
    /// wrong fix is returning the token to Swift to park it in the Keychain,
    /// which breaks the rule that it never crosses into the app.
    public static let keepToken: String = """
    try {
      if (typeof sam === "undefined" || !sam.auth || !sam.auth.token) { return "none"; }
      document.cookie = "samauthtoken=" + encodeURIComponent(sam.auth.token) + "; max-age=82800; path=/; secure; samesite=lax";
      return "kept";
    } catch (e) {
      return "none";
    }
    """

    /// Lets Penn's own `restoreToken` read the kept cookie back into
    /// `sam.auth.token`. Answers only "restored" or "none".
    public static let restoreToken: String = """
    try {
      if (typeof sam === "undefined" || !sam.auth) { return "none"; }
      if (!sam.auth.token && typeof sam.auth.restoreToken === "function") { sam.auth.restoreToken(); }
      return sam.auth.token ? "restored" : "none";
    } catch (e) {
      return "none";
    }
    """

    /// Clears the token and its cookie. Run before the reload that follows an
    /// invalidation, or the dead token is restored again and again.
    public static let forgetToken: String = """
    try { if (typeof sam !== "undefined" && sam.auth) { sam.auth.clearToken(); } } catch (e) {}
    try { document.cookie = "samauthtoken=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/"; } catch (e) {}
    return "ok";
    """

    /// Penn's own keepalive call. Only "ok", "no-token" or "failed" comes
    /// back, never the response.
    public static let keepAlive: String = """
    try {
      if (typeof sam === "undefined" || !sam.auth || !sam.auth.token || !sam.cart || typeof sam.cart.read !== "function") { return "no-token"; }
      await sam.cart.read({ source: 'keepAlive' });
      return sam.auth.token ? "ok" : "no-token";
    } catch (e) {
      return (typeof sam !== "undefined" && sam.auth && sam.auth.token) ? "failed" : "no-token";
    }
    """

    /// The student's current curriculum entries, string fields only.
    ///
    /// `cur` is a history, not a list of current degrees. Each term's holder
    /// repeats every curriculum the student has ever had, and one that is over
    /// carries an `end_term`; the live ones carry none. Read off the owner's
    /// own record on 2026-11-10 (codes and terms only): a pre-college
    /// non-degree entry, the major he was admitted to (twice, with two end
    /// terms), the major he switched to, a second school's program, and a
    /// fragment with no major that holds only the concentration code. The
    /// first version of this script took every entry under the latest term,
    /// so the screen opened on a major he had left, offered a "no major, non
    /// degree" chip whose audit could only fail, and showed the old major
    /// twice.
    ///
    /// The rule now: under the latest term, an entry is current when it has
    /// no `end_term` or one later than that term. A current entry with no
    /// major is a fragment: its `conc` and `minor` are folded into the
    /// current entry of the same program, degree, college and level, which is
    /// the shape Penn's audit answers with (one degree, `conc` beside
    /// `major`). Identical entries are sent once.
    ///
    /// The wrong fixes were all filters on names ("drop anything called non
    /// degree", "prefer the entry that says computer science"): they fix one
    /// record and say nothing about the next student's. Penn's own page calls
    /// `foseStudentDataUtils.currentDegrees(...)` for this; its output has
    /// not been captured, so it is not called here, and when it has been it
    /// should replace this rule rather than sit beside it.
    public static let degrees: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      if (!sam.user.getProperty("pers")) { await sam.user.fetch(); }
      var rec = sam.user.getProperty("pers");
      if (!rec || !Array.isArray(rec.cur)) { return JSON.stringify({ error: "no record" }); }
      var bestTerm = "";
      var bestEntries = [];
      for (var i = 0; i < rec.cur.length; i++) {
        var holder = rec.cur[i];
        if (!holder || typeof holder !== "object") { continue; }
        for (var term in holder) {
          var entries = holder[term];
          if (Array.isArray(entries) && entries.length > 0 && String(term) > bestTerm) {
            bestTerm = String(term);
            bestEntries = entries;
          }
        }
      }
      var whole = [];
      var parts = [];
      for (var j = 0; j < bestEntries.length; j++) {
        var entry = bestEntries[j];
        if (!entry || typeof entry !== "object") { continue; }
        var strings = {};
        for (var key in entry) {
          if (typeof entry[key] === "string") { strings[key] = entry[key]; }
        }
        var end = strings.end_term || "";
        if (end !== "" && end <= bestTerm) { continue; }
        if (strings.major) { whole.push(strings); } else { parts.push(strings); }
      }
      var same = function (a, b) {
        return (a.program || "") === (b.program || "") && (a.degc || "") === (b.degc || "")
          && (a.coll || "") === (b.coll || "") && (a.levl || "") === (b.levl || "");
      };
      var loose = [];
      for (var p = 0; p < parts.length; p++) {
        var home = null;
        for (var w = 0; w < whole.length; w++) {
          if (same(whole[w], parts[p])) { home = whole[w]; break; }
        }
        if (!home) { loose.push(parts[p]); continue; }
        if (parts[p].conc && !home.conc) { home.conc = parts[p].conc; }
        if (parts[p].minor && !home.minor) { home.minor = parts[p].minor; }
      }
      var kept = whole.length > 0 ? whole : loose;
      var out = [];
      var seen = {};
      for (var k = 0; k < kept.length; k++) {
        var names = Object.keys(kept[k]).sort();
        var mark = "";
        for (var n = 0; n < names.length; n++) { mark += names[n] + "=" + kept[k][names[n]] + ";"; }
        if (!seen[mark]) { seen[mark] = true; out.push(kept[k]); }
      }
      return JSON.stringify({ term: bestTerm, degrees: out });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// Runs one audit for the given `degreeInfo` and returns it cut down to the
    /// fields `PathAuditDecoder` reads. Argument: `degreeInfo`, an object of strings.
    ///
    /// **No sentence about a GPA or a grade leaves the page** (the privacy text
    /// promises neither is read). The allowlist passes free text (`label`,
    /// `details`, `infoText`) for every node, and Penn's audit has comment
    /// nodes such as "Minimum 2.0 Overall GPA met". A text is grade-related
    /// when its lowercase letter-runs include gpa, grade, grades or graded:
    /// a comment node with such a label is dropped whole, any other node's
    /// label is blanked, and such `details` / `infoText` are omitted. Whole
    /// words on purpose: "Undergraduate electives" must survive, which a
    /// substring test on "grad" would kill. The split regex has no backslash
    /// so the Swift string stays free of escapes.
    public static let audit: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      if (!sam.user.getProperty("pers")) { await sam.user.fetch(); }
      var sent = {};
      if (degreeInfo && typeof degreeInfo === "object") {
        for (var k in degreeInfo) {
          if (typeof degreeInfo[k] === "string") { sent[k] = degreeInfo[k]; }
        }
      }
      var result = await foseDgwClient.fetchStudentAudit({ method: "whatif", degree: sent, explain: false });
      if (!result || result.error) {
        return JSON.stringify({ error: String((result && result.error) || "no audit").slice(0, 120) });
      }
      var plainKeys = ["type", "id", "label", "completionPercent", "completionIconName", "courseCode", "title", "titleLong", "titleShort", "hours", "hoursCalculated", "membersNeeded", "coursesNeeded", "hoursNeeded", "details", "infoText", "seeBlockId"];
      var gradeWords = ["gpa", "grade", "grades", "graded"];
      var gradeRelated = function (text) {
        var words = String(text).toLowerCase().split(/[^a-z]+/);
        for (var g = 0; g < words.length; g++) {
          if (gradeWords.indexOf(words[g]) !== -1) { return true; }
        }
        return false;
      };
      var keepNode = function (node, depth) {
        var kept = {};
        for (var a = 0; a < plainKeys.length; a++) {
          var value = node[plainKeys[a]];
          if (typeof value === "string" || typeof value === "number") { kept[plainKeys[a]] = value; }
        }
        if (typeof kept.label === "string" && gradeRelated(kept.label)) {
          if (kept.type === "comment") { return null; }
          kept.label = "";
        }
        if (typeof kept.details === "string" && gradeRelated(kept.details)) { delete kept.details; }
        if (typeof kept.infoText === "string" && gradeRelated(kept.infoText)) { delete kept.infoText; }
        if (Array.isArray(node.members) && depth < 8) {
          var inner = [];
          for (var b = 0; b < node.members.length; b++) {
            var child = node.members[b];
            if (child && typeof child === "object") {
              var keptChild = keepNode(child, depth + 1);
              if (keptChild) { inner.push(keptChild); }
            }
          }
          kept.members = inner;
        }
        return kept;
      };
      var blocks = [];
      var rawBlocks = Array.isArray(result.blocks) ? result.blocks : [];
      for (var c = 0; c < rawBlocks.length; c++) {
        var block = rawBlocks[c];
        if (!block || typeof block !== "object") { continue; }
        var keptBlock = {};
        var blockKeys = ["id", "type", "title", "completionPercent"];
        for (var d = 0; d < blockKeys.length; d++) {
          var bv = block[blockKeys[d]];
          if (typeof bv === "string" || typeof bv === "number") { keptBlock[blockKeys[d]] = bv; }
        }
        var members = [];
        var request = block.courseReqCopy;
        if (request && Array.isArray(request.members)) {
          for (var e2 = 0; e2 < request.members.length; e2++) {
            var m = request.members[e2];
            if (m && typeof m === "object") {
              var keptMember = keepNode(m, 1);
              if (keptMember) { members.push(keptMember); }
            }
          }
        }
        keptBlock.courseReqCopy = { members: members };
        blocks.push(keptBlock);
      }
      var info = {};
      var infoSource = (result.degreeInfo && typeof result.degreeInfo === "object") ? result.degreeInfo : sent;
      for (var ik in infoSource) {
        if (typeof infoSource[ik] === "string") { info[ik] = infoSource[ik]; }
      }
      return JSON.stringify({ blocks: blocks, degreeInfo: info });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// Penn's program catalogue: code and title only.
    public static let programs: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      var response = await fose.serverAPI.call("programs-v2-list", { srcdb: fose.srcdb.getSelected().code, programsType: "" });
      var rows = [];
      var source = Array.isArray(response) ? response : ((response && Array.isArray(response.programs)) ? response.programs : []);
      for (var i = 0; i < source.length; i++) {
        var row = source[i];
        if (row && typeof row === "object") {
          rows.push({ code: String(row.code || ""), title: String(row.title || "") });
        }
      }
      return JSON.stringify({ programs: rows });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// One catalogue entry's codes, without its requirement template.
    /// Argument: `code`.
    public static let programInfo: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      var info = await fose.serverAPI.call("programs-v2-info", { srcdb: fose.srcdb.getSelected().code, programCode: code });
      if (!info || typeof info !== "object") { return JSON.stringify({ error: "no program" }); }
      return JSON.stringify({ program: {
        prog_code: String(info.prog_code || ""),
        prog_name: String(info.prog_name || ""),
        prog_type: String(info.prog_type || ""),
        levl_code: String(info.levl_code || ""),
        degc_code: String(info.degc_code || ""),
        majr_code: String(info.majr_code || ""),
        minr_code: String(info.minr_code || ""),
        conc_code: String(info.conc_code || ""),
        coll_code: String(info.coll_code || ""),
        sis_prog_code: String(info.sis_prog_code || ""),
        minor_sis_prog_codes: String(info.minor_sis_prog_codes || "")
      } });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// Which semester each course belongs to: course codes per term, and, from
    /// the registration record only, a section reference beside each code.
    ///
    /// Penn's audit names the courses but not their terms, so a semester table
    /// cannot be drawn from it. The terms are on the student's record, in two
    /// maps keyed by term code whose rows are strings joined with "|" (format
    /// read on 2026-11-11 with every letter and digit masked): the completed
    /// record puts the course code first, the registration record puts it
    /// second, after the section number. A registration row exists per
    /// section, so a course with a lecture and a recitation appears twice;
    /// each code is sent once per term.
    ///
    /// Two things cross from a row and nothing else: the course code, and
    /// (2026-12-20, `sections`, for the `registration` function) the row's
    /// first field, a section reference believed to be the section's CRN and
    /// not verified. The credit, the two letter fields and the row's proof
    /// string (the last field) are never copied out. The code has to look like
    /// one ("CIS 1200") and the reference has to be one to twelve letters or
    /// digits, or the row is skipped, so a row whose layout changed cannot
    /// leak a field this was not written for. A term keeps at most 40 rows.
    public static let history: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined" || typeof foseStudentDataUtils === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      if (!sam.user.getProperty("pers")) { await sam.user.fetch(); }
      var record = foseStudentDataUtils.samRecordSource();
      if (!record || typeof record.getProperty !== "function") { return JSON.stringify({ error: "no record" }); }
      var isTerm = /^[0-9]{6}$/;
      var isCourse = /^[A-Z]{2,5} [0-9]{3,4}[A-Z]?$/;
      var codesOf = function (map, index) {
        var out = {};
        if (!map || typeof map !== "object") { return out; }
        for (var term in map) {
          var rows = map[term];
          if (!isTerm.test(term) || !Array.isArray(rows)) { continue; }
          var list = [];
          var seen = {};
          for (var i = 0; i < rows.length; i++) {
            if (typeof rows[i] !== "string") { continue; }
            var code = String(rows[i].split("|")[index] || "").trim();
            if (!isCourse.test(code) || seen[code]) { continue; }
            seen[code] = true;
            list.push(code);
          }
          if (list.length > 0) { out[term] = list; }
        }
        return out;
      };
      var isRef = /^[0-9A-Za-z]{1,12}$/;
      var sectionsOf = function (map) {
        var out = {};
        if (!map || typeof map !== "object") { return out; }
        for (var term in map) {
          var rows = map[term];
          if (!isTerm.test(term) || !Array.isArray(rows)) { continue; }
          var list = [];
          var seen = {};
          for (var i = 0; i < rows.length; i++) {
            if (typeof rows[i] !== "string") { continue; }
            var parts = rows[i].split("|");
            var ref = String(parts[0] || "").trim();
            var code = String(parts[1] || "").trim();
            if (!isCourse.test(code) || !isRef.test(ref)) { continue; }
            var key = code + "#" + ref;
            if (seen[key]) { continue; }
            seen[key] = true;
            list.push({ code: code, ref: ref });
            if (list.length >= 40) { break; }
          }
          if (list.length > 0) { out[term] = list; }
        }
        return out;
      };
      return JSON.stringify({
        completed: codesOf(record.getProperty("hist"), 0),
        registered: codesOf(record.getProperty("reg"), 1),
        sections: sectionsOf(record.getProperty("reg"))
      });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// The page's five code-to-name maps, string entries only.
    public static let dictionaries: String = """
    if (typeof sam === "undefined" || typeof fose === "undefined") { return JSON.stringify({ error: "page not ready" }); }
    try {
      var all = await foseStudentDataUtils.dictionaries();
      var strings = function (map) {
        var out = {};
        if (map && typeof map === "object") {
          for (var k in map) {
            if (typeof map[k] === "string") { out[k] = map[k]; }
          }
        }
        return out;
      };
      return JSON.stringify({
        majors: strings(all && all.majors),
        degrees: strings(all && all.degrees),
        levels: strings(all && all.levels),
        colleges: strings(all && all.colleges),
        programs: strings(all && all.programs)
      });
    } catch (e) {
      return JSON.stringify({ error: String((e && e.message) || e).slice(0, 120) });
    }
    """

    /// Every script, for tests that must hold for all of them.
    public static var all: [String] {
        [readiness, openSignIn, degrees, audit, programs, programInfo, dictionaries, history]
    }
}

/// Lenient decoding of the JSON strings the scripts return. Nothing here
/// throws: a malformed or surprising answer is nil, empty or false, and the
/// caller reports "couldn't read path@penn".
public enum PathBridgeDecoder {
    public struct Readiness: Equatable, Sendable {
        public let page: Bool
        public let token: Bool
        public let title: String

        public init(page: Bool, token: Bool, title: String) {
            self.page = page
            self.token = token
            self.title = title
        }
    }

    private static func object(_ json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let dict = parsed as? [String: Any]
        else { return nil }
        return dict
    }

    private static func stringMap(_ value: Any?) -> [String: String] {
        var out: [String: String] = [:]
        guard let dict = value as? [String: Any] else { return out }
        for (key, entry) in dict {
            if let text = entry as? String { out[key] = text }
        }
        return out
    }

    public static func readiness(_ json: String) -> Readiness? {
        guard let root = object(json), let page = root["page"] as? Bool else { return nil }
        let token = (root["token"] as? Bool) ?? false
        let title = (root["title"] as? String) ?? ""
        return Readiness(page: page, token: token, title: title)
    }

    public static func opened(_ json: String) -> Bool {
        guard let root = object(json) else { return false }
        return (root["opened"] as? Bool) ?? false
    }

    public static func error(_ json: String) -> String? {
        guard let root = object(json), let message = root["error"] as? String, !message.isEmpty else { return nil }
        return message
    }

    public static func degrees(_ json: String) -> [StudentDegree] {
        guard let root = object(json), let entries = root["degrees"] as? [Any] else { return [] }
        var result: [StudentDegree] = []
        for entry in entries {
            let raw = stringMap(entry)
            guard let code = raw["degc"], !code.isEmpty else { continue }
            result.append(StudentDegree(raw: raw))
        }
        return result
    }

    /// The same JSON as `Data` when it carries a non-empty "blocks" array, so
    /// it can go straight into `PathAuditDecoder.decode`.
    public static func auditData(_ json: String) -> Data? {
        guard let root = object(json), let blocks = root["blocks"] as? [Any], !blocks.isEmpty else { return nil }
        return json.data(using: .utf8)
    }

    public static func programs(_ json: String) -> [PathProgramListing] {
        guard let root = object(json), let rows = root["programs"] as? [Any] else { return [] }
        var result: [PathProgramListing] = []
        for row in rows {
            guard let dict = row as? [String: Any], let code = dict["code"] as? String, !code.isEmpty else { continue }
            let title = (dict["title"] as? String) ?? ""
            result.append(PathProgramListing(code: code, title: title))
        }
        result.sort { left, right in
            let a = left.title.lowercased()
            let b = right.title.lowercased()
            if a != b { return a < b }
            return left.code < right.code
        }
        return result
    }

    public static func programInfo(_ json: String) -> PathProgramInfo? {
        guard let root = object(json), let dict = root["program"] as? [String: Any] else { return nil }
        func field(_ key: String) -> String { (dict[key] as? String) ?? "" }
        let code = field("prog_code")
        guard !code.isEmpty else { return nil }
        return PathProgramInfo(
            code: code,
            name: field("prog_name"),
            type: field("prog_type"),
            level: field("levl_code"),
            degree: field("degc_code"),
            major: field("majr_code"),
            minor: field("minr_code"),
            concentration: field("conc_code"),
            college: field("coll_code"),
            sisProgram: field("sis_prog_code"),
            minorSisPrograms: PathText.list(field("minor_sis_prog_codes"))
        )
    }

    /// The two term maps of `PathScripts.history`. A term whose key is not six
    /// digits, or whose list is not strings, is dropped here as well as in the
    /// page: the page is Penn's and can change under the app.
    public static func history(_ json: String) -> PathHistory? {
        guard let root = object(json), root["error"] == nil else { return nil }
        func termMap(_ value: Any?) -> [String: [String]] {
            var out: [String: [String]] = [:]
            guard let dict = value as? [String: Any] else { return out }
            for (term, entry) in dict {
                guard term.count == 6, term.allSatisfy({ $0.isNumber }), let list = entry as? [Any] else { continue }
                var codes: [String] = []
                for item in list {
                    if let code = item as? String, !code.isEmpty { codes.append(code) }
                }
                if !codes.isEmpty { out[term] = codes }
            }
            return out
        }
        return PathHistory(
            completed: termMap(root["completed"]), registered: termMap(root["registered"]),
            sections: sectionMap(root["sections"]))
    }

    /// `sections` of `PathScripts.history`: lenient, never throws. A missing
    /// key is empty, an entry that is not a code and a reference is skipped,
    /// and the reference's shape is checked again here.
    static func sectionMap(_ value: Any?) -> [String: [RegisteredSectionRef]] {
        var out: [String: [RegisteredSectionRef]] = [:]
        guard let dict = value as? [String: Any] else { return out }
        for (term, entry) in dict {
            guard term.count == 6, term.allSatisfy({ $0.isNumber }), let list = entry as? [Any] else { continue }
            var rows: [RegisteredSectionRef] = []
            for item in list {
                guard let row = item as? [String: Any],
                      let code = row["code"] as? String, !code.isEmpty,
                      let ref = row["ref"] as? String,
                      RegisteredSectionRef.isPlausibleRef(ref) else { continue }
                rows.append(RegisteredSectionRef(code: code, ref: ref))
            }
            if !rows.isEmpty { out[term] = rows }
        }
        return out
    }

    public static func dictionaries(_ json: String) -> PathDictionaries? {
        guard let root = object(json), root["error"] == nil else { return nil }
        return PathDictionaries(
            majors: stringMap(root["majors"]),
            degrees: stringMap(root["degrees"]),
            levels: stringMap(root["levels"]),
            colleges: stringMap(root["colleges"]),
            programs: stringMap(root["programs"])
        )
    }
}
