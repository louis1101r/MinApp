import SwiftUI

/// Coach-fanen: chat med AI-coachen, dagens besked og det, coachen husker.
struct CoachView: View {
    @Environment(TrainingStore.self) private var store
    @State private var input = ""
    @State private var showMemory = false
    @FocusState private var focused: Bool

    var body: some View {
        let c = store.coach
        VStack(alignment: .leading, spacing: 0) {
            Text("Coach")
                .displayStyle(28)
            Text("Spørg om din træning. Coachen ser dine træninger, rekorder, søvn, HRV og strain. Det er ikke lægefaglige råd.")
                .leadStyle()
                .padding(.top, 8)

            if !c.hasKey {
                Sec {
                    SectionTitle(text: "Kom i gang")
                    Text("Coachen bruger Claude fra Anthropic og skal have din egen API-nøgle. Indsæt den under Program → AI-coach. Den gemmes kun på telefonen.")
                        .smallMuted()
                    Button("Gå til Program") { store.tab = .set }
                        .buttonStyle(BlockButtonStyle(outline: true, small: true))
                }
            } else {
                HStack(spacing: 8) {
                    Button(c.busy ? "Tænker…" : "Dagens besked") {
                        Task { await c.briefingToChat(context: store.coachContext()) }
                    }
                    .buttonStyle(BlockButtonStyle(outline: true, small: true))
                    .disabled(c.busy)
                    Button(showMemory ? "Skjul hukommelse" : "Hukommelse (\(c.facts.count))") {
                        withAnimation(.easeOut(duration: 0.18)) { showMemory.toggle() }
                    }
                    .buttonStyle(BlockButtonStyle(outline: true, small: true))
                }
                .padding(.top, 16)

                if showMemory { memory(c) }

                ForEach(c.proposals, id: \.self) { p in
                    Sec {
                        SectionTitle(text: "Skal coachen huske det her?")
                        Text(p)
                            .font(.system(size: 15))
                            .foregroundStyle(T.ink)
                        HStack(spacing: 8) {
                            Button("Husk det") { c.approve(p) }
                                .buttonStyle(BlockButtonStyle(small: true))
                            Button("Nej tak") { c.reject(p) }
                                .buttonStyle(BlockButtonStyle(outline: true, small: true))
                        }
                    }
                }

                VStack(spacing: 10) {
                    ForEach(c.messages) { m in
                        Bubble(message: m)
                    }
                    if c.busy {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Coachen tænker…").smallMuted()
                            Spacer()
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.top, 16)

                if let e = c.error {
                    Text(e)
                        .font(.system(size: 13))
                        .foregroundStyle(T.red)
                        .padding(.top, 10)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("", text: $input, prompt: Text("Skriv til coachen").foregroundColor(T.muted), axis: .vertical)
                        .font(.system(size: 16))
                        .lineLimit(1...6)
                        .focused($focused)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(T.card))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(T.line, lineWidth: 1))
                    Button {
                        let text = input
                        input = ""
                        focused = false
                        Task {
                            let ok = await c.send(text, context: store.coachContext())
                            if !ok && input.isEmpty { input = text }
                        }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(T.onAccent)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(T.blue))
                    }
                    .buttonStyle(PressScaleStyle())
                    .disabled(c.busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(c.busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
                }
                .padding(.top, 14)

                if !c.messages.isEmpty {
                    Button("Ryd samtalen") { c.clearChat() }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(T.muted)
                        .padding(.top, 14)
                }
            }
        }
        .foregroundStyle(T.ink)
        .padding(.top, 22)
    }

    private func memory(_ c: Coach) -> some View {
        Sec {
            SectionTitle(text: "Det husker coachen om dig")
            if c.facts.isEmpty {
                Text("Intet endnu. Fortæl fx om skader, udstyr eller mål, så foreslår coachen at huske det. Du godkender altid først.")
                    .smallMuted()
            }
            ForEach(c.facts) { f in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(f.text)
                        .font(.system(size: 15))
                        .foregroundStyle(T.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        c.deleteFact(f)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(T.muted)
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel("Slet")
                }
                .padding(.vertical, 4)
            }
        }
    }
}

private struct Bubble: View {
    let message: CoachMessage

    var body: some View {
        let mine = message.role == "user"
        HStack {
            if mine { Spacer(minLength: 40) }
            Text(message.text)
                .font(.system(size: 15))
                .foregroundStyle(mine ? T.onAccent : T.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(mine ? T.blue : T.card)
                        .shadow(color: Color.black.opacity(mine ? 0 : 0.05), radius: 10, x: 0, y: 4)
                )
            if !mine { Spacer(minLength: 40) }
        }
    }
}
