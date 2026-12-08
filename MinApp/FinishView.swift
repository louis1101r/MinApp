import SwiftUI

/// Slutskærmen efter finish(): "Programmet er justeret" med vægtene talt op fra gammel til ny.
/// Træner I sammen, vises justeringerne per person.
struct FinishView: View {
    @Environment(TrainingStore.self) private var store
    let groups: [FinishGroup]

    private var leadText: String {
        var s = ""
        if let d = store.finishDuration { s = "Træningen varede " + Logic.durText(d) + ". " }
        return s + "Det her ligger klar, næste gang du rammer øvelserne."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Programmet er justeret")
                .displayStyle()
                .fixedSize(horizontal: false, vertical: true)
            Text(leadText)
                .leadStyle()
                .padding(.top, 8)
                .padding(.bottom, 20)

            if let w = store.google.longPending {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Træningen varede \(Logic.durText(w.dur)). Glemte du at trykke Afslut? Den er ikke sendt til Google Health.")
                        .smallMuted()
                    Button("Send alligevel") { store.google.sendLongPending() }
                        .buttonStyle(BlockButtonStyle(outline: true, small: true))
                }
                .padding(.bottom, 20)
            }

            ForEach(groups) { g in
                if groups.count > 1 {
                    SectionTitle(text: g.name)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                        .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 2) }
                }
                if !g.records.isEmpty {
                    RecordsBanner(hits: g.records)
                        .padding(.bottom, 8)
                }
                ForEach(g.items) { a in
                    AdjustmentRow(a: a)
                }
            }

            Button("Færdig") {
                store.google.longPending = nil
                withAnimation(.easeOut(duration: 0.18)) { store.finishGroups = nil }
            }
            .buttonStyle(BlockButtonStyle())
            .padding(.top, 24)
        }
        .foregroundStyle(T.ink)
        .padding(.top, 22)
    }
}

struct AdjustmentRow: View {
    let a: Adjustment
    @State private var shown: Double

    init(a: Adjustment) {
        self.a = a
        _shown = State(initialValue: a.from ?? a.to)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.n)
                    .font(.system(size: 16, weight: .semibold))
                Text(a.msg)
                    .smallMuted()
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if let from = a.from {
                    Text(fmt(from) + " → ")
                }
                CountingNumber(value: shown)
                Text(" kg")
            }
            .font(.system(size: 16, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(T.hair).frame(height: 1) }
        .onAppear {
            withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.6)) {
                shown = a.to
            }
        }
    }

    private var color: Color {
        guard let from = a.from else { return T.ink }
        if a.to > from { return T.blue }
        if a.to < from { return T.red }
        return T.ink
    }
}

/// animateAdjCounters(): tallet tælles op/ned under animationen.
struct CountingNumber: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(fmt(value))
    }
}

/// Nye personlige rekorder på slutskærmen.
struct RecordsBanner: View {
    let hits: [Records.Hit]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(hits.count == 1 ? String("Ny rekord") : String("\(hits.count) nye rekorder"), systemImage: "trophy.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(T.amber)
            ForEach(hits) { h in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.name)
                            .font(.system(size: 15, weight: .semibold))
                        Text("\(fmt(h.set.w)) kg × \(fmt(h.set.r))")
                            .smallMuted()
                    }
                    Spacer(minLength: 0)
                    Text("1RM \(fmt(h.e1.rounded())) kg")
                        .font(.system(size: 15, weight: .semibold))
                    Text("+\(fmt((h.e1 - h.previous).rounded())) kg")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(T.green)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(T.card))
    }
}
