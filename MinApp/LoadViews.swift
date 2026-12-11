import SwiftUI

/// Udvikling: belastning de sidste 7 dage, monotoni, strain og sæt per muskelgruppe.
struct LoadSection: View {
    let week: Load.Week

    var body: some View {
        Sec {
            SectionTitle(text: "Strain de sidste 7 dage")
            if !week.hasPulse {
                Text("Strain regnes ud fra pulsen fra Fitbit Air. Den kommer, når appen har adgang til søvn og puls under Program → Google Health. Den måles kun for dig, ikke for makker.")
                    .smallMuted()
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(points(week.total))
                        .font(.system(size: 34, weight: .heavy))
                        .monospacedDigit()
                    Text("point")
                        .smallMuted()
                }
                Text(changeText)
                    .smallMuted()
                DailyBars(values: week.daily)
                    .padding(.top, 4)
                Text(monotonyText)
                    .smallMuted()
            }

            if !week.setsPerGroup.isEmpty {
                SectionTitle(text: "Sæt per muskelgruppe")
                    .padding(.top, 10)
                VStack(spacing: 0) {
                    ForEach(Catalog.tg.filter { (week.setsPerGroup[$0] ?? 0) > 0 }, id: \.self) { g in
                        let n = week.setsPerGroup[g] ?? 0
                        HStack {
                            Text(g)
                                .font(.system(size: 15))
                            Spacer()
                            Text("\(n) sæt")
                                .font(.system(size: 15, weight: n >= 10 ? .bold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(n >= 10 ? T.ink : T.muted)
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(T.hair).frame(height: 1) }
                    }
                }
            }

            Text("Strain = skridt + minutter i pulszoner over zone 1 (høje zoner tæller mest) + dine sæt (hårdere og tungere sæt tæller mere), kalibreret mod Bevel. Monotoni = dagsgennemsnit ÷ spredning over ugen, og strain = uge × monotoni. Høj belastning, der er ens dag efter dag, hænger sammen med overtræning. 10 eller flere sæt om ugen per muskelgruppe giver typisk mere muskelvækst end færre.")
                .smallMuted()
                .padding(.top, 6)
        }
    }

    private func points(_ v: Double) -> String {
        String(jsInt(v))
    }

    private var changeText: String {
        guard let c = week.change else {
            return "Sammenligning med de forrige uger kommer, når der er puls for de fleste af dagene."
        }
        let sign = c > 0 ? "+" : ""
        return sign + String(jsInt(c)) + " % mod gennemsnittet af de 3 forrige uger"
    }

    private var monotonyText: String {
        guard let m = week.monotony, let s = week.strain else {
            return "Monotoni kræver puls for flere dage."
        }
        return "Monotoni " + fmt(jsRound(m * 10) / 10) + " · strain " + points(s)
    }
}

/// Søjler for de sidste 7 dage, med ugedagens forbogstav under.
struct DailyBars: View {
    let values: [Double]

    var body: some View {
        let mx = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 4) {
                    Rectangle()
                        .fill(i == values.count - 1 ? T.blue : T.ink.opacity(v > 0 ? 0.25 : 0.08))
                        .frame(height: max(3, CGFloat(v / mx) * 70))
                    Text(dayLetter(i))
                        .font(.system(size: 11))
                        .foregroundStyle(T.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 92, alignment: .bottom)
    }

    private func dayLetter(_ i: Int) -> String {
        var cal = Calendar.current
        cal.locale = Locale(identifier: "da_DK")
        let back = values.count - 1 - i
        guard let d = cal.date(byAdding: .day, value: -back, to: Date()) else { return "" }
        let w = cal.component(.weekday, from: d)
        let symbols = cal.veryShortWeekdaySymbols
        return symbols.indices.contains(w - 1) ? symbols[w - 1].uppercased() : ""
    }
}

/// Forsiden: Parathed, Belastning og Søvn som tre cirkler med procent i midten. Tryk for forklaring.
struct TodayRings: View {
    /// nil uden pulsdata.
    let today: Load.Today?
    let readiness: Readiness.Result?
    /// Vises under Parathed og Søvn, når der ikke er data fra Google Health.
    let hint: String?
    var fit: FitScore.Result? = nil
    /// Skridt i dag, seneste vægt (kg) og fedtprocent.
    var steps: Double? = nil
    var weight: Double? = nil
    var bodyFat: Double? = nil
    @State private var selected = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if fit != nil || steps != nil || weight != nil {
                fitHeader
            }
            HStack(alignment: .top, spacing: 10) {
                readinessRing
                strainRing
                sleepRing
            }
            if let t = targetLine {
                Text(t)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(T.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(explanation)
                .smallMuted()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var fitHeader: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if let f = fit {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Fit Score")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(T.muted)
                    Text(String(jsInt(f.score)))
                        .font(.system(size: 44, weight: .light, design: .serif))
                        .foregroundStyle(T.ink)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                if let s = steps {
                    Label(Self.thousands(s) + " skridt", systemImage: "figure.walk")
                }
                if let w = weight {
                    Label(fmt((w * 10).rounded() / 10) + " kg" + (bodyFat.map { " · " + fmt(($0 * 10).rounded() / 10) + " % fedt" } ?? ""),
                          systemImage: "scalemass")
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(T.muted)
        }
    }

    static func thousands(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "da_DK")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(jsInt(v))
    }

    /// "Gå efter 85–115 % strain i dag. Du har sovet godt."
    private var targetLine: String? {
        guard let r = today?.range else { return nil }
        var s = "Gå efter " + String(jsInt(r.low)) + "–" + String(jsInt(r.high)) + " % strain i dag."
        if let rd = readiness, !rd.learning {
            if let w = rd.reasons.first(where: { $0.contains("under") || $0.contains("Kortere") || $0.contains("Hvilepuls") }) {
                s += " " + w + ", så tag det lidt roligere."
            } else if (rd.sleepPercent ?? 0) >= 100 {
                s += " Du har sovet godt."
            } else if rd.reasons.contains("HRV over normal") {
                s += " Din HRV er over normal."
            }
        }
        return s
    }

    private var strainRing: some View {
        if let t = today, let p = t.percent {
            let sub = t.range.map { "Mål " + String(jsInt($0.low)) + "–" + String(jsInt($0.high)) + " %" } ?? ""
            return ring(1, title: "Strain", progress: p / 100, color: T.blue, center: String(jsInt(p)) + " %", subtitle: sub)
        }
        let sub = today != nil ? "Lærer dit niveau" : (hint ?? "Kræver puls")
        return ring(1, title: "Strain", progress: nil, color: T.muted, center: "–", subtitle: sub)
    }

    private var readinessRing: some View {
        if let r = readiness, let p = r.percent {
            let color = p >= 67 ? T.green : (p >= 34 ? T.amber : T.red)
            let word = p >= 67 ? "Klar" : (p >= 34 ? "Normal" : "Tag det roligt")
            return ring(0, title: "Parathed", progress: p / 100, color: color,
                        center: String(jsInt(p)) + " %", subtitle: word)
        }
        let sub = readiness?.learning == true ? "Lærer dit niveau" : (hint ?? "Ingen data endnu")
        return ring(0, title: "Parathed", progress: nil, color: T.muted, center: "–", subtitle: sub)
    }

    private var sleepRing: some View {
        if let m = readiness?.sleepMinutes {
            let pct = readiness?.sleepPercent
            let color = (pct ?? 100) >= 90 ? T.green : ((pct ?? 100) >= 75 ? T.amber : T.red)
            return ring(2, title: "Søvn", progress: pct.map { $0 / 100 }, color: color,
                        center: pct.map { String(jsInt($0)) + " %" } ?? "–", subtitle: Logic.durText(m * 60))
        }
        let sub = hint ?? "Ingen søvn i nat endnu"
        return ring(2, title: "Søvn", progress: nil, color: T.muted, center: "–", subtitle: sub)
    }

    private func ring(_ i: Int, title: String, progress: Double?, color: Color, center: String, subtitle: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { selected = i }
        } label: {
            Ring(progress: progress, color: color, center: center, title: title, subtitle: subtitle, selected: selected == i)
        }
        .buttonStyle(PressScaleStyle())
    }

    private var explanation: String {
        switch selected {
        case 0:
            var s = "Parathed: hvor klar kroppen er i dag, ud fra nattens HRV, hvilepuls og søvn mod dit eget niveau de sidste 60 dage. 50 % er en normal dag."
            if let r = readiness, !r.reasons.isEmpty {
                s += " I dag: " + r.reasons.joined(separator: ", ").lowercased() + "."
            } else if readiness?.learning == true {
                s += " Appen skal bruge mindst 14 dage med data, før dit niveau er pålideligt."
            }
            return s
        case 2:
            return "Søvn: nattens søvn mod dit gennemsnit de sidste 60 nætter. Tallet under er den tid, du faktisk sov."
        default:
            var s = "Strain: hvor hårdt kroppen har arbejdet i dag: skridt, puls over zone 1 og dine sæt (hårdere og tungere sæt tæller mere), kalibreret mod Bevel. Skalaen går fra 0 til 100 %, men når aldrig 100: jo højere, jo sværere at komme op. En almindelig dag ligger omkring 20–40 %. Målet går fra lidt under din normale dag de sidste 14 dage til godt det dobbelte og justeres efter din parathed. Pulsen og skridtene kommer, når båndet har synkroniseret, så tallet halter lidt efter."
            if let t = today, t.baseline == nil {
                s += " Appen skal bruge mindst 7 dage med båndet på det meste af dagen, før dit niveau er pålideligt."
            }
            return s
        }
    }
}

struct Ring: View {
    let progress: Double?
    let color: Color
    let center: String
    let title: String
    let subtitle: String
    let selected: Bool
    @State private var shown: Double = 0

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(T.hair, lineWidth: 4)
                Circle()
                    .trim(from: 0, to: shown)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(center)
                    .font(.system(size: 22, weight: .light))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 12)
                    .foregroundStyle(progress == nil ? T.muted : T.ink)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(4)
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(T.ink)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(T.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle()
                .fill(selected ? T.ink : Color.clear)
                .frame(height: 2)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onAppear { animate(to: progress) }
        .onChange(of: progress) { _, v in animate(to: v) }
    }

    private func animate(to v: Double?) {
        withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.9)) {
            shown = min(max(v ?? 0, 0), 1)
        }
    }
}
