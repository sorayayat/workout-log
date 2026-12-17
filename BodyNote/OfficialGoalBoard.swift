import SwiftUI
import Supabase

private struct GoalSeason: Decodable { let season: String }

private struct GoalStanding: Decodable, Identifiable {
    let id: UUID
    let title, symbol: String
    let place, played, points: Int
}

private struct GoalFixture: Decodable, Identifiable {
    var id: String { fixture }
    let fixture, home_name, away_name, status: String
    let revision: Int
    let home_goals, away_goals: Int?
    let sheet: String?
    let can_submit, can_review: Bool

    var statusLabel: String {
        switch status {
        case "pending": "상대 팀 확인 대기"
        case "approved": "확정"
        case "disputed": "반려 · 재제출 대기"
        default: can_submit ? "결과 제출 가능" : "경기 시작 전"
        }
    }
}

private struct GoalSubmission: Encodable {
    let p_fixture: String
    let p_revision, p_home, p_away: Int
    let p_sheet: String
}

private struct GoalReview: Encodable {
    let p_fixture: String
    let p_revision: Int
    let p_approve: Bool
}

struct OfficialGoalBoard: View {
    let client: SupabaseClient
    @State private var seasons: [String] = []
    @State private var season: String?
    @State private var standings: [GoalStanding] = []
    @State private var matches: [GoalFixture] = []
    @State private var busy = false
    @State private var loaded = false
    @State private var notice: String?

    var body: some View {
        List {
            if let season {
                Section {
                    Menu {
                        ForEach(seasons, id: \.self) { name in
                            Button(name) { run { try await loadBoard(name) } }
                        }
                    } label: { LabeledContent("시즌", value: season) }
                    ForEach(standings) { team in
                        HStack {
                            Text("\(team.place)위").monospacedDigit()
                            Text("\(team.symbol) \(team.title)")
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text("\(team.points) P").bold()
                                Text("\(team.played)경기").font(.caption)
                            }
                        }
                    }
                    if standings.isEmpty { Text("양 팀이 확인한 경기 결과가 아직 없어요.") }
                } footer: {
                    Text("정규 경기의 팀 득점 1골당 1P예요. 승부차기 득점은 제외하고, 누적 득점이 같으면 공동 순위예요.")
                }
                if !matches.isEmpty {
                    Section("내가 대표로 지정된 경기") {
                        ForEach(matches) { match in
                            GoalMatchEditor(match: match) { home, away, sheet in
                                run {
                                    try await client.rpc("goal_submit", params: GoalSubmission(
                                        p_fixture: match.id, p_revision: match.revision,
                                        p_home: home, p_away: away, p_sheet: sheet
                                    )).execute()
                                    try await loadBoard(season)
                                }
                            } review: { approved in
                                run {
                                    try await client.rpc("goal_review", params: GoalReview(
                                        p_fixture: match.id, p_revision: match.revision, p_approve: approved
                                    )).execute()
                                    try await loadBoard(season)
                                }
                            }
                            .id("\(match.id)-\(match.revision)")
                        }
                    }
                }
            } else if loaded {
                ContentUnavailableView("등록된 정규 경기가 없어요", systemImage: "sportscourt",
                                       description: Text("운영자가 정규 일정을 등록하면 시즌이 열려요."))
            }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            Button("새로고침") { run { try await refresh() } }
        }
        .navigationTitle("시즌 팀 득점")
        .disabled(busy)
        .overlay { if busy { ProgressView() } }
        .task { await perform { try await refresh() } }
    }

    @MainActor private func refresh() async throws {
        let result: [GoalSeason] = try await client.rpc("goal_seasons").execute().value
        seasons = result.map(\.season)
        if let next = season.flatMap({ seasons.contains($0) ? $0 : nil }) ?? seasons.first {
            try await loadBoard(next)
        } else {
            season = nil
            matches = []
            standings = []
        }
        loaded = true
    }

    @MainActor private func loadBoard(_ name: String) async throws {
        let params = ["p_season": name]
        let rows: [GoalStanding] = try await client.rpc("goal_board", params: params).execute().value
        let inbox: [GoalFixture] = try await client.rpc("goal_inbox", params: params).execute().value
        season = name
        standings = rows
        matches = inbox
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task { await perform(operation) }
    }

    @MainActor private func perform(_ operation: @MainActor () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do { try await operation() }
        catch { notice = error.localizedDescription }
    }
}

private struct GoalMatchEditor: View {
    let match: GoalFixture
    let submit: (Int, Int, String) -> Void
    let review: (Bool) -> Void
    @State private var home = ""
    @State private var away = ""
    @State private var sheet = ""
    @State private var confirmApproval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(match.home_name) vs \(match.away_name)").font(.headline)
            Text("\(match.fixture) · \(match.statusLabel)").font(.caption)
            if let homeScore = match.home_goals, let awayScore = match.away_goals {
                Text("\(match.home_name) \(homeScore) – \(awayScore) \(match.away_name)")
                Text("기록지 \(match.sheet ?? "")").font(.subheadline)
            }
            if match.can_submit {
                Text("공식 기록지의 최종 득점을 입력해 주세요.").font(.subheadline)
                TextField("\(match.home_name) 득점", text: $home).keyboardType(.numberPad)
                TextField("\(match.away_name) 득점", text: $away).keyboardType(.numberPad)
                TextField("공식 기록지 번호", text: $sheet)
                Button("상대 팀에 확인 요청") {
                    if let h = Int(home), let a = Int(away) { submit(h, a, sheet) }
                }
                .disabled(!validGoals(home) || !validGoals(away) ||
                          !(1...160).contains(sheet.trimmingCharacters(in: .whitespacesAndNewlines).count))
            } else if match.can_review {
                Button("공식 기록지와 대조 후 승인") { confirmApproval = true }
                Button("점수 불일치 · 반려") { review(false) }
            }
        }
        .buttonStyle(.bordered)
        .textFieldStyle(.roundedBorder)
        .confirmationDialog("이 점수를 확정하고 시즌 순위에 반영할까요?", isPresented: $confirmApproval) {
            Button("양 팀 득점 확정") { review(true) }
        }
    }

    private func validGoals(_ text: String) -> Bool {
        guard let value = Int(text) else { return false }
        return (0...99).contains(value)
    }
}
