import Foundation

public enum ExerciseActivity: String, Codable, CaseIterable {
    case general, fieldHockey

    public var title: String {
        switch self {
        case .general: return "일반 운동"
        case .fieldHockey: return "필드하키 경기·동작"
        }
    }

    private static let hockeyNames = Set(ExerciseCatalog.bundled.fieldHockeyActivityNames.map(ExerciseCatalog.searchKey))
    private static let hockeyPrefixes = ["필드하키", "하키", "fieldhockey", "hockey"]
    private static let practiceSuffixes = ["훈련", "연습", "드릴", "training", "practice", "drills", "drill"]

    static func inferred(from name: String) -> Self {
        let key = ExerciseCatalog.searchKey(name)
        if hockeyPrefixes.contains(where: key.hasPrefix) || hockeyNames.contains(key) { return .fieldHockey }
        for suffix in practiceSuffixes where key.hasSuffix(suffix) {
            if hockeyNames.contains(String(key.dropLast(suffix.count))) { return .fieldHockey }
        }
        return .general
    }
}

public extension Exercise {
    var inferredActivity: ExerciseActivity {
        if let drill { return drill.sport == .fieldHockey ? .fieldHockey : .general }
        return ExerciseActivity.inferred(from: name)
    }

    var activity: ExerciseActivity { activityOverride ?? inferredActivity }
    var isFieldHockeyActivity: Bool { activity == .fieldHockey }
}
