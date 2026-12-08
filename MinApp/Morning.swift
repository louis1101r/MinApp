import BackgroundTasks
import SwiftUI
import UserNotifications

/// Morgenbeskeden: en lokal notifikation, når nattens søvn er kommet fra Google Health.
/// iOS vækker appen med baggrundsopdatering (BGAppRefreshTask). Ingen push-server, så iOS bestemmer
/// det præcise tidspunkt. Appen må ikke være lukket helt (stryget væk) og Baggrundsopdatering skal være slået til.
enum Morning {
    static let taskId = "com.louis.MinApp.morning"
    static let enabledKey = "morning_enabled"
    static let aiKey = "morning_ai"
    static let lastKey = "morning_last_day"
    /// Beskeden sendes mellem 05:30 og 11:00.
    static let start = (h: 5, m: 30)
    static let endHour = 11

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static var useAI: Bool {
        UserDefaults.standard.object(forKey: aiKey) as? Bool ?? true
    }

    static func todayKey(_ now: Date = Date()) -> String {
        Readiness.dayKey(now, calendar: .current)
    }

    static func sentToday(_ now: Date = Date()) -> Bool {
        UserDefaults.standard.string(forKey: lastKey) == todayKey(now)
    }

    static func inWindow(_ now: Date = Date()) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return mins >= start.h * 60 + start.m && mins < endHour * 60
    }

    /// Skal kaldes, før appen er færdig med at starte (MinAppApp.init).
    static func register(_ run: @escaping @Sendable () async -> Bool) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            schedule()
            let work = Task {
                let ok = await run()
                task.setTaskCompleted(success: ok)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    /// Bed iOS om at vække appen: næste morgen kl. 05:30, eller om 20 min, hvis vi venter på søvnen i dag.
    static func schedule(_ now: Date = Date()) {
        guard enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
            return
        }
        let cal = Calendar.current
        let todayStart = cal.date(bySettingHour: start.h, minute: start.m, second: 0, of: now) ?? now
        let next: Date
        if now < todayStart {
            next = todayStart
        } else if inWindow(now) && !sentToday(now) {
            next = now.addingTimeInterval(20 * 60)
        } else {
            next = cal.date(byAdding: .day, value: 1, to: todayStart) ?? now.addingTimeInterval(86_400)
        }
        let req = BGAppRefreshTaskRequest(identifier: taskId)
        req.earliestBeginDate = next
        try? BGTaskScheduler.shared.submit(req)
    }

    static func post(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: "morning-" + todayKey(), content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }
}

extension TrainingStore {
    /// Køres af baggrundsopdateringen. Sender morgenbeskeden én gang om dagen, når søvnen er hentet.
    func morningCheck(force: Bool = false) async -> Bool {
        let now = Date()
        if !force {
            guard Morning.enabled, !Morning.sentToday(now), Morning.inWindow(now) else { return true }
        }
        await google.refreshHealth()
        let r = healthReadiness()
        // Uden nattens søvn venter vi (forsøger igen om 20 min), undtagen ved test.
        if !force && r?.sleepMinutes == nil { return true }
        let rec = recommend()
        let fallback = CoachCore.morningText(sleepMin: r?.sleepMinutes, sleepPct: r?.sleepPercent,
                                             readiness: r?.percent, groups: rec.groups, target: todayLoad()?.range)
        var body = fallback
        if Morning.useAI && coach.hasKey, let ai = await coach.briefing(context: coachContext(), timeout: 22) {
            body = ai
        }
        await Morning.post(title: HomeView.greeting(now), body: body)
        if !force { UserDefaults.standard.set(Morning.todayKey(now), forKey: Morning.lastKey) }
        return true
    }
}

/// Afsnittet på Program-fanen: AI-coach (API-nøgle) og morgenbesked.
struct CoachSettingsSection: View {
    @Environment(TrainingStore.self) private var store
    @State private var key = ""
    @State private var morning = Morning.enabled
    @State private var useAI = Morning.useAI
    @State private var testing = false

    var body: some View {
        let c = store.coach
        Sec {
            SectionTitle(text: "AI-coach")
            if c.hasKey {
                Text("API-nøglen er gemt i telefonens nøglering. Dine træninger, søvn, HRV og strain sendes til Anthropic, når du skriver til coachen.")
                    .smallMuted()
                Button("Fjern nøglen") { c.removeKey() }
                    .buttonStyle(BlockButtonStyle(outline: true, small: true))
            } else {
                Text("Lav en API-nøgle på console.anthropic.com (Settings → API Keys) og indsæt den her. Den gemmes kun i telefonens nøglering og sendes kun til Anthropic. Hver besked koster lidt på din Anthropic-konto.")
                    .smallMuted()
                SecureField("", text: $key, prompt: Text("sk-ant-…").foregroundColor(Color(white: 0.69)))
                    .font(.system(size: 16))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.wash))
                Button("Gem nøglen") {
                    c.setKey(key)
                    key = ""
                }
                .buttonStyle(BlockButtonStyle(small: true))
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        Sec {
            SectionTitle(text: "Morgenbesked")
            Text("En notifikation om morgenen, når nattens søvn er kommet fra Google Health: hvordan du sov, din parathed og hvad du skal træne. iOS bestemmer det præcise tidspunkt, og appen må ikke være lukket helt (stryget væk).")
                .smallMuted()
            Toggle("Send morgenbesked", isOn: $morning)
                .font(.system(size: 15, weight: .medium))
                .tint(T.blue)
                .onChange(of: morning) { _, v in
                    UserDefaults.standard.set(v, forKey: Morning.enabledKey)
                    Morning.schedule()
                }
            if c.hasKey {
                Toggle("Skrevet af AI-coachen", isOn: $useAI)
                    .font(.system(size: 15, weight: .medium))
                    .tint(T.blue)
                    .onChange(of: useAI) { _, v in UserDefaults.standard.set(v, forKey: Morning.aiKey) }
            }
            Button(testing ? "Sender…" : "Send en test nu") {
                testing = true
                Task {
                    _ = await store.morningCheck(force: true)
                    testing = false
                }
            }
            .buttonStyle(BlockButtonStyle(outline: true, small: true))
            .disabled(testing)
        }
    }
}
