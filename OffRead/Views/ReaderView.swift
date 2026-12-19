import SwiftUI

struct ReaderView: View {
    let book: Book
    @Environment(Player.self) private var player
    @Environment(\.scenePhase) private var phase
    @State private var settings = false
    @State private var confirmExport = false

    var body: some View {
        Group {
            if player.book?.id == book.id {
                transcript
            } else {
                ProgressView()
            }
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Voice and settings", systemImage: "waveform.badge.mic") { settings = true }
                Button("Export narration", systemImage: "square.and.arrow.up") { confirmExport = true }
                    .confirmationDialog("Export full narration?", isPresented: $confirmExport,
                                        titleVisibility: .visible) {
                        Button("Create audio file") { player.export() }
                    } message: {
                        Text("Playback will pause. Keep OffRead open while it creates the CAF file. Longer books can use substantial storage.")
                    }
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .onAppear {
            player.select(book)
            updateIdleTimer()
        }
        .onChange(of: player.preferences.keepAwake) { updateIdleTimer() }
        .onChange(of: phase) { updateIdleTimer() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = phase == .active && player.preferences.keepAwake
    }

    private var transcript: some View {
        let sentences = player.sentences
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(sentences.indices, id: \.self) { number in
                        let active = player.index == number
                        Button {
                            player.jump(to: number)
                        } label: {
                            Text(sentences[number])
                                .font(.system(.title3, design: .serif))
                                .lineSpacing(5)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(active && player.preferences.highlight
                                            ? Color.accentColor.opacity(0.16) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 10))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityHint("Play from this sentence")
                        .id(number)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical)
                .frame(maxWidth: 760)
            }
            .onChange(of: player.index, initial: true) { old, new in
                if old == new {
                    proxy.scrollTo(new, anchor: .center)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TransportView(book: book)
            }
        }
    }
}

private struct TransportView: View {
    let book: Book
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 8) {
            ProgressView(value: book.progress)
            Text(book.position == book.sentenceCount ? "Finished" :
                    "Sentence \(player.index + 1) of \(book.sentenceCount)")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            HStack {
                speedMenu
                    .frame(maxWidth: .infinity)
                HStack(spacing: 16) {
                    Button("Previous sentence", systemImage: "backward.end.fill") { player.skip(-1) }
                        .disabled(player.index == 0)
                    Button(player.playing ? "Pause" : "Play",
                           systemImage: player.playing ? "pause.circle.fill" : "play.circle.fill") {
                        player.toggle()
                    }
                    .font(.system(size: 58))
                    Button("Next sentence", systemImage: "forward.end.fill") { player.skip(1) }
                        .disabled(player.index + 1 >= book.sentenceCount)
                }
                .font(.title2)
                .labelStyle(.iconOnly)
                timerMenu
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial)
    }

    private var speedMenu: some View {
        Menu {
            ForEach([0.35, 0.425, 0.5, 0.575, 0.65, 0.75], id: \.self) { rate in
                Button(speedLabel(rate)) { player.preferences.options.rate = rate }
            }
        } label: {
            Text(speedLabel(player.preferences.options.rate))
                .font(.subheadline.bold()).minimumScaleFactor(0.7)
        }
        .accessibilityLabel("Speech rate")
        .accessibilityValue(speedLabel(player.preferences.options.rate))
    }

    private func speedLabel(_ rate: Double) -> String {
        (rate * 2).formatted(.number.precision(.fractionLength(1...2))) + "×"
    }

    private var timerMenu: some View {
        Menu {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) minutes") { player.setTimer(minutes: minutes) }
            }
            Button("Turn off") { player.setTimer(minutes: nil) }
        } label: {
            if let deadline = player.deadline {
                Text(deadline, style: .timer)
                    .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                Image(systemName: "moon.zzz").font(.title3)
            }
        }
        .accessibilityLabel("Sleep timer")
    }
}
