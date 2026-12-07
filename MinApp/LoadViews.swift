import SwiftUI

/// Slutskærmen: "Hvor hård var træningen?" 1–10 i to rækker á fem.
struct RPEPicker: View {
    let value: Int?
    let onPick: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                row(1...5)
                Rectangle().fill(T.ink).frame(height: 1)
                row(6...10)
            }
            .fixedSize(horizontal: false, vertical: true)
            .overlay(Rectangle().strokeBorder(T.ink, lineWidth: 2))
            Text(value.map { "\($0) · " + Load.label($0) } ?? "Tryk et tal. 1 = meget let, 10 = maksimal.")
                .smallMuted()
        }
    }

    private func row(_ r: ClosedRange<Int>) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(r), id: \.self) { n in
                let on = value == n
                Button {
                    onPick(n)
                } label: {
                    Text("\(n)")
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(on ? T.onInk : T.ink)
                        .background(on ? T.ink : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                if n < r.upperBound {
                    Rectangle().fill(T.ink).frame(width: 1)
                }
            }
        }
    }
}

/// Udvikling: belastning de sidste 7 dage, monotoni, strain og sæt per muskelgruppe.
struct LoadSection: View {
    let week: Load.Week

    var body: some View {
        Sec {
            SectionTitle(text: "Belastning de sidste 7 dage")
            if week.total == 0 && week.unrated == 0 {
                Text("Giv dine træninger en karakter fra 1 til 10 på slutskærmen, så regnes belastningen ud her.")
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
                if week.unrated > 0 {
                    Text("\(week.unrated) træning(er) uden karakter tæller ikke med.")
                        .smallMuted()
                }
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

            Text("Belastning = hvor hård træningen var (1–10) × minutter. Monotoni = dagsgennemsnit ÷ spredning over ugen, og strain = uge × monotoni. Høj belastning, der er ens dag efter dag, hænger sammen med overtræning. 10 eller flere sæt om ugen per muskelgruppe giver typisk mere muskelvækst end færre.")
                .smallMuted()
                .padding(.top, 6)
        }
    }

    private func points(_ v: Double) -> String {
        String(jsInt(v))
    }

    private var changeText: String {
        guard let c = week.change else {
            return "Sammenligning med de forrige uger kommer, når du har 4 ugers træning."
        }
        let sign = c > 0 ? "+" : ""
        return sign + String(jsInt(c)) + " % mod gennemsnittet af de 3 forrige uger"
    }

    private var monotonyText: String {
        guard let m = week.monotony, let s = week.strain else {
            return "Monotoni og strain kræver træning på mere end én dag."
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
