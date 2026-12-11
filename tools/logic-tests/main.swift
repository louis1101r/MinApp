import Foundation

// Lokale tests af den rene logik (ingen iOS SDK nødvendig).
// Kør: tools/logic-tests/run.sh

var failures = 0
func check(_ cond: Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if !cond {
        failures += 1
        print("FEJL (linje \(line)): \(msg)")
    }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ msg: String, line: Int = #line) {
    check(a == b, "\(msg): fik \(a), forventede \(b)", line: line)
}
func time<T>(_ label: String, _ f: () throws -> T) rethrows -> T {
    let t = Date()
    let r = try f()
    print(String(format: "  %-44@ %7.1f ms", label as NSString, Date().timeIntervalSince(t) * 1000))
    return r
}

let EX: ExLookup = { Catalog.builtin[$0] }

// MARK: hjælpefunktioner
eq(fmt(72.5), "72,5", "fmt")
eq(fmt(80), "80", "fmt heltal")
eq(fmt(nil), "–", "fmt nil")
eq(rnd(81.3, 1.25), 81.25, "rnd")
eq(jsRound(-2.5), -2, "Math.round(-2.5)")
eq(Catalog.builtinList.count, 51, "antal indbyggede øvelser")
eq(Catalog.desc.count, 51, "antal beskrivelser")

// MARK: progression (finish)
let bench = Catalog.builtin["bench"]!   // lo 5, hi 8, s 4
func sets(_ reps: [Double], w: Double = 100, lastRir: Double = 2) -> [LogSet] {
    reps.enumerated().map { i, r in LogSet(w: w, r: r, rir: i == reps.count - 1 ? lastRir : 2) }
}
do {
    var s = ProgressValues(w: 100, sets: 4, stall: 0, wins: 0)
    let m = Logic.progress(&s, x: bench, sets: sets([8, 8, 8, 8], lastRir: 3), step: 2.5, readiness: 3)
    eq(s.w, 105, "klart over målet: +2 spring"); eq(s.wins, 1, "wins"); eq(m, "klart over målet", "msg")
}
do {
    var s = ProgressValues(w: 100, sets: 4, stall: 1, wins: 0)
    let m = Logic.progress(&s, x: bench, sets: sets([8, 9, 8, 8]), step: 2.5, readiness: 3)
    eq(s.w, 102.5, "alle sæt i toppen: +1 spring"); eq(s.stall, 0, "stall nulstilles"); eq(m, "alle sæt i toppen", "msg")
}
do {
    var s = ProgressValues(w: 100, sets: 4, stall: 1, wins: 2)
    let m = Logic.progress(&s, x: bench, sets: sets([8, 7, 6, 6]), step: 2.5, readiness: 3)
    eq(s.w, 100, "inden for intervallet"); eq(s.stall, 0, "stall"); eq(s.wins, 2, "wins uændret"); eq(m, "hold vægten, jagt gentagelser", "msg")
}
do {
    var s = ProgressValues(w: 100, sets: 4, stall: 0, wins: 2)
    var m = Logic.progress(&s, x: bench, sets: sets([6, 5, 4]), step: 2.5, readiness: 3)
    eq(s.w, 100, "under målet første gang"); eq(s.stall, 1, "stall 1"); eq(m, "under målet, samme vægt igen", "msg")
    m = Logic.progress(&s, x: bench, sets: sets([5, 4, 4]), step: 2.5, readiness: 3)
    eq(s.w, 90, "under målet to gange: -10 %"); eq(s.stall, 0, "stall"); eq(s.wins, 0, "wins"); eq(s.sets, 4, "sets = standard")
    eq(m, "under målet to gange, ned 10 %", "msg")
}
do {
    var s = ProgressValues(w: 100, sets: 4, stall: 0, wins: 2)
    let m = Logic.progress(&s, x: bench, sets: sets([8, 8, 8, 8]), step: 2.5, readiness: 4)
    eq(s.sets, 5, "tredje stigning på frisk dag: +1 sæt"); eq(s.wins, 0, "wins nulstilles"); eq(m, "alle sæt i toppen, plus ét sæt", "msg")
    var s2 = ProgressValues(w: 100, sets: 6, stall: 0, wins: 2)
    _ = Logic.progress(&s2, x: bench, sets: sets([8, 8]), step: 2.5, readiness: 5)
    eq(s2.sets, 6, "loft: standard + 2")
}
do {
    let logged = Logic.loggedSets([
        ActiveSet(w: "80", r: "8", rir: "", done: true),
        ActiveSet(w: "", r: "8", rir: "1", done: true),
        ActiveSet(w: "80", r: "0", rir: "1", done: true),
        ActiveSet(w: "82,5", r: "6", rir: "3", done: false),
    ])
    eq(logged, [LogSet(w: 80, r: 8, rir: 2), LogSet(w: 82.5, r: 6, rir: 3)], "loggedSets")
}
do {
    let p1 = Logic.sessionPerson(ProgressValues(w: 100, sets: 4, stall: 0, wins: 0), readiness: 1, inc: 2.5)
    eq(p1.sets.count, 3, "slidt: et sæt færre"); eq(p1.target, 90, "slidt: -10 %")
    let p5 = Logic.sessionPerson(ProgressValues(w: 100, sets: 2, stall: 0, wins: 0), readiness: 5, inc: 2.5)
    eq(p5.sets.count, 2, "mindst 2 sæt"); eq(p5.target, 102.5, "top: +2,5 %")
    let p0 = Logic.sessionPerson(ProgressValues(w: nil, sets: 3, stall: 0, wins: 0), readiness: 3, inc: 5)
    eq(p0.target, nil, "ingen vægt endnu")
}
do {
    var s = ProgressValues(w: 101, sets: 5, stall: 1, wins: 2)
    Logic.deload(&s, x: bench, inc: 2.5)
    eq(s.w, 91.25, "deload"); eq(s.sets, 4, "deload sæt"); eq(s.stall, 0, "deload stall")
}

// MARK: v2-migrering
do {
    let v2 = """
    {"prog":[{"n":"A","e":["bench","curl","findesikke"]},{"n":"B","e":["squat","bench"]}],"q":1,
     "ex":{"bench":{"w":80,"sets":4,"stall":0,"wins":1}},
     "log":[{"name":"A","date":"01.01.2024","ts":1704100000000,"readiness":3,
             "entries":[{"ex":"bench","sets":[{"w":80,"r":8,"rir":2}]},{"ex":"curl","sets":[]}]}]}
    """
    let b = try Backup.parse(Data(v2.utf8))
    eq(b.sourceVersion, 2, "v2 genkendt")
    eq(b.groups["Bryst"]!, ["bench"], "v2: Bryst fra prog")
    eq(b.groups["Biceps"]!, ["curl"], "v2: Biceps fra prog")
    eq(b.groups["Ben"]!, ["squat"], "v2: Ben fra prog")
    eq(b.groups["Ryg"]!, Catalog.defaultGroups["Ryg"]!, "v2: tom gruppe får standard")
    eq(b.louis.log[0].groups, ["Bryst"], "logGroups: kun øvelser med sæt")
    eq(b.louis.ex["bench"]!.w, 80, "v2: vægt")
    check(b.buddy == nil, "v2 har ingen makker")
}
do {
    let bad = try? Backup.parse(Data("{\"log\":[]}".utf8))
    check(bad == nil, "backup uden ex afvises")
}

// MARK: syntetiske data
func synthetic(logs n: Int, profile: Profile) -> [LogRecord] {
    let ids = Catalog.builtinList.map(\.id)
    let start = 1_600_000_000_000.0
    return (0..<n).map { i in
        let entries = (0..<6).map { k -> LogEntry in
            let id = ids[(i * 7 + k * 5) % ids.count]
            let sets = (0..<4).map { j in LogSet(w: 40 + Double((i + j) % 60), r: Double(5 + (i + k + j) % 8), rir: Double(j % 4)) }
            return LogEntry(ex: id, sets: sets)
        }
        let ts = start + Double(i) * 86_400_000
        return LogRecord(profile: profile, name: "Træning \(i)",
                         groups: Logic.groupsOfIds(entries.map(\.ex), EX),
                         date: Logic.dateString(Date(timeIntervalSince1970: ts / 1000)),
                         ts: ts, readiness: 1 + i % 5, entries: entries)
    }
}
func progressFor(_ ids: [String]) -> [String: ProgressValues] {
    var m: [String: ProgressValues] = [:]
    for (i, id) in ids.enumerated() { m[id] = ProgressValues(w: i % 3 == 0 ? nil : Double(20 + i), sets: 3, stall: i % 2, wins: i % 3) }
    return m
}

print("Ydelse (3.000 træninger for Louis + 500 for makker):")
let louisLog = synthetic(logs: 3000, profile: .louis)
let buddyLog = synthetic(logs: 500, profile: .buddy)
let full = BackupData(
    sourceVersion: 4,
    groups: Catalog.defaultGroups, incU: 2.5, incL: 5,
    customEx: [ExerciseDef(id: "custom_abc", n: "Egen øvelse", m: "Bryst", t: "u", lo: 8, hi: 12, s: 3, r: 90, d: "Tekst")],
    favs: [["Bryst", "Biceps"]],
    louis: ProfileData(name: "Louis", ex: progressFor(Catalog.builtinList.map(\.id)), log: louisLog, deload: 12),
    buddy: ProfileData(name: "Anna", ex: progressFor(["bench", "squat"]), log: buddyLog, deload: 0)
)
let json = time("skriv backup (JSON)") { Backup.serialize(full) }
print(String(format: "  %-44@ %7.1f MB", "backupstørrelse" as NSString, Double(json.count) / 1_000_000))
let parsed = try time("læs backup + migrate()") { try Backup.parse(json) }
let ix = time("byg cache for Louis (3.000)") { ProfileIndex.build(parsed.louis.log) }
_ = time("byg cache for makker (500)") { ProfileIndex.build(parsed.buddy!.log) }
var ix2 = ix
time("tilføj én træning til cachen") { ix2.add(louisLog[0]) }
_ = time("opslag: statistik for alle øvelser") { Catalog.builtinList.map { ix.exStats($0.id).count }.reduce(0, +) }

// MARK: v4 rundtur
eq(parsed.sourceVersion, 4, "v4 genkendt")
eq(parsed.louis.log.count, 3000, "Louis' log bevaret")
eq(parsed.buddy?.log.count, 500, "makkerens log bevaret")
eq(parsed.buddy?.name, "Anna", "makkerens navn")
eq(parsed.louis.deload, 12, "deload bevaret")
eq(parsed.louis.ex["pulldown"], full.louis.ex["pulldown"], "progression bevaret")
eq(parsed.louis.ex["pullup"]?.w, nil, "w = null bevaret")
eq(parsed.louis.log[1234], full.louis.log[1234], "logpost bevaret")
eq(parsed.buddy!.log[10].profile, .buddy, "makkerens poster har makker-profil")
eq(parsed.customEx.first?.n, "Egen øvelse", "egen øvelse bevaret")
eq(parsed.favs, [["Bryst", "Biceps"]], "favoritter bevaret")
eq(ix.count, 3000, "cache: antal")
let direct = louisLog.flatMap { l in l.entries.filter { $0.ex == "bench" && !$0.sets.isEmpty } }.count
eq(ix.exStats("bench").count, direct, "cache: exStats svarer til gennemløb")

// MARK: v3-skrivning (til webappen og førmigrerings-backuppen)
let v3 = Backup.serialize(full, version: 3)
let v3obj = try JSONSerialization.jsonObject(with: v3) as! [String: Any]
check(v3obj["buddy"] == nil, "v3 uden makker")
eq(v3obj["v"] as? Int, 3, "v3 har v=3")
let v3parsed = try Backup.parse(v3)
eq(v3parsed.sourceVersion, 3, "v3 genkendt")
check(v3parsed.buddy == nil, "v3 går kun til Louis")

// MARK: varighed
eq(Logic.duration(startedAt: 1_000_000, lastAct: 1_000_000 + 42 * 60_000, now: 1_000_000 + 47 * 60_000), 2520, "varigheden slutter ved sidste sæt")
eq(Logic.duration(startedAt: 1_000_000, lastAct: nil, now: 1_000_000 + 30 * 60_000), 1800, "uden afkrydsede sæt: til nu")
eq(Logic.duration(startedAt: 1_000_000, lastAct: 1_000_000 + 5_000, now: 1_000_000 + 9_000), 60, "mindst 60 sek.")
eq(Logic.duration(startedAt: nil, lastAct: 5, now: 10), nil, "uden start ingen varighed")
eq(Logic.durText(10), "under 1 min", "durText under 1 min")
eq(Logic.durText(2520), "42 min", "durText minutter")
eq(Logic.durText(3600), "1 t 0 min", "durText hel time")
eq(Logic.durText(5700), "1 t 35 min", "durText time og minutter")

let oldRec = LogRecord(profile: .louis, name: "Bryst", groups: ["Bryst"], date: "01.09.2026", ts: 1_600_000_000_000, readiness: 3,
                       entries: [LogEntry(ex: "bench", sets: [LogSet(w: 80, r: 6, rir: 2)])])
let durRec = LogRecord(profile: .louis, name: "Bryst", groups: ["Bryst"], date: "28.10.2026", ts: 1_700_000_000_000, readiness: 3,
                       entries: [LogEntry(ex: "bench", sets: [LogSet(w: 80, r: 6, rir: 2)])],
                       startedAt: 1_699_999_000_000, dur: 2520, utcOffset: 3600)
let durBackup = Backup.serialize(BackupData(sourceVersion: 4, groups: full.groups, incU: 2.5, incL: 5, customEx: [], favs: [],
                                            louis: ProfileData(name: "Louis", ex: [:], log: [oldRec, durRec], deload: 0), buddy: nil))
let durParsed = try Backup.parse(durBackup)
eq(durParsed.louis.log[1].dur, 2520, "varighed bevaret i backup")
eq(durParsed.louis.log[1].startedAt, 1_699_999_000_000, "starttidspunkt bevaret i backup")
eq(durParsed.louis.log[1].utcOffset, 3600, "UTC-forskel bevaret i backup")
eq(durParsed.louis.log[0].dur, nil, "ældre træning uden varighed")
eq(durParsed.louis.log[0].utcOffset, nil, "ældre træning uden UTC-forskel")
eq(durParsed.louis.log[0].startedAt, nil, "ældre træning uden starttidspunkt")
let ixDur = ProfileIndex.build([oldRec, durRec])
eq(ixDur.summaries.map(\.dur), [nil, 2520], "varighed i træningslisten")

// MARK: tal, der ellers kan få appen til at gå ned
eq(jsInt(Double.infinity), 0, "jsInt uendelig")
eq(jsInt(Double.nan), 0, "jsInt NaN")
eq(jsInt(97.5), 98, "jsInt runder som Math.round")
eq(changePct(0, 40), nil, "udvikling fra 0 kan ikke regnes")
eq(changePct(0, 0), nil, "udvikling fra 0 til 0")
eq(changePct(80, 100), 25, "udvikling i procent")
eq(num("inf"), nil, "inf er ikke et tal")
eq(num("nan"), nil, "nan er ikke et tal")
eq(num("72,5"), 72.5, "komma som decimal")

// MARK: strain fra pulsen
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_780_000_000)
    func k(_ back: Int) -> String {
        Readiness.dayKey(cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now))!, calendar: cal)
    }
    func hist(_ pairs: [(Int, Int)]) -> [Int] {
        var h = Strain.emptyHist()
        for (bpm, min) in pairs { h[bpm - Strain.minBpm] += min }
        return h
    }
    // Edwards: hrMax 200 → 100 bpm = 50 % (×1), 130 = 65 % (×2), 150 = 75 % (×3), 170 = 85 % (×4), 190 = 95 % (×5)
    let h = hist([(60, 600), (100, 10), (130, 10), (150, 10), (170, 10), (190, 10)])
    eq(Strain.trimp(h, hrMax: 200), 150, "TRIMP: 10 min i hver zone 1–5")
    eq(Strain.minutes(h), 650, "minutter med puls")
    eq(Strain.hrMax(["a": hist([(60, 500), (185, 3), (199, 1)])]), 185, "maks-puls ignorerer et enkelt minut")
    eq(Strain.hrMax(["a": hist([(60, 500), (110, 5)])]), nil, "for lav maks-puls giver ingen")
    eq(Strain.cardio(h, hrMax: 200), 35, "puls-point: zone 2–5 tæller (0+1+2+3+4) × 10 min × 0,35")
    let d = Strain.daily(["x": h, "y": hist([(150, 20)])], hrMax: 200)
    eq(d.load["y"], 14, "dagsstrain: 20 min i zone 3")
    check(d.full.contains("x") && !d.full.contains("y"), "kun dage med båndet på det meste af dagen er hele")

    // Rollup: gennemsnit foretrækkes, ellers midten af min og maks
    eq(Strain.average(["beatsPerMinuteAvg": "72", "beatsPerMinuteMax": "90"]), 72, "avg-felt")
    eq(Strain.average(["beatsPerMinuteMin": 60, "beatsPerMinuteMax": 80]), 70, "midten af min og maks")
    let json = """
    {"rollupDataPoints":[
      {"startTime":"2026-05-29T10:00:00Z","endTime":"2026-05-29T10:01:00Z","heartRate":{"beatsPerMinuteAvg":"131","beatsPerMinuteMax":"140"}},
      {"startTime":"2026-05-29T10:01:00Z","endTime":"2026-05-29T10:02:00Z","heartRate":{"beatsPerMinuteAvg":131.4}},
      {"startTime":"2026-05-29T10:02:00Z","endTime":"2026-05-29T10:03:00Z"}
    ],"nextPageToken":"n2"}
    """
    var hh: [String: [Int]] = [:]
    let page = Strain.parseRollup(Data(json.utf8), calendar: cal, into: &hh)
    eq(page.points, 3, "vinduer")
    eq(page.used, 2, "vinduer med puls")
    eq(page.next, "n2", "næste side")
    eq(hh["2026-05-29"]?[131 - Strain.minBpm], 2, "to minutter ved 131")
    var hu: [String: [Int]] = [:]
    let unknown = Strain.parseRollup(Data(#"{"rollupDataPoints":[{"startTime":"2026-05-29T10:00:00Z","heartRate":{"foo":1,"bar":2}}]}"#.utf8), calendar: cal, into: &hu)
    check(unknown.points == 1 && unknown.used == 0 && unknown.keys == ["bar", "foo"], "ukendt format opdages")

    // Dagens mål: normal dag = gennemsnit af hele dage de sidste 14 dage (mindst 5), kalibreret mod Bevel
    var daily: [String: Double] = [:]
    var full = Set<String>()
    for b in 1...4 { daily[k(b)] = 36; full.insert(k(b)) }
    daily[k(0)] = 25.6
    eq(Load.today(daily, full: full, readiness: nil, now: now, calendar: cal).baseline, nil, "intet niveau før 5 dage")
    daily[k(5)] = 36; full.insert(k(5))
    daily[k(6)] = 999   // ikke en hel dag: tæller ikke
    daily[k(20)] = 500; full.insert(k(20))   // ældre end 14 dage: tæller ikke
    let t = Load.today(daily, full: full, readiness: nil, now: now, calendar: cal)
    eq(t.baseline, 36, "normal dag")
    eq(t.percent.map { $0.rounded() }, 23, "12.800 skridt uden træning ≈ Bevels 21 %")
    eq(t.range.map { $0.low.rounded() }, 28, "mål fra (Bevel: 29)")
    eq(t.range.map { $0.high.rounded() }, 61, "mål til (Bevel: 63)")
    let tired = Load.today(daily, full: full, readiness: 0, now: now, calendar: cal)
    eq(tired.range.map { $0.high.rounded() }, 48, "lav parathed sænker målet")
    eq(Load.Today.scale(100).rounded(), 63, "100 point ≈ 63 %")
    check(Load.Today.scale(10_000) < 100, "når aldrig 100 %")
    eq(Load.Today.scale(-1), 0, "aldrig under 0")
    eq(Load.targetFactor(readiness: 50), 1, "50 % = normal")

    // Ugen: strain fra puls, sæt fra træningerne
    func rec(_ back: Double, _ ex: String, _ n: Int) -> LogRecord {
        LogRecord(profile: .louis, name: "x", groups: [], date: "", ts: now.timeIntervalSince1970 * 1000 - back * 86_400_000,
                  readiness: 3, entries: [LogEntry(ex: ex, sets: Array(repeating: LogSet(w: 80, r: 6, rir: 2), count: n))])
    }
    let w = Load.week([k(0): 360, k(1): 360], hasPulse: true, logs: [rec(0, "bench", 3), rec(1, "row", 4), rec(9, "squat", 4)],
                      now: now, calendar: cal, EX: EX)
    eq(w.total, 720, "ugens strain")
    eq(w.daily.last, 360, "i dag sidst")
    eq(w.setsPerGroup["Bryst"], 3, "sæt bryst")
    eq(w.setsPerGroup["Ben"], nil, "træning for 9 dage siden tæller ikke")
    eq(w.previousAvg, nil, "ingen sammenligning uden puls for de forrige uger")
    let mean = 720.0 / 7
    let sd = ((5 * mean * mean + 2 * (360 - mean) * (360 - mean)) / 7).squareRoot()
    check(abs((w.monotony ?? 0) - mean / sd) < 1e-9, "monotoni")
    var many: [String: Double] = [:]
    for b in 0..<28 { many[k(b)] = 100 }
    let w2 = Load.week(many, hasPulse: true, logs: [], now: now, calendar: cal, EX: EX)
    eq(w2.previousAvg, 700, "gennemsnit af 3 forrige uger")
    eq(w2.change.map { jsInt($0) }, 0, "uændret")
}

// MARK: parathed og søvn
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_780_000_000)
    func k(_ back: Int) -> String {
        Readiness.dayKey(cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now))!, calendar: cal)
    }
    // For lidt data: lærer stadig.
    var h = HealthDaily()
    for b in 0..<5 { h.hrv[k(b)] = 60; h.rhr[k(b)] = 55 }
    let r0 = Readiness.compute(h, now: now, calendar: cal)
    check(r0.learning && r0.percent == nil, "lærer under 14 dage")
    // 30 normale dage med lidt variation.
    h = HealthDaily()
    for b in 0..<30 {
        h.hrv[k(b)] = b % 2 == 0 ? 55 : 65
        h.rhr[k(b)] = b % 2 == 0 ? 54 : 56
        h.sleep[k(b)] = b % 2 == 0 ? 420 : 460
    }
    let normal = Readiness.compute(h, now: now, calendar: cal)
    check(!normal.learning, "nok data")
    check(abs((normal.percent ?? 0) - 50) < 15, "normal dag omkring 50 %: \(normal.percent ?? -1)")
    // Dårlig nat: lav HRV de sidste dage, høj hvilepuls, kort søvn.
    for b in 0..<4 { h.hrv[k(b)] = 40 }
    h.rhr[k(0)] = 62
    h.sleep[k(0)] = 300
    let bad = Readiness.compute(h, now: now, calendar: cal)
    check((bad.percent ?? 100) < 25, "dårlig dag lav parathed: \(bad.percent ?? -1)")
    check(bad.reasons.contains("HRV under normal") && bad.reasons.contains("Hvilepuls over normal"), "begrundelser")
    eq(bad.sleepMinutes, 300, "nattens søvn")
    check((bad.sleepPercent ?? 100) < 75, "søvn mod gennemsnit")
    // God dag giver over 50, og procenten holder sig inden for 0–100.
    for b in 0..<4 { h.hrv[k(b)] = 80 }
    h.rhr[k(0)] = 50
    h.sleep[k(0)] = 520
    let good = Readiness.compute(h, now: now, calendar: cal)
    check((good.percent ?? 0) > 75 && (good.percent ?? 101) <= 100, "god dag: \(good.percent ?? -1)")

    // Læsning af Google Health-svar
    let sleepJSON = """
    {"dataPoints":[
      {"sleep":{"interval":{"startTime":"2026-05-28T22:10:00Z","endTime":"2026-05-29T05:55:00Z"},"summary":{"minutesAsleep":"412"},"metadata":{"mainSleep":true}}},
      {"sleep":{"interval":{"startTime":"2026-05-29T13:00:00Z","endTime":"2026-05-29T13:40:00.000Z"},"summary":{"minutesAsleep":"38"}}}
    ],"nextPageToken":"abc"}
    """
    let s = Readiness.parseSleep(Data(sleepJSON.utf8), calendar: cal)
    eq(s.nights["2026-05-29"], 412, "hovedsøvn vinder over lur")
    eq(s.next, "abc", "næste side")
    let rhrJSON = """
    {"dataPoints":[{"dailyRestingHeartRate":{"date":{"year":2026,"month":5,"day":29},"beatsPerMinute":"54"}}],"nextPageToken":""}
    """
    let rr = Readiness.parseDaily(Data(rhrJSON.utf8), object: "dailyRestingHeartRate", field: "beatsPerMinute")
    eq(rr.values["2026-05-29"], 54, "hvilepuls som tekst")
    eq(rr.next, nil, "tom token = sidste side")
    let hrvJSON = """
    {"dataPoints":[{"dailyHeartRateVariability":{"date":{"year":2026,"month":5,"day":29},"averageHeartRateVariabilityMilliseconds":61.4}}]}
    """
    eq(Readiness.parseDaily(Data(hrvJSON.utf8), object: "dailyHeartRateVariability", field: "averageHeartRateVariabilityMilliseconds").values["2026-05-29"], 61.4, "HRV som tal")
    eq(Readiness.parseSleep(Data("ikke json".utf8), calendar: cal).nights.count, 0, "ugyldigt svar giver intet")
}

// rpe følger med i backup
do {
    let r = LogRecord(profile: .louis, name: "x", groups: ["Bryst"], date: "01.12.2026", ts: 1_780_000_000_000, readiness: 3,
                      entries: [LogEntry(ex: "bench", sets: [LogSet(w: 80, r: 6, rir: 2)])], rpe: 7)
    let b = Backup.serialize(BackupData(sourceVersion: 4, groups: Catalog.defaultGroups, incU: 2.5, incL: 5, customEx: [], favs: [],
                                        louis: ProfileData(name: "Louis", ex: [:], log: [r], deload: 0), buddy: nil))
    eq(try Backup.parse(b).louis.log[0].rpe, 7, "rpe bevaret i backup")
}

// MARK: Google Health
do {
    let w = GoogleWorkout(name: "Bryst + Triceps", startMs: 1_776_672_000_000, dur: 2520, utcOffset: 3600)
    eq(w.id, "minapp-1776672000000", "id")
    check(!w.isLong, "42 min er ikke lang")
    check(GoogleWorkout(name: "x", startMs: 0, dur: 4 * 3600 + 1, utcOffset: 0).isLong, "over 4 timer er lang")
    let b = w.body()
    let ex = b["exercise"] as! [String: Any]
    let iv = ex["interval"] as! [String: Any]
    eq(iv["startTime"] as? String, "2026-04-20T08:00:00Z", "start i UTC")
    eq(iv["endTime"] as? String, "2026-04-20T08:42:00Z", "slut = start + varighed")
    eq(iv["startUtcOffset"] as? String, "3600s", "UTC-forskel")
    eq(ex["exerciseType"] as? String, "STRENGTH_TRAINING", "type")
    eq(ex["activeDuration"] as? String, "2520s", "varighed")
    eq(ex["displayName"] as? String, "Bryst + Triceps", "displayName er påkrævet")
    check(ex["metricsSummary"] is [String: Any], "metricsSummary er påkrævet")
    eq((b["dataSource"] as? [String: String])?["recordingMethod"], "MANUAL", "indtastet manuelt")
    check(JSONSerialization.isValidJSONObject(b), "gyldig JSON")
    eq(b["name"] as? String, "users/me/dataTypes/exercise/dataPoints/minapp-1776672000000", "name")
    let neg = GoogleWorkout(name: "x", startMs: 0, dur: 60, utcOffset: -18000).body()["exercise"] as! [String: Any]
    eq((neg["interval"] as! [String: Any])["endUtcOffset"] as? String, "-18000s", "negativ UTC-forskel")
}

// Personlige rekorder
do {
    let s1 = LogSet(w: 100, r: 5, rir: 1)      // e1 = 120
    let s2 = LogSet(w: 105, r: 5, rir: 1)      // e1 = 126
    let stats: [String: [StatRow]] = [
        "a": [StatRow(date: "01.01.2026", best: s1, e1: 120, top: 100, vol: 500, sets: 3),
              StatRow(date: "08.01.2026", best: s2, e1: 126, top: 105, vol: 525, sets: 3)],
        "b": [StatRow(date: "02.01.2026", best: LogSet(w: 50, r: 10, rir: 0), e1: 0, top: 50, vol: 500, sets: 3)],
    ]
    let t = Records.table(stats)
    eq(t.count, 1, "rekorder uden 0-1RM")
    eq(t.first?.e1, 126, "bedste 1RM")
    eq(t.first?.date, "08.01.2026", "dato for rekorden")
    let prev: (String) -> Double? = { $0 == "a" ? 126 : nil }
    let hits = Records.hits(entries: [LogEntry(ex: "a", sets: [s1, LogSet(w: 110, r: 5, rir: 1)]),
                                      LogEntry(ex: "c", sets: [s1])],
                            previous: prev, name: { $0.uppercased() })
    eq(hits.count, 1, "kun en ny rekord (første gang tæller ikke)")
    eq(hits.first?.name, "A", "navn")
    eq(hits.first?.set.w, 110, "bedste sæt")
    check(Records.hits(entries: [LogEntry(ex: "a", sets: [s2])], previous: prev, name: { $0 }).isEmpty, "lig med rekorden er ikke ny")
}

// AI-coach: kroppen, svaret og HUSK-linjer
do {
    let w = CoachCore.window([.init(role: "assistant", text: "hej"), .init(role: "user", text: "a"),
                              .init(role: "user", text: "b"), .init(role: "assistant", text: "c")], max: 10)
    eq(w.map(\.role), ["user", "assistant"], "starter med user og lægger to user sammen")
    eq(w.first?.text, "a\n\nb", "sammenlagt tekst")
    let b = CoachCore.body(system: "s", turns: w, effort: "medium", maxTokens: 16000)
    check(JSONSerialization.isValidJSONObject(b), "gyldig JSON")
    eq(b["model"] as? String, "claude-opus-5-5", "model")
    eq(b["fallbacks"] as? String, "default", "fallbacks slået til")
    eq((b["output_config"] as? [String: String])?["effort"], "medium", "effort")
    check(b["thinking"] == nil, "thinking udeladt (adaptiv)")
    let ok = #"{"content":[{"type":"thinking","thinking":"x","signature":"y"},{"type":"text","text":"Hej "},{"type":"text","text":"Louis"}],"stop_reason":"end_turn"}"#
    eq(CoachCore.parse(Data(ok.utf8), status: 200), .text("Hej Louis"), "kun tekstblokke")
    eq(CoachCore.parse(Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8), status: 200), .refusal, "afvisning")
    if case .failure(let m) = CoachCore.parse(Data(#"{"type":"error","error":{"message":"bad"}}"#.utf8), status: 401) {
        check(m.contains("API-nøglen"), "401 forklares")
    } else { check(false, "401 er en fejl") }
    let f = CoachCore.splitFacts("Godt spørgsmål.\nHUSK: Ondt i venstre skulder\n- HUSK: Træner hjemme")
    eq(f.text, "Godt spørgsmål.", "HUSK-linjer fjernes")
    eq(f.facts, ["Ondt i venstre skulder", "Træner hjemme"], "HUSK-linjer bliver forslag")
    let m = CoachCore.morningText(sleepMin: 452, sleepPct: 104.6, readiness: 71, groups: ["Bryst", "Triceps"], target: (52, 60))
    eq(m, "Du sov 7 t 32 min (105 % af din normale nat). Parathed 71 %: klar til en hård dag. I dag: Bryst + Triceps, og gå efter 52–60 % strain.", "morgenbesked")
    check(CoachCore.morningText(sleepMin: nil, sleepPct: nil, readiness: nil, groups: [], target: nil).hasPrefix("God morgen"), "tom morgenbesked")
}

// Fit Score og dailyRollUp
do {
    let a = FitScore.compute(readiness: 60, sleepPercent: 110, weekRatio: 1.0)!
    eq(a.score, 0.5 * 60 + 0.3 * 100 + 0.2 * 100, "vægtet 50/30/20")
    let b = FitScore.compute(readiness: nil, sleepPercent: 80, weekRatio: nil)!
    eq(b.score, 80, "kun søvn")
    check(FitScore.compute(readiness: nil, sleepPercent: nil, weekRatio: 1) == nil, "kræver parathed eller søvn")
    eq(FitScore.balanceScore(1.5)?.rounded(), 60, "130 % + 20 % giver 60")
    eq(FitScore.balanceScore(0.5)?.rounded(), 40, "50 % giver 40")
    let json = #"{"rollupDataPoints":[{"civilStartTime":{"date":{"year":2026,"month":12,"day":7}},"civilEndTime":{"date":{"year":2026,"month":12,"day":8}},"steps":{"countSum":"8432"}},{"civilStartTime":{"date":{"year":2026,"month":12,"day":8}},"weight":{"weightGramsMin":80000,"weightGramsAvg":81250.5}}],"nextPageToken":"x"}"#
    let st = Readiness.parseDailyRollup(Data(json.utf8), object: "steps", prefer: ["sum"])
    eq(st.values["2026-12-07"], 8432, "skridt (tal som tekst)")
    eq(st.next, "x", "næste side")
    let wt = Readiness.parseDailyRollup(Data(json.utf8), object: "weight", prefer: ["avg"])
    eq(wt.values["2026-12-08"], 81250.5, "vægt: gennemsnit foretrækkes")
}

// Strain fra muskler og skridt
do {
    eq(Strain.setEffort(rir: 0, reps: 10), 1, "hårdt sæt")
    eq(Strain.setEffort(rir: 10, reps: 10), 0.4, "mindst 0,4")
    check(Strain.setEffort(rir: 1, reps: 5) > Strain.setEffort(rir: 1, reps: 10), "tungt sæt tæller mere")
    let cal = Calendar(identifier: .gregorian)
    let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 17))!
    let log = LogRecord(profile: .louis, name: "x", groups: ["Ben"], date: "09.12.2026", ts: day.timeIntervalSince1970 * 1000,
                        readiness: 3, entries: [LogEntry(ex: "big", sets: [LogSet(w: 100, r: 8, rir: 0), LogSet(w: 100, r: 8, rir: 0)]),
                                                LogEntry(ex: "small", sets: [LogSet(w: 10, r: 8, rir: 0)])])
    let m = Strain.muscle([log], isBig: { $0 == "big" }, calendar: cal)
    eq(m["2026-12-09"].map { ($0 * 1000).rounded() / 1000 }, 2 * 1.25 + 0.8, "sæt × faktor")
    let c = Strain.combine(hr: ["2026-12-09": 40, "2026-12-08": 30], muscle: m, steps: ["2026-12-09": 9000, "2026-12-07": 5000])
    eq(c["2026-12-09"].map { ($0 * 1000).rounded() / 1000 }, 40 + 3.3 + 17.1, "puls + muskler + skridt")
    eq(c["2026-12-08"], 30, "kun puls")
    check(c["2026-12-07"] == nil, "dage uden puls tæller ikke")
}

// Til webapp-testen
let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try Backup.serialize(BackupData(sourceVersion: 4, groups: full.groups, incU: 2.5, incL: 5, customEx: full.customEx,
                                favs: full.favs,
                                louis: ProfileData(name: "Louis", ex: full.louis.ex, log: Array(louisLog.prefix(5)), deload: 0),
                                buddy: ProfileData(name: "Anna", ex: full.buddy!.ex, log: Array(buddyLog.prefix(2)), deload: 0)))
    .write(to: outDir.appendingPathComponent("v4-sample.json"))

print(failures == 0 ? "Alle tests bestået." : "\(failures) test(s) fejlede.")
exit(failures == 0 ? 0 : 1)
