import SwiftUI
import Supabase
import BodyNoteCore

private enum RankingPeriod: String, CaseIterable {
    case day, week, month
    var title: String {
        switch self { case .day: "오늘"; case .week: "이번 주"; case .month: "이번 달" }
    }
}

private struct RankingProfile: Decodable {
    let nickname: String
    let team_name: String?
}

private struct RankingRow: Decodable, Identifiable {
    let id: UUID
    let title: String
    let animal: Animal?
    let sport: TrainingSport?
    let symbol: String?
    let score: Double
    let place: Int

    var athlete: Athlete {
        var value = Athlete()
        value.animal = animal ?? .cat
        value.sport = sport ?? .running
        return value
    }
}

private enum RankingService {
    static let scheme = "io.github.sorayayat.bodynote"
    static let callback = URL(string: scheme + "://auth/callback")!
    static let client: SupabaseClient? = {
        let info = Bundle.main.infoDictionary
        guard let raw = info?["RankingProjectURL"] as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil,
              let key = info?["RankingPublishableKey"] as? String, key.hasPrefix("sb_publishable_")
        else { return nil }
        return SupabaseClient(supabaseURL: url, supabaseKey: key)
    }()

    static func code(in text: String) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: trimmed) { return id }
        guard let url = URL(string: trimmed), url.scheme == scheme, url.host == "invite",
              url.pathComponents.count == 2 else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}

struct RankingView: View {
    @Binding var inviteInput: String
    @EnvironmentObject private var journal: JournalStore
    @State private var signedIn = false
    @State private var profile: RankingProfile?
    @State private var profileLoaded = false
    @State private var nickname = ""
    @State private var period = RankingPeriod.week
    @State private var teams = false
    @State private var rows: [RankingRow] = []
    @State private var invitation: UUID?
    @State private var invitationKind = "친구"
    @State private var teamName = ""
    @State private var teamSymbol = "🦊"
    @State private var busy = false
    @State private var notice: String?
    @State private var leaving = false

    static func invitationCode(_ url: URL) -> String? {
        RankingService.code(in: url.absoluteString)?.uuidString
    }

    var body: some View {
        List {
            if let client = RankingService.client {
                if !signedIn {
                    Section("친구와 운동 기록 비교") {
                        Text("로그인하면 친구를 초대하고 인증한 운동의 순위를 볼 수 있어요.")
                        Button("카카오계정으로 로그인") { login(.kakao, client) }
                        Button("Apple로 로그인") { login(.apple, client) }
                        if !inviteInput.isEmpty { Text("받은 초대는 로그인 후 수락할 수 있어요.") }
                    }
                } else if let profile {
                    NavigationLink {
                        OfficialGoalBoard(client: client)
                    } label: {
                        Label("시즌 팀 득점", systemImage: "sportscourt")
                    }
                    Section {
                        Picker("랭킹", selection: $teams) {
                            Text("개인전").tag(false); Text("팀전").tag(true)
                        }.pickerStyle(.segmented)
                        Picker("집계 기간", selection: $period) {
                            ForEach(RankingPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                        if rows.isEmpty {
                            Text(teams ? "팀을 만들거나 팀 초대를 수락해 주세요." : "아직 순위가 없어요.")
                        }
                        ForEach(rows) { row in
                            HStack {
                                Text("\(row.place)위").monospacedDigit()
                                if let symbol = row.symbol { Text(symbol).font(.title2) }
                                else { RecordPortrait(athlete: row.athlete, size: 36) }
                                Text(row.title)
                                Spacer()
                                Text("\(row.score.formatted(.number.precision(.fractionLength(0...1)))) XP")
                                    .monospacedDigit()
                            }
                        }
                    } footer: {
                        Text(teams ? "나와 친구가 속한 팀의 현재 팀원 평균이에요." : "나와 수락한 친구들의 인증 운동 점수예요.")
                    }
                    Section("친구 초대") {
                        Button("친구 초대 만들기") { makeInvite("friend", client) }
                        TextField("받은 초대 코드 또는 링크", text: $inviteInput)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("초대 수락") {
                            guard let id = RankingService.code(in: inviteInput) else { return }
                            perform {
                                let kind: String = try await client.rpc("ranking_accept", params: ["p_code": id.uuidString]).execute().value
                                inviteInput = ""
                                try await reload(client)
                                notice = kind == "team" ? "팀에 가입했어요." : "친구가 되었어요."
                            }
                        }.disabled(RankingService.code(in: inviteInput) == nil)
                    }
                    Section("내 팀") {
                        if let name = profile.team_name {
                            Text(name)
                            Button("팀 초대 만들기") { makeInvite("team", client) }
                            Button("팀 나가기", role: .destructive) { leaving = true }
                        } else {
                            TextField("팀 이름", text: $teamName)
                            Picker("팀 심볼", selection: $teamSymbol) {
                                ForEach(["🦊","🐯","🌲","⚡","🌊"], id: \.self) { Text($0) }
                            }
                            Button("팀 만들기") {
                                perform {
                                    try await client.rpc("ranking_create_team", params: ["p_name": teamName, "p_symbol": teamSymbol]).execute()
                                    teamName = ""
                                    try await reload(client)
                                }
                            }.disabled(!(1...24).contains(teamName.trimmingCharacters(in: .whitespacesAndNewlines).count))
                        }
                    }
                    if let invitation {
                        Section("1회용 초대 · 48시간") {
                            let code = invitation.uuidString
                            let message = "운동일지 \(invitationKind) 초대\n\(RankingService.scheme)://invite/\(code)\n초대 코드 \(code)"
                            ShareLink(item: message) { Label("초대 공유", systemImage: "square.and.arrow.up") }
                            Text(code).textSelection(.enabled).font(.footnote)
                        }
                    }
                } else if profileLoaded {
                    Section("랭킹 프로필") {
                        TextField("친구에게 보일 닉네임", text: $nickname)
                        Text("닉네임, 현재 캐릭터와 인증 운동 점수를 친구에게 공유합니다.")
                        Button("이 프로필로 참여") {
                            perform {
                                let player = journal.book.athlete
                                try await client.rpc("ranking_profile", params: [
                                    "p_nickname": nickname, "p_animal": player.animal.rawValue, "p_sport": player.sport.rawValue
                                ]).execute()
                                try await reload(client)
                            }
                        }.disabled(!(1...20).contains(nickname.trimmingCharacters(in: .whitespacesAndNewlines).count))
                    }
                }
                if signedIn {
                    Button("새로고침") { perform { try await reload(client) } }
                    Button("로그아웃") {
                        perform {
                            try await client.auth.signOut(scope: .local)
                            signedIn = false; rows = []; profile = nil; profileLoaded = false; invitation = nil
                            nickname = ""; inviteInput = ""; teamName = ""
                        }
                    }
                }
            } else {
                ContentUnavailableView("랭킹 서버 연결 준비 중", systemImage: "person.2",
                                       description: Text("이 빌드에 로그인 서버가 연결되면 친구를 초대할 수 있어요."))
            }
            if let notice { Text(notice).font(.footnote).accessibilityIdentifier("ranking.notice") }
        }
        .navigationTitle("랭킹")
        .disabled(busy)
        .overlay { if busy { ProgressView() } }
        .task {
            guard let client = RankingService.client, client.auth.currentUser != nil, !signedIn else { return }
            signedIn = true
            await run { try await reload(client) }
        }
        .onChange(of: period) { _, _ in refreshBoard() }
        .onChange(of: teams) { _, _ in refreshBoard() }
        .confirmationDialog("현재 팀에서 나갈까요?", isPresented: $leaving) {
            Button("팀 나가기", role: .destructive) {
                guard let client = RankingService.client else { return }
                perform {
                    try await client.rpc("ranking_leave_team").execute()
                    invitation = nil
                    try await reload(client)
                }
            }
        }
    }

    private func makeInvite(_ kind: String, _ client: SupabaseClient) {
        perform {
            let code: UUID = try await client.rpc("ranking_invite", params: ["p_kind": kind]).execute().value
            invitationKind = kind == "team" ? "팀" : "친구"
            invitation = code
        }
    }

    private func login(_ provider: Provider, _ client: SupabaseClient) {
        perform {
            _ = try await client.auth.signInWithOAuth(provider: provider, redirectTo: RankingService.callback)
            signedIn = true
            try await reload(client)
        }
    }

    private func reload(_ client: SupabaseClient) async throws {
        let profiles: [RankingProfile] = try await client.rpc("ranking_me").execute().value
        profile = profiles.first
        profileLoaded = true
        if profile != nil { try await fetchBoard(client) }
    }

    private func refreshBoard() {
        guard let client = RankingService.client, profile != nil else { return }
        rows = []
        perform { try await fetchBoard(client) }
    }

    private func fetchBoard(_ client: SupabaseClient) async throws {
        rows = try await client.rpc("ranking_board", params: [
            "p_period": period.rawValue, "p_scope": teams ? "teams" : "friends"
        ]).execute().value
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        Task { await run(operation) }
    }

    @MainActor private func run(_ operation: @MainActor () async throws -> Void) async {
        guard !busy else { return }
        busy = true; notice = nil
        defer { busy = false }
        do { try await operation() }
        catch { notice = error.localizedDescription }
    }
}
