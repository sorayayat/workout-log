import SwiftUI
import UIKit
import BodyNoteCore

@main
@MainActor
struct BodyNoteApp: App {
    @Environment(\.scenePhase) private var phase
    @StateObject private var store = JournalStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if let message = store.openError {
                    ContentUnavailableView {
                        Label("일지를 열 수 없어요", systemImage: "book.closed")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("다시 열기") { store.reload() }
                    }
                } else {
                    HomeNavigation()
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if let problem = store.inputSaveProblem {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("입력 내용을 아직 기기에 쓰지 못했어요.").font(.subheadline.bold())
                                Text(problem).font(.caption)
                                Button("다시 저장") { try? store.flushInputs() }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            .background(.regularMaterial).accessibilityElement(children: .contain)
                        }
                        if let receipt = store.receipt {
                            JournalReceiptView(receipt: receipt)
                                .id(receipt.id)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(10)
                                .background(.regularMaterial)
                                .task(id: receipt.id) {
                                    try? await Task.sleep(for: .seconds(4))
                                    guard !Task.isCancelled, store.receipt?.id == receipt.id else { return }
                                    store.receipt = nil
                                }
                        }
                    }
                }
            }
            .tint(TrackColor.green)
            .preferredColorScheme(.light)
            .environmentObject(store)
            .environment(\.locale, Locale(identifier: "ko_KR"))
            .onChange(of: phase, initial: true) { _, state in
                if state == .active, store.openError != nil { store.reload() }
                try? store.flushInputs()
                if state == .active, store.openError == nil { store.refreshReminders() }
            }
        }
    }
}

private struct JournalReceiptView: View {
    let receipt: JournalStore.Receipt

    var body: some View {
        if let athlete = receipt.goalAthlete {
            HStack(spacing: 12) {
                GoalCelebrationPlayer(athlete: athlete)
                    .frame(width: 50, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("골!").font(.title3.bold()).foregroundStyle(TrackColor.green)
                    Text(receipt.message)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("골! \(athlete.sport.title) 스킨의 \(athlete.animal.title)")
            .accessibilityValue(receipt.message)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("journal.goalCelebration")
        } else {
            Label(receipt.message, systemImage: "checkmark.circle.fill")
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

private struct HomeNavigation: View {
    @State private var tab = HomeTab.today
    @SceneStorage("ranking.pendingInvitation") private var inviteInput = ""

    var body: some View {
        GeometryReader { window in
            let sidebar = UIDevice.current.userInterfaceIdiom == .pad && window.size.width >= 820
            HStack(spacing: 0) {
                if sidebar {
                    VStack(alignment: .leading, spacing: 6) {
                        tabButtons(sidebar: true)
                        Spacer()
                    }
                    .padding(12).frame(width: 180)
                    .frame(maxHeight: .infinity)
                    .background(TrackColor.cream)
                    Divider()
                }
                VStack(spacing: 0) {
                    TabView(selection: $tab) {
                        NavigationStack { TodayView() }.tag(HomeTab.today).toolbar(.hidden, for: .tabBar)
                        NavigationStack { JournalView() }.tag(HomeTab.journal).toolbar(.hidden, for: .tabBar)
                        NavigationStack { RankingView(inviteInput: $inviteInput) }.tag(HomeTab.ranking).toolbar(.hidden, for: .tabBar)
                        NavigationStack { CoachView() }.tag(HomeTab.coach).toolbar(.hidden, for: .tabBar)
                    }
                    if !sidebar {
                        HStack(spacing: 8) { tabButtons(sidebar: false) }
                            .padding(.horizontal, 12).padding(.vertical, 4)
                            .background(TrackColor.cream).overlay(alignment: .top) { Divider() }
                    }
                }
            }
        }
        .onOpenURL { url in
            guard let code = RankingView.invitationCode(url) else { return }
            inviteInput = code
            tab = .ranking
        }
    }

    private func tabButtons(sidebar: Bool) -> some View {
        ForEach(HomeTab.allCases, id: \.self) { item in
            Button { tab = item } label: {
                Group {
                    if sidebar {
                        Label(item.rawValue, systemImage: item.symbol)
                            .font(.headline)
                            .padding(.horizontal, 12)
                    } else {
                        VStack(spacing: 3) {
                            Image(systemName: item.symbol).font(.title3)
                            Text(item.rawValue).font(.caption.weight(.semibold))
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 47, alignment: sidebar ? .leading : .center)
                .foregroundStyle(tab == item ? TrackColor.green : Color.secondary)
                .background(tab == item ? TrackColor.gray : .clear, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.rawValue)
            .accessibilityAddTraits(tab == item ? .isSelected : [])
        }
    }
}

private enum HomeTab: String, CaseIterable {
    case today = "오늘", journal = "일지", ranking = "랭킹", coach = "코치"

    var symbol: String {
        switch self {
        case .today: return "calendar"
        case .journal: return "list.bullet.rectangle"
        case .ranking: return "trophy"
        case .coach: return "bubble.left.and.bubble.right"
        }
    }
}

@MainActor
final class JournalStore: ObservableObject {
    struct Receipt: Identifiable {
        let id = UUID()
        let message: String
        let didLevelUp: Bool
        let addedXP: Bool
        let goalAthlete: Athlete?
    }

    @Published private(set) var book = Notebook()
    @Published private(set) var openError: String?
    @Published var receipt: Receipt?
    @Published private(set) var sendingCoach = false
    @Published var reminderStatus = ""
    @Published private(set) var inputSaveProblem: String?
    private var pendingInput = false
    private let draftAutosave = DraftAutosave()
    private var reminderRevision = 0
    private var updatingReminders = false
    private let topics: any CoachTopicChoosing
    private let repository: any NotebookRepository
    let media: JournalAttachmentStore

    init(topics: any CoachTopicChoosing = DeviceCoachTopics(), repository: (any NotebookRepository)? = nil) {
        self.topics = topics
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var url = directory.appendingPathComponent("BodyNote/journal.json")
        #if DEBUG && targetEnvironment(simulator)
        if let session = ProcessInfo.processInfo.environment["WORKOUT_LOG_UI_TEST_SESSION"],
           let id = UUID(uuidString: session) {
            url = directory.appendingPathComponent("WorkoutLogUITests/\(id.uuidString)/journal.json")
        }
        #endif
        let file = repository as? NotebookFile ?? NotebookFile(url: url)
        self.repository = repository ?? file
        self.media = file.media
        reload()
    }

    func reload() {
        do {
            if pendingInput { try flushInputs() }
            book = try repository.load()
            openError = nil
        } catch {
            openError = error.localizedDescription
        }
    }

    func update(_ change: (inout Notebook) throws -> Void) throws {
        if let openError { throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: openError]) }
        book = try repository.applying(to: book, change)
        draftAutosave.cancel()
        pendingInput = false
        inputSaveProblem = nil
    }

    /// Draft input remains resumable in memory even if the device is full or locked.
    func flushInputs() throws {
        draftAutosave.cancel()
        guard pendingInput else { return }
        do {
            try repository.save(book)
            pendingInput = false
            inputSaveProblem = nil
        } catch {
            inputSaveProblem = error.localizedDescription
            throw error
        }
    }

    func keep(_ draft: WorkoutDraft) {
        guard book.drafts.first != draft else { return }
        book.keepDraft(draft)
        pendingInput = true
        draftAutosave.schedule { [weak self] in try? self?.flushInputs() }
    }

    func formValue(_ key: String, fallback: String = "") -> String {
        book.formInputs?[key] ?? fallback
    }

    func remember(_ text: String, key: String) throws {
        if book.formInputs?[key] != text {
            if book.formInputs == nil { book.formInputs = [:] }
            book.formInputs?[key] = text
            pendingInput = true
        }
        try flushInputs()
    }

    func rememberSkillTarget(_ text: String, for reading: PerformanceReading) throws {
        if book.skillTargetInput(for: reading) != text {
            try book.rememberSkillTarget(text, for: reading)
            pendingInput = true
        }
        try flushInputs()
    }

    func sendCoach(_ input: String, as athlete: Athlete) async throws {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sendingCoach, !question.isEmpty else { return }
        let key = "chat-" + athlete.animal.rawValue
        sendingCoach = true
        defer { sendingCoach = false }
        let previous = book.coachTurns?.last { $0.athlete.animal == athlete.animal }
        let turn = await TrainingCoach.reply(to: question, athlete: athlete, week: book.tracking(),
                                             previous: previous?.topic, provider: topics, previousTurn: previous)
        try update {
            $0.appendCoachTurn(turn)
            if $0.formInputs?[key] == input { $0.formInputs?[key] = nil }
        }
    }

    func refreshReminders() {
        reminderRevision += 1
        guard !updatingReminders else { return }
        updatingReminders = true
        Task {
            defer { updatingReminders = false }
            var applied = 0
            while applied != reminderRevision {
                applied = reminderRevision
                reminderStatus = await RecoveryNotifications.refresh(book)
            }
        }
    }

    func confirm(_ entry: JournalEntry) throws {
        let previousXP = book.xp
        let previousLevel = book.level
        let previousBadges = book.earnedSkillGoalIDs
        let hadGoal = book.entries.first { $0.id == entry.id }?.reportsPersonalGoal ?? false
        try update { try $0.confirm(entry) }
        let savedGoal = book.entries.first { $0.id == entry.id && $0.reportsPersonalGoal }
        refreshReminders()
        var message = "일지를 저장했어요"
        if book.xp > previousXP { message += " · +10 XP" }
        if book.level > previousLevel { message += " · 레벨 \(book.level)!" }
        let earned = book.earnedSkillGoalIDs.subtracting(previousBadges).count
        if earned > 0 { message += " · 숙련 배지 \(earned)개 획득" }
        receipt = Receipt(message: message, didLevelUp: book.level > previousLevel, addedXP: book.xp > previousXP,
                          goalAthlete: hadGoal ? nil : savedGoal?.appearance(using: book.athlete))
    }
}
