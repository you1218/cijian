import SwiftUI

struct ReviewView: View {
    @EnvironmentObject private var model: AppModel
    let deck: DeckSummary
    @State private var session: StudySession?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let session {
                ReviewSessionView(deck: deck, session: session)
            } else if let loadError {
                ContentUnavailableView(L10n.t("打不开这组卡片", "Can't open these cards"), systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView(L10n.t("正在打开牌组…", "Opening deck…"))
            }
        }
        .task {
            guard session == nil else { return }
            do {
                session = try model.makeStudySession(deck: deck)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

private struct ReviewSessionView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let deck: DeckSummary
    @ObservedObject var session: StudySession

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if session.finished {
                    finishedState
                } else if let card = session.card {
                    CardWebView(
                        html: CardRenderer.document(
                            body: session.showingAnswer ? card.answerHTML : card.questionHTML,
                            css: card.css,
                            night: colorScheme == .dark
                        ),
                        baseURL: model.collectionService.mediaURL
                    )
                    .id("\(card.id)-\(session.showingAnswer)")
                    .onAppear { playCardAudio(card) }
                    .onChange(of: card.id) { _, _ in playCardAudio(card) }
                    .onChange(of: session.showingAnswer) { _, _ in playCardAudio(card) }
                    Divider()
                    controls
                } else {
                    ProgressView(L10n.t("正在取下一张卡片…", "Loading the next card…"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle(deck.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.t("结束", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text(L10n.t("已背 \(session.reviewed) 个", "\(session.reviewed) studied"))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .alert(L10n.t("无法保存这次复习", "Couldn't save this review"), isPresented: Binding(
                get: { session.errorText != nil },
                set: { if !$0 { session.errorText = nil } }
            )) {
                Button(L10n.t("好", "OK"), role: .cancel) {}
            } message: {
                Text(session.errorText ?? "")
            }
            .onDisappear {
                SoundPlayer.shared.stop()
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if session.showingAnswer {
                HStack(spacing: 8) {
                    ForEach(Rating.allCases, id: \.rawValue) { rating in
                        Button {
                            session.answer(rating)
                        } label: {
                            VStack(spacing: 4) {
                                Text(rating.title).font(.subheadline.weight(.semibold))
                                Text(session.intervalLabel(rating)).font(.caption2)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(tint(for: rating))
                    }
                }
            } else {
                Button {
                    session.reveal()
                } label: {
                    Text(L10n.t("显示答案", "Show answer"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .glassActionButton(prominent: true)
            }
        }
        .padding(12)
        .background(.bar)
    }

    private var finishedState: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)
            Text(L10n.t("这组今天背完了", "This deck is done for today"))
                .font(.title2.weight(.semibold))
            Text(L10n.t("今天已背 \(session.reviewed) 个。", "Studied \(session.reviewed) cards today."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(L10n.t("返回牌组", "Back to deck")) { dismiss() }
                .glassActionButton(prominent: true)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func playCardAudio(_ card: StudyCard) {
        let html = session.showingAnswer ? card.answerHTML : card.questionHTML
        SoundPlayer.shared.play(files: CardRenderer.soundFiles(in: html), in: model.collectionService.mediaURL)
    }

    private func tint(for rating: Rating) -> Color {
        switch rating {
        case .again: return .red
        case .hard: return .orange
        case .good: return .blue
        case .easy: return .green
        }
    }
}
