// Grand Line - native macOS app.
//
// Vegapunk, Phase 4 ("merge"): a crewmate's own statement of how risky its
// change is, as data. Pure Foundation: `VegapunkCardSelfTest` drives it
// headless, and `VegapunkRiskViews` draws it as the Log Pose (the Undo gauge)
// and the ship's wheel (the seven-spoke chart).
//
// **Seven readings, Infinitary's.** Blast radius, Behavior, Undo, Evidence,
// Sensitivity, Novelty and Dependencies, clockwise from the top, each low,
// medium or high with a fixed phrase, and one line of the crewmate's own
// words saying why (`src/shared/risk.ts`, `src/shared/i18n/messages/en/
// risk.json`, as the study recorded them). Nothing sums them up: there is no
// overall level anywhere.
//
// **The crewmate's word, never a measurement.** Grand Line draws what was
// declared and adds nothing of its own. The line count beside the merge
// button is the forge's, and says so.
//
// **Not declared is not low (GL-14).** A dimension with no reading has no
// dot, and a statement with no readings at all is `nil`, which every surface
// says as "Not declared". The hub of the wheel is where a low dot sits, so a
// missing reading drawn there would claim the change is safe.
//
// **Where it comes from.** A `risk` object on a task in the fleet snapshot,
// in Infinitary's own shape:
//
//     "risk": {"declared": {"undo": {"level": "medium", "why": "..."}, ...}}
//
// with the keys `blast`, `behavior`, `undo`, `evidence`, `sensitivity`,
// `novelty` and `deps`. firstmate writes no such key today. The study's V8
// proposes a risk statement in a crewmate's report as a firstmate change of
// its own, and until one is made every merge card reads "Not declared".
// Nothing here changes firstmate.

import Foundation

/// One reading's level. Low sits near the hub, high at the rim.
enum VegapunkRiskLevel: String, CaseIterable, Equatable, Sendable {
    case low, medium, high

    /// 1 for low, 3 for high: the ring a dot sits on.
    var rank: Int {
        switch self {
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }
}

/// The seven readings, in the wheel's order, clockwise from the top.
enum VegapunkRiskDimension: String, CaseIterable, Equatable, Sendable {
    case blast, behavior, undo, evidence, sensitivity, novelty, deps

    var name: String {
        switch self {
        case .blast: return "Blast radius"
        case .behavior: return "Behavior"
        case .undo: return "Undo"
        case .evidence: return "Evidence"
        case .sensitivity: return "Sensitivity"
        case .novelty: return "Novelty"
        case .deps: return "Dependencies"
        }
    }

    /// What the reading asks.
    var question: String {
        switch self {
        case .blast: return "how much of the project it touches"
        case .behavior: return "what changes for a person"
        case .undo: return "how hard it is to take back"
        case .evidence: return "how well it was shown to work"
        case .sensitivity: return "which sensitive areas it touches"
        case .novelty: return "how new the code is"
        case .deps: return "what it brings in"
        }
    }

    /// The fixed phrase for a level, as Infinitary words it.
    func phrase(_ level: VegapunkRiskLevel) -> String {
        let phrases: (low: String, medium: String, high: String)
        switch self {
        case .blast:
            phrases = ("narrow: one area", "some: a few areas", "wide: shared code or many areas")
        case .behavior:
            phrases = ("nothing, or a defect corrected", "adds something a person opts into",
                       "changes what happens by default")
        case .undo:
            phrases = ("revert and done", "needs a step: saved data or settings moved",
                       "hard: data rewritten, released or sent outside")
        case .evidence:
            phrases = ("shown working end to end", "tests only", "not shown")
        case .sensitivity:
            phrases = ("none", "saved data or settings", "sign-ins, keys, payments or a release")
        case .novelty:
            phrases = ("edits well-trodden code", "new code beside existing", "a new subsystem")
        case .deps:
            phrases = ("none", "updates a package", "adds a package")
        }
        switch level {
        case .low: return phrases.low
        case .medium: return phrases.medium
        case .high: return phrases.high
        }
    }
}

/// One declared reading.
struct VegapunkRiskReading: Equatable, Sendable {
    let level: VegapunkRiskLevel
    /// The crewmate's one line on why, when it gave one.
    let why: String?
}

/// A crewmate's statement. Never empty: a statement with no reading in it is
/// not made (`init?(readings:)`), so "no statement" has one spelling, `nil`.
struct VegapunkRisk: Equatable, Sendable {

    /// Infinitary's limit on a reading's why.
    static let maximumWhyLength = 100

    private let readings: [VegapunkRiskReading?]

    /// Nil when `readings` declares nothing.
    init?(readings: [VegapunkRiskDimension: VegapunkRiskReading]) {
        let ordered = VegapunkRiskDimension.allCases.map { readings[$0] }
        guard ordered.contains(where: { $0 != nil }) else { return nil }
        self.readings = ordered
    }

    func reading(_ dimension: VegapunkRiskDimension) -> VegapunkRiskReading? {
        VegapunkRiskDimension.allCases.firstIndex(of: dimension).flatMap { readings[$0] }
    }

    /// How many of the seven were declared.
    var declaredCount: Int { readings.filter { $0 != nil }.count }

    /// The dimensions with no reading, in the wheel's order.
    var undeclared: [VegapunkRiskDimension] { VegapunkRiskDimension.allCases.filter { reading($0) == nil } }

    /// A why as the card shows it: one line, at most `maximumWhyLength`
    /// characters, nil when empty.
    static func cleanWhy(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let line = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        guard line.count > maximumWhyLength else { return line }
        return String(line.prefix(maximumWhyLength - 1)) + "\u{2026}"
    }
}

extension VegapunkRisk: Decodable {
    private enum CodingKeys: String, CodingKey { case declared }
    private enum DimensionKeys: String, CodingKey { case blast, behavior, undo, evidence, sensitivity, novelty, deps }
    private enum ReadingKeys: String, CodingKey { case level, why }

    /// Lenient, as the rest of the snapshot is: a reading whose level is not
    /// low, medium or high is not declared, and a statement that declares
    /// nothing does not decode, so the task reads `nil`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let declared = c.lenientNested(keyedBy: DimensionKeys.self, .declared) else {
            throw DecodingError.dataCorruptedError(forKey: .declared, in: c,
                                                   debugDescription: "no declared readings")
        }
        var readings: [VegapunkRiskDimension: VegapunkRiskReading] = [:]
        for key in [DimensionKeys.blast, .behavior, .undo, .evidence, .sensitivity, .novelty, .deps] {
            guard let dimension = VegapunkRiskDimension(rawValue: key.rawValue),
                  let entry = declared.lenientNested(keyedBy: ReadingKeys.self, key) else { continue }
            let raw: String? = entry.lenient(.level)
            guard let word = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  let level = VegapunkRiskLevel(rawValue: word) else { continue }
            let why: String? = entry.lenient(.why)
            readings[dimension] = VegapunkRiskReading(level: level, why: Self.cleanWhy(why))
        }
        guard let risk = VegapunkRisk(readings: readings) else {
            throw DecodingError.dataCorruptedError(forKey: .declared, in: c,
                                                   debugDescription: "no reading has a known level")
        }
        self = risk
    }
}

// MARK: - Words

/// Every word the merge card says about risk, in one place.
enum VegapunkRiskWords {

    static let notDeclared = "Not declared"

    /// The Log Pose's word: the Undo reading as a short phrase.
    static func poseWord(_ reading: VegapunkRiskReading?) -> String {
        switch reading?.level {
        case .low?: return "Easy to undo"
        case .medium?: return "Needs a step"
        case .high?: return "Hard to undo"
        case nil: return notDeclared
        }
    }

    /// The line under the wheel.
    static func wheelCaption(_ risk: VegapunkRisk?) -> String {
        guard let risk else { return notDeclared }
        let all = VegapunkRiskDimension.allCases.count
        if risk.declaredCount == all { return "Seven readings, by the crewmate" }
        return "\(risk.declaredCount) of \(all) readings, by the crewmate"
    }

    /// A reading's note, as the card shows it on rest or click: Infinitary's
    /// "{dimension} · {level phrase}", then the crewmate's why.
    static func note(_ dimension: VegapunkRiskDimension,
                     _ reading: VegapunkRiskReading?) -> (head: String, body: String?) {
        guard let reading else { return ("\(dimension.name) \u{00B7} not declared", nil) }
        return ("\(dimension.name) \u{00B7} \(dimension.phrase(reading.level))", reading.why)
    }

    /// What VoiceOver says for a reading.
    static func spoken(_ dimension: VegapunkRiskDimension, _ reading: VegapunkRiskReading?) -> String {
        let note = note(dimension, reading)
        guard let reading else { return note.head }
        let level = "\(note.head), \(reading.level.rawValue)"
        return note.body.map { "\(level). \($0)" } ?? level
    }

    /// The line beside the merge button. A reading that was not declared is
    /// named as such, never counted as low (GL-14).
    static func line(_ risk: VegapunkRisk?) -> String {
        guard let risk else { return "Risk: \(notDeclared)" }
        var high: [String] = []
        var medium: [String] = []
        var low: [String] = []
        for dimension in VegapunkRiskDimension.allCases {
            switch risk.reading(dimension)?.level {
            case .high?: high.append(dimension.name)
            case .medium?: medium.append(dimension.name)
            case .low?: low.append(dimension.name)
            case nil: break
            }
        }
        let missing = risk.undeclared.map(\.name)
        var parts: [String] = []
        if !high.isEmpty { parts.append("\(joined(high)) high") }
        if !medium.isEmpty { parts.append("\(joined(medium)) medium") }
        if !low.isEmpty {
            if low.count == VegapunkRiskDimension.allCases.count {
                parts.append("every reading low")
            } else if missing.isEmpty {
                parts.append("the rest low")
            } else {
                parts.append("\(joined(low)) low")
            }
        }
        if !missing.isEmpty { parts.append("\(joined(missing)) not declared") }
        return "Risk, by the crewmate: " + parts.joined(separator: " \u{00B7} ")
    }

    /// "A", "A and B", "A, B and C": the same words on every Mac, unlike a
    /// `ListFormatter`, whose commas follow the locale.
    static func joined(_ words: [String]) -> String {
        guard let last = words.last else { return "" }
        guard words.count > 1 else { return last }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }
}
