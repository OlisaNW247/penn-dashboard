import Foundation
import LowHangingFruitKit

/// Hardcoded fixtures used by (1) SwiftUI previews / offline UI work and (2) the
/// in-app **Preview mode** an App Store reviewer taps on the onboarding screen —
/// no scrapers, no login, no network. Populates every section richly (2 overdue,
/// 2 due today, 4 rest-of-week, 2 later, 4 completed this week, 2 completed
/// earlier this semester) so the full design is visible without a Canvas account.
enum SampleData {
    static func items(now: Date = Date()) -> [DashItem] {
        let cal = Calendar.current
        func hrs(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }
        func days(_ d: Double) -> Date { now.addingTimeInterval(d * 86_400) }

        // Completion timestamps, clamped so they always land in-week / today
        // regardless of the actual weekday the demo is run on.
        let startToday = cal.startOfDay(for: now)
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? startToday
        let doneA = max(startToday, hrs(-2))                                   // today
        let doneB = max(startToday, hrs(-5))                                   // today
        let dayBefore = cal.date(byAdding: .day, value: -1, to: startToday) ?? startToday
        let twoDaysBefore = cal.date(byAdding: .day, value: -2, to: startToday) ?? startToday
        let earlierA = max(weekStart, dayBefore).addingTimeInterval(14 * 3600)  // earlier this week
        let earlierB = max(weekStart, twoDaysBefore).addingTimeInterval(11 * 3600)

        // Earlier this semester — fills the Done tab's scroll-down history.
        // Clamped to sit inside the current term but before this week.
        let semesterStart = Term(date: now).startDate()
        let beforeThisWeek = weekStart.addingTimeInterval(-2 * 86_400)
        func inSemester(daysAgo: Int) -> Date {
            let target = cal.date(byAdding: .day, value: -daysAgo, to: startToday) ?? startToday
            return max(semesterStart, min(target, beforeThisWeek)).addingTimeInterval(13 * 3600)
        }
        let semesterA = inSemester(daysAgo: 18)
        let semesterB = inSemester(daysAgo: 25)

        func active(_ source: Assignment.Source, _ id: String, _ course: String,
                    _ title: String, due: Date, requiresNoSubmission: Bool = false) -> DashItem {
            DashItem(assignment: Assignment(source: source, sourceID: id, kind: .assignment,
                                            course: course, title: title, dueAt: due, url: nil),
                     dueOverride: nil, isCompleted: false, completedAt: nil,
                     requiresNoSubmission: requiresNoSubmission)
        }

        func done(_ source: Assignment.Source, _ id: String, _ course: String,
                  _ title: String, at completed: Date) -> DashItem {
            DashItem(assignment: Assignment(source: source, sourceID: id, kind: .assignment,
                                            course: course, title: title,
                                            dueAt: completed.addingTimeInterval(-3600), url: nil),
                     dueOverride: nil, isCompleted: true, completedAt: completed)
        }

        return [
            // OVERDUE (red)
            active(.canvas,     "s-1", "CIS 1210",  "PSet 5: graph algorithms", due: days(-2)),
            active(.canvas,     "s-2", "FNAR 3230", "Sketchbook review",        due: days(-4)),
            // TODAY (amber)
            active(.canvas,     "s-3", "ECON 1",    "Problem set 3",            due: hrs(5).addingTimeInterval(1800)),
            // "Reading response 7" is discussed live rather than uploaded —
            // Canvas's real-world equivalent of an on_paper/none submission
            // type — so it's the one sample item that exercises the
            // "nothing to submit" caveat in previews and App Store
            // screenshots without a live Canvas account.
            active(.canvas,     "s-4", "MGMT 1010", "Reading response 7",       due: hrs(9).addingTimeInterval(1800),
                   requiresNoSubmission: true),
            // REST OF WEEK (green)
            active(.canvas,     "s-5", "MEAM 1010", "Lab report 4",             due: days(2)),
            active(.canvas,     "s-6", "CIS 1210",  "PSet 6: hashing",          due: days(3)),
            active(.canvas,     "s-7", "ECON 1",    "Midterm study guide",      due: days(4)),
            active(.canvas,     "s-8", "MGMT 1010", "Group case writeup",       due: days(5)),
            // LATER (8+ days out — fills the "All" tab's Later section)
            active(.canvas,     "s-13", "CIS 1210", "Final project checkpoint", due: days(9)),
            active(.canvas,     "s-14", "PHYS 0150", "Lab practical prep",       due: days(12)),
            // DONE — completed today
            done(.canvas,       "s-9",  "PSYC 1",    "Weekly quiz 8",           at: doneA),
            done(.canvas,       "s-10", "CIS 1210",  "Recitation worksheet",    at: doneB),
            // DONE — earlier this week
            done(.canvas,       "s-11", "ECON 1",    "Problem set 2",           at: earlierB),
            done(.canvas,       "s-12", "MEAM 1010", "Lab report 3",            at: earlierA),
            // DONE — earlier this semester (Done tab's scroll-down history)
            done(.canvas,       "s-15", "PSYC 1",    "Reading quiz 3",          at: semesterA),
            done(.gradescope,   "s-16", "CIS 1210",  "PSet 1: recursion",       at: semesterB),
        ]
    }

    // MARK: - Grade Watcher fixtures (preview mode)

    /// Synthetic Canvas course ids for the sample courses, `id -> course code`
    /// (the shape `AppState.canvasCourseIDs()` returns).
    ///
    /// These are deliberately **never persisted** into
    /// `canvasCourseIDsByCode`: a leftover "CIS 1210 → 900001" mapping would
    /// outlive preview mode and send a real Grade Watcher refresh at a course
    /// id that doesn't exist on the user's Canvas. `AppState` substitutes this
    /// map in-memory while `isPreviewMode` is on instead.
    static let previewCourseIDsByID: [String: String] = [
        "900001": "CIS 1210",
        "900002": "ECON 1",
        "900003": "MGMT 1010",
        "900004": "MEAM 1010",
        "900005": "PSYC 1",
    ]

    /// Fully-formed grade snapshots for preview mode — the same type
    /// `CanvasGradesClient.fetchSnapshot` returns, so Grade Watcher, the grade
    /// report, and the projection math all run their real code paths against
    /// them. Covers the interesting shapes on purpose: weighted and points
    /// mode, a drop-lowest category, an ungraded future category, extra
    /// credit, an excused item, and past-due-unscored work.
    static func gradeSnapshots(now: Date = Date()) -> [String: CourseGradeSnapshot] {
        func days(_ d: Double) -> Date { now.addingTimeInterval(d * 86_400) }

        func item(_ id: String, _ name: String, _ possible: Double, _ score: Double?,
                  due: Date? = nil, excused: Bool = false) -> GradeItem {
            GradeItem(id: id, name: name, pointsPossible: possible, score: score,
                      scoreSource: score != nil ? .canvas : nil,
                      isExcused: excused, omitFromFinalGrade: false, dueAt: due)
        }

        // CIS 1210 — weighted, drop-lowest homework, final not yet taken.
        let cis = CourseGradeSnapshot(
            courseID: "900001",
            courseUsesWeights: true,
            categories: [
                GradeCategory(id: "c1-hw", name: "Problem Sets", weight: 40, dropLowest: 1, items: [
                    item("i1", "PSet 1: recursion",       100, 94, due: days(-30)),
                    item("i2", "PSet 2: sorting",         100, 88, due: days(-23)),
                    item("i3", "PSet 3: heaps",           100, 71, due: days(-16)),
                    item("i4", "PSet 4: dynamic programming", 100, 96, due: days(-9)),
                    item("i5", "PSet 5: graph algorithms", 100, nil, due: days(-2)),
                    item("i6", "PSet 6: hashing",         100, nil, due: days(3)),
                ]),
                GradeCategory(id: "c1-mid", name: "Midterm", weight: 25, items: [
                    item("i7", "Midterm exam", 100, 89, due: days(-12)),
                ]),
                GradeCategory(id: "c1-final", name: "Final", weight: 25, items: [
                    item("i8", "Final exam", 100, nil, due: days(28)),
                ]),
                GradeCategory(id: "c1-part", name: "Participation", weight: 10, items: [
                    item("i9", "Recitation worksheet", 10, 10, due: days(-5)),
                    item("i10", "Final project checkpoint", 10, nil, due: days(9)),
                ]),
            ],
            // Matches what the engine computes, so the demo doesn't flag a
            // disagreement on every card. MEAM below keeps a real 1.2-point
            // gap so the "differs from Canvas" treatment is still visible.
            canvasComputedCurrentScore: 92.4,
            submissions: [],
            fetchedAt: now
        )

        // ECON 1 — points mode (no weights at all): the case where manual or
        // syllabus weights are the only way to get a weighted grade.
        let econ = CourseGradeSnapshot(
            courseID: "900002",
            courseUsesWeights: false,
            categories: [
                GradeCategory(id: "c2-all", name: "Assignments", weight: nil, items: [
                    item("i11", "Problem set 1", 50, 46, due: days(-28)),
                    item("i12", "Problem set 2", 50, 43, due: days(-21)),
                    item("i13", "Quiz 1",        25, 22, due: days(-14)),
                    item("i14", "Midterm",      150, 129, due: days(-7)),
                    item("i15", "Problem set 3", 50, nil, due: days(0)),
                    item("i16", "Midterm study guide", 25, nil, due: days(4)),
                    item("i17", "Final",        200, nil, due: days(30)),
                ]),
            ],
            canvasComputedCurrentScore: 87.3,
            submissions: [],
            fetchedAt: now
        )

        // MGMT 1010 — weighted, with an excused item and an extra-credit item.
        let mgmt = CourseGradeSnapshot(
            courseID: "900003",
            courseUsesWeights: true,
            categories: [
                GradeCategory(id: "c3-resp", name: "Reading Responses", weight: 20, items: [
                    item("i18", "Reading response 5", 10, 9, due: days(-14)),
                    item("i19", "Reading response 6", 10, nil, due: days(-7), excused: true),
                    item("i20", "Reading response 7", 10, nil, due: days(0)),
                ]),
                GradeCategory(id: "c3-case", name: "Case Writeups", weight: 50, items: [
                    item("i21", "Case 1", 100, 92, due: days(-20)),
                    item("i22", "Group case writeup", 100, nil, due: days(5)),
                ]),
                GradeCategory(id: "c3-final", name: "Final Paper", weight: 30, items: [
                    item("i23", "Final paper", 100, nil, due: days(26)),
                ]),
                GradeCategory(id: "c3-ec", name: "Extra Credit", weight: 0, items: [
                    item("i24", "Optional seminar writeup", 0, 3, due: days(-3)),
                ]),
            ],
            canvasComputedCurrentScore: nil,   // professor hides totals
            submissions: [],
            fetchedAt: now
        )

        // MEAM 1010 — weighted, with past-due unscored work (pending grading).
        let meam = CourseGradeSnapshot(
            courseID: "900004",
            courseUsesWeights: true,
            categories: [
                GradeCategory(id: "c4-lab", name: "Lab Reports", weight: 60, items: [
                    item("i25", "Lab report 1", 100, 84, due: days(-24)),
                    item("i26", "Lab report 2", 100, 90, due: days(-17)),
                    item("i27", "Lab report 3", 100, nil, due: days(-6)),   // pending
                    item("i28", "Lab report 4", 100, nil, due: days(2)),
                ]),
                GradeCategory(id: "c4-exam", name: "Exams", weight: 40, items: [
                    item("i29", "Exam 1", 100, 78, due: days(-11)),
                    item("i30", "Exam 2", 100, nil, due: days(20)),
                ]),
            ],
            canvasComputedCurrentScore: 84.6,
            submissions: [],
            fetchedAt: now
        )

        // PSYC 1 — weighted, mostly graded, comfortably strong.
        let psyc = CourseGradeSnapshot(
            courseID: "900005",
            courseUsesWeights: true,
            categories: [
                GradeCategory(id: "c5-quiz", name: "Weekly Quizzes", weight: 30, dropLowest: 1, items: [
                    item("i31", "Reading quiz 3", 20, 19, due: days(-25)),
                    item("i32", "Weekly quiz 6",  20, 15, due: days(-18)),
                    item("i33", "Weekly quiz 7",  20, 20, due: days(-11)),
                    item("i34", "Weekly quiz 8",  20, 18, due: days(-4)),
                ]),
                GradeCategory(id: "c5-mid", name: "Midterms", weight: 40, items: [
                    item("i35", "Midterm 1", 100, 95, due: days(-20)),
                    item("i36", "Midterm 2", 100, 91, due: days(-6)),
                ]),
                GradeCategory(id: "c5-final", name: "Final", weight: 30, items: [
                    item("i37", "Final exam", 100, nil, due: days(27)),
                ]),
            ],
            canvasComputedCurrentScore: 93.9,
            submissions: [],
            fetchedAt: now
        )

        return [
            cis.courseID: cis,
            econ.courseID: econ,
            mgmt.courseID: mgmt,
            meam.courseID: meam,
            psyc.courseID: psyc,
        ]
    }

    // MARK: - Course materials for ask (preview mode)

    /// Syllabus prose, an announcement, and an assignment description for the
    /// sample courses, so `ask` can answer a policy question in preview mode
    /// and on the `-LHFDemoData` seam with no Canvas account — the same role
    /// `gradeSnapshots()` plays for Grade Watcher. Course ids match
    /// `previewCourseIDsByID`.
    static func knowledge(now: Date = Date()) -> CourseKnowledgeBase {
        func days(_ d: Double) -> Date { now.addingTimeInterval(d * 86_400) }
        let cis = CourseSummary(courseID: "900001", code: "CIS 1210", name: "CIS 1210 Programming Languages and Techniques II", url: nil)
        let econ = CourseSummary(courseID: "900002", code: "ECON 1", name: "ECON 1 Introduction to Micro Economics", url: nil)
        let mgmt = CourseSummary(courseID: "900003", code: "MGMT 1010", name: "MGMT 1010 Introduction to Management", url: nil)

        let documents = [
            CourseDocument(
                courseID: cis.courseID, course: cis.code, kind: .syllabus, sourceID: "syllabus",
                title: "CIS 1210 syllabus", url: nil,
                text: """
                Course overview
                Data structures and algorithms in Java. Lectures Monday and Wednesday 10:15 to 11:45 in Towne 100.
                Grading
                Problem sets 40%, midterm 20%, final exam 30%, recitation participation 10%.
                Late policy
                Each student has 4 late days for the semester. Late days are applied automatically in whole-day units. After late days are used up, late work loses 10% per day and is not accepted more than 3 days late.
                Attendance
                Lecture attendance is not taken. Recitation attendance counts toward participation; two absences are free.
                Exams
                The midterm is on Wednesday, October 14 in class. The final exam is scheduled by the registrar during finals week.
                Office hours
                TA office hours run Sunday through Thursday evenings in Levine 6th floor.
                """,
                fetchedAt: now
            ),
            CourseDocument(
                courseID: cis.courseID, course: cis.code, kind: .announcement, sourceID: "a1",
                title: "PSet 6 released; recitation moved this week", url: nil,
                text: "PSet 6 (hashing) is out and due Thursday at 11:59 PM. This week's Friday recitation moves to Thursday 4 PM in Towne 313 because of the career fair.",
                updatedAt: days(-1), fetchedAt: now
            ),
            CourseDocument(
                courseID: cis.courseID, course: cis.code, kind: .assignment, sourceID: "s-6",
                title: "PSet 6: hashing", url: nil,
                text: "Due: \(DateText.long(days(3)))\nPoints: 100\nStatus: not submitted\nImplement an open-addressing hash table with linear probing and compare it against chaining on the provided workloads. Submit HashTable.java and a short writeup.",
                fetchedAt: now, dueAt: days(3), pointsPossible: 100, submitted: false
            ),
            CourseDocument(
                courseID: econ.courseID, course: econ.code, kind: .syllabus, sourceID: "syllabus",
                title: "ECON 1 syllabus", url: nil,
                text: """
                Grading
                Weekly problem sets 25%, two midterms 20% each, final 35%.
                Late policy
                Problem sets are due at 5 PM on Fridays. Late problem sets receive half credit within 24 hours and no credit after that. Your lowest problem set score is dropped.
                Textbook
                Krugman and Wells, Microeconomics, 6th edition. Older editions are fine.
                Exams
                Midterm 1 is Thursday, October 1 at 7 PM. Midterm 2 is Thursday, November 5 at 7 PM. Both are in Meyerson B1.
                """,
                fetchedAt: now
            ),
            CourseDocument(
                courseID: econ.courseID, course: econ.code, kind: .announcement, sourceID: "a2",
                title: "Midterm 1 review session", url: nil,
                text: "The review session for Midterm 1 is Sunday at 3 PM in Huntsman 245. Bring questions from problem sets 1 through 3.",
                updatedAt: days(-3), fetchedAt: now
            ),
            CourseDocument(
                courseID: mgmt.courseID, course: mgmt.code, kind: .syllabus, sourceID: "syllabus",
                title: "MGMT 1010 syllabus", url: nil,
                text: """
                Attendance
                Attendance is required. You may miss two sessions without penalty; each additional absence lowers the participation grade by one third of a letter.
                Group case writeups
                Teams of four submit a two-page case writeup before each case discussion. Writeups are due at 9 AM on the day of the case.
                Late policy
                Late case writeups are not accepted because the discussion depends on them. Contact the teaching team in advance if your team has a conflict.
                """,
                fetchedAt: now
            ),
        ]
        return CourseKnowledgeBase(courses: [cis, econ, mgmt], documents: documents, lastSyncedAt: now)
    }

    // MARK: Degree progress

    /// Invented, plainly so: a CIS BSE audit and one what-if (a math minor)
    /// for preview and demo mode, so the degree page has something to show
    /// without a Path@Penn login. No name, email, GPA or grade is modelled,
    /// because the real decoder has no field for them either.
    static func degreeSnapshot(now: Date = Date()) -> DegreeSnapshot {
        func course(_ code: String, _ title: String, _ credits: Double,
                    _ term: String, inProgress: Bool = false) -> AuditCourse {
            AuditCourse(code: code, title: title, credits: credits, termCode: term,
                        isInProgress: inProgress, isTransfer: false)
        }
        let math1400 = course("MATH 1400", "calculus i", 1, "202530")
        let math1410 = course("MATH 1410", "calculus ii", 1, "202610")
        let math2400 = course("MATH 2400", "calculus iii", 1, "202630")
        let cis1200 = course("CIS 1200", "programming languages", 1, "202530")
        let cis1210 = course("CIS 1210", "data structures and algorithms", 1, "202630", inProgress: true)
        let econ1 = course("ECON 1", "intro to microeconomics", 1, "202610")
        let mgmt1010 = course("MGMT 1010", "intro to management", 1, "202610")
        let meam1010 = course("MEAM 1010", "intro to mechanical engineering", 1, "202530")
        let psyc1 = course("PSYC 1", "intro to psychology", 1, "202630", inProgress: true)
        // One lump of transfer credit so the sample's credit total reads 31 of
        // 40, the figure the rest of the fixture is drawn around.
        let transfer = AuditCourse(code: "AP 0000", title: "ap and transfer credit", credits: 22,
                                   termCode: nil, isInProgress: false, isTransfer: true)
        let courses = [transfer, meam1010, math1400, cis1200, math1410, econ1, mgmt1010, math2400, cis1210, psyc1]

        func rule(_ id: String, _ label: String, _ status: RuleStatus,
                  needCourses: Int? = nil, needCredits: Double? = nil,
                  appliedCount: Int? = nil, appliedCredits: Double? = nil,
                  applied: [AuditCourse] = [], advice: [AdviceCourse] = []) -> AuditRule {
            AuditRule(id: id, label: label, ruleType: "Subset", percentComplete: nil, status: status,
                      needCourses: needCourses, needCredits: needCredits,
                      appliedCount: appliedCount, appliedCredits: appliedCredits,
                      applied: applied, advice: advice, adviceText: nil, children: [])
        }

        let major = AuditBlock(
            id: "MAJOR:CIS", type: "MAJOR", value: "CIS", title: "Computer Science", percentComplete: 55,
            rules: [
                rule("major.0", "Math", .met, needCourses: 4, appliedCount: 4,
                     applied: [math1400, math1410, math2400, course("MATH 2410", "differential equations", 1, "202630")]),
                rule("major.1", "CIS Core", .inProgress, needCourses: 7, appliedCount: 5,
                     applied: [cis1200, cis1210, course("CIS 1600", "math foundations", 1, "202610"),
                               course("CIS 2400", "computer systems", 1, "202610"),
                               course("CIS 2620", "automata and computability", 1, "202630")]),
                rule("major.2", "CIS Electives 3000+", .open, needCourses: 3, appliedCount: 0,
                     advice: [AdviceCourse(code: "CIS 3200", title: "algorithms", credits: 1),
                              AdviceCourse(code: "CIS 4500", title: "software engineering", credits: 1)]),
            ])
        let writing = AuditBlock(
            id: "OTHER:WRIT", type: "OTHER", value: "WRIT", title: "Writing Seminar", percentComplete: 100,
            rules: [rule("writing.0", "Writing Seminar", .met, needCourses: 1, appliedCount: 1,
                         applied: [course("WRIT 0020", "writing seminar", 1, "202530")])])
        let social = AuditBlock(
            id: "OTHER:SSH", type: "OTHER", value: "SSH", title: "Social Science \u{00B7} Humanities", percentComplete: 43,
            rules: [rule("ssh.0", "Social Science and Humanities", .inProgress, needCourses: 7, appliedCount: 3,
                         applied: [econ1, mgmt1010, psyc1])])
        let degree = AuditBlock(
            id: "DEGREE:BSE", type: "DEGREE", value: "BSE", title: "Bachelor of Science in Engineering",
            percentComplete: 78,
            rules: [rule("degree.0", "Total Credits", .inProgress, needCredits: 40, appliedCredits: 31)])

        let goals = DegreeGoals(school: "UG", college: "EU", program: "EU_BSE", degree: "BSE",
                                majors: ["CIS"], concentrations: [], minors: [], catalogYear: "2024")
        let current = DegreeAudit(
            goals: goals, isWhatIf: false, percentComplete: 78,
            degreeLabel: "computer science, bse", catalogYearLabel: "2024",
            blocks: [major, writing, social, degree], courses: courses, fetchedAt: now)

        var minorGoals = goals
        minorGoals.minors = ["MATH"]
        let minor = AuditBlock(
            id: "MINOR:MATH", type: "MINOR", value: "MATH", title: "Mathematics", percentComplete: 33,
            rules: [rule("minor.0", "Math Minor Courses", .inProgress, needCourses: 6, appliedCount: 2,
                         applied: [math1400, math1410],
                         advice: [AdviceCourse(code: "MATH 3140", title: "linear algebra", credits: 1)])])
        let whatIf = DegreeAudit(
            goals: minorGoals, isWhatIf: true, percentComplete: 80,
            degreeLabel: "computer science, bse", catalogYearLabel: "2024",
            blocks: [major, minor, degree], courses: courses, fetchedAt: now)

        let degrees = [
            StudentDegree(raw: ["degc": "BSE", "coll": "EU", "levl": "UG", "program": "EU_BSE", "major": "CSCI", "ctlg": "202430"]),
            StudentDegree(raw: ["degc": "BS", "coll": "WU", "levl": "UG", "program": "WU_BS", "major": "UNDL", "ctlg": "202430"]),
        ]
        let programs = [
            PathProgramListing(code: "CMPE-BSE", title: "Computer Engineering BSE"),
            PathProgramListing(code: "CSCI-BSE", title: "Computer Science BSE"),
            PathProgramListing(code: "DMD-BSE", title: "Digital Media Design BSE"),
            PathProgramListing(code: "MEAM-BSE", title: "Mechanical Engineering and Applied Mechanics BSE"),
            PathProgramListing(code: "ECON-BA", title: "Economics BA"),
            PathProgramListing(code: "MATH-BA", title: "Mathematics BA"),
            PathProgramListing(code: "MATH-MIN", title: "Mathematics Minor"),
            PathProgramListing(code: "ECON-MIN", title: "Economics Minor"),
            PathProgramListing(code: "PSYC-MIN", title: "Psychology Minor"),
            PathProgramListing(code: "STAT-MIN", title: "Statistics Minor"),
            PathProgramListing(code: "NETS-BAS", title: "Networked and Social Systems Engineering BAS"),
            PathProgramListing(code: "FNCS-BS", title: "Finance BS"),
            PathProgramListing(code: "ACCT-BS", title: "Accounting BS"),
            PathProgramListing(code: "MKTG-BS", title: "Marketing BS"),
            PathProgramListing(code: "BSAN-BS", title: "Business Analytics BS"),
        ]
        let dictionaries = PathDictionaries(
            majors: ["CSCI": "Computer Science", "MATH": "Mathematics", "UNDL": "Undeclared"],
            degrees: ["BSE": "Bachelor of Science in Engineering", "BS": "Bachelor of Science"],
            levels: ["UG": "Undergraduate"],
            colleges: ["EU": "Engineering", "WU": "Wharton"],
            programs: ["EU_BSE": "Engineering, BSE", "WU_BS": "Wharton, BS"])

        // The timeline table's past and current columns. Laid out from `now`
        // so the demo always has three semesters behind it, the one the
        // student is in and one registered ahead; the codes are the audit's own
        // taken and in-progress courses, spread over the terms, plus two
        // invented registrations for the semester ahead. None of them is in
        // `degreePlan(now:)`.
        let nowTerm = Term(date: now)
        let behind1 = previousTermCode(before: nowTerm)
        let behind2 = previousTermCode(before: Term(code: behind1) ?? nowTerm)
        let behind3 = previousTermCode(before: Term(code: behind2) ?? nowTerm)
        let ahead = DegreePlanMath.nextTermCode(after: nowTerm.code) ?? nowTerm.code
        let history: [String: [String]] = [
            behind3: ["WRIT 0020", "MEAM 1010"],
            behind2: ["MATH 1400", "CIS 1200"],
            behind1: ["MATH 1410", "ECON 1", "MGMT 1010", "CIS 1600", "CIS 2400"],
            nowTerm.code: ["MATH 2400", "MATH 2410", "CIS 1210", "CIS 2620", "PSYC 1"],
            ahead: ["OIDD 1010", "MKTG 1010"],
        ]

        // The second degree's own audit, so the demo is a dual-degree student:
        // it shares ECON 1 and MGMT 1010 with the first audit's social-science
        // rule, and its open "Business Foundations" rule lists STAT 4300, a
        // course of the sample plan that fits nothing in the first audit.
        let secondBlock = AuditBlock(
            id: "MAJOR:UNDL", type: "MAJOR", value: "UNDL", title: "Undeclared", percentComplete: 40,
            rules: [
                rule("second.0", "Business Foundations", .inProgress, needCourses: 4, appliedCount: 2,
                     applied: [econ1, mgmt1010],
                     advice: [AdviceCourse(code: "STAT 4300", title: "probability", credits: 1),
                              AdviceCourse(code: "OIDD 2900", title: "operations", credits: 1)]),
                rule("second.1", "Business Electives", .open, needCourses: 3, appliedCount: 0,
                     advice: [AdviceCourse(code: "MKTG 2120", title: "marketing", credits: 1)]),
            ])
        let secondDegreeBlock = AuditBlock(
            id: "DEGREE:BS", type: "DEGREE", value: "BS", title: "Bachelor of Science", percentComplete: 55,
            rules: [rule("second.degree", "Total Credits", .inProgress, needCredits: 37, appliedCredits: 24)])
        let secondAudit = DegreeAudit(
            goals: degrees[1].goals, isWhatIf: false, percentComplete: 55,
            degreeLabel: "undeclared, bs", catalogYearLabel: "2024",
            blocks: [secondBlock, secondDegreeBlock], courses: [transfer, econ1, mgmt1010, math1400],
            fetchedAt: now)

        return DegreeSnapshot(
            current: current, whatIfs: [whatIf], degrees: degrees, selectedDegreeID: degrees[0].id,
            programs: programs, dictionaries: dictionaries, lastShape: [], history: history,
            shelved: [degrees[1].id: DegreeShelf(audit: secondAudit)])
    }

    /// The fall or spring before `term` (a summer steps back to spring), as a
    /// term code. Only the sample history uses it.
    private static func previousTermCode(before term: Term) -> String {
        switch term.season {
        case .fall, .summer: return Term(year: term.year, season: .spring).code
        case .spring: return Term(year: term.year - 1, season: .fall).code
        }
    }

    /// Invented, like the audit above: two semesters of a sample course load
    /// for preview and demo mode. CIS 3200 and CIS 4500 are among the options
    /// of the sample audit's open "CIS Electives 3000+" rule, so the plan tab's
    /// "fits" line shows; none of the codes is on the sample audit as taken or
    /// registered.
    static func degreePlan(now: Date = Date()) -> DegreePlan {
        func course(_ code: String, _ title: String) -> PlannedCourse {
            PlannedCourse(code: code, title: title, credits: 1)
        }
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        let second = DegreePlanMath.nextTermCode(after: first) ?? first
        return DegreePlan(terms: [
            PlannedTerm(termCode: first, courses: [
                course("CIS 3200", "algorithms"),
                course("STAT 4300", "probability"),
                course("ENGL 1010", "reading and writing"),
            ]),
            PlannedTerm(termCode: second, courses: [
                course("CIS 4500", "software engineering"),
                course("CIS 5200", "machine learning"),
                course("PHIL 1010", "introduction to philosophy"),
                course("ARTH 1000", "art history"),
            ]),
        ])
    }
}

extension SampleData {
    /// Invented Penn Course Review difficulty figures for the sample courses,
    /// so the demo and preview draw the degree hub's difficulty column
    /// (Olisa, 2026-12-11). Made up, never a real course's number, and never
    /// stored or uploaded: `AppState.degreeReviewIndex` reads this directly
    /// while fixture data is on.
    static func courseReviews() -> [String: CourseReview] {
        let figures: [(String, Double)] = [
            ("MATH-1400", 3.0), ("MATH-1410", 3.3), ("MATH-2400", 3.4), ("MATH-2410", 3.1),
            ("CIS-1200", 2.4), ("CIS-1210", 3.2), ("CIS-1600", 3.0), ("CIS-2400", 3.3),
            ("CIS-2620", 3.5), ("CIS-3200", 3.6), ("CIS-4500", 2.9), ("CIS-5200", 3.4),
            ("STAT-4300", 3.2), ("ENGL-1010", 1.8), ("PHIL-1010", 2.1), ("ARTH-1000", 1.6),
            ("OIDD-1010", 2.2), ("MKTG-1010", 2.0), ("ECON-0100", 2.5), ("MGMT-1010", 2.3),
        ]
        let rows = figures.map { code, difficulty in
            CourseReview(code: code, average: CourseReviewRatings(difficulty: difficulty))
        }
        return CourseReviewIndex.build(rows)
    }
}
