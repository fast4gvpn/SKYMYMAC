import Foundation

public enum InputMethodMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case telex
    case vni
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .telex: return "Telex"
        case .vni: return "VNI"
        }
    }
}

public struct KeyTransformResult: Equatable, Sendable {
    public let backspaceCount: Int
    public let replacement: String

    public init(backspaceCount: Int, replacement: String) {
        self.backspaceCount = backspaceCount
        self.replacement = replacement
    }
}

/// Pure Swift Vietnamese Input Engine modeled directly on GoNhanh (`khaphanspace/gonhanh.org`):
/// - Supports free-order tone & vowel modifiers (e.g. `viejte` / `vietej` -> `việt`, `khongo` -> `không`)
/// - Supports live shape switching (`ơ` + `o` -> `ô`, `cuoiwso` -> `cuối`; `ô` + `w` -> `ơ`, `cuoiosw` -> `cưới`; `ă` <-> `â`)
/// - Never blows up already-composed Vietnamese words into raw ASCII on trailing typos
/// - Synchronizes backspace 1:1 with rendered screen characters
public final class VietnameseInputEngine: @unchecked Sendable {
    public var method: InputMethodMode = .telex
    public var snippets: [String: String] = [:]

    private var rawBuffer: String = ""
    private var renderedBuffer: String = ""
    private var committedHistory: [(raw: String, rendered: String, spacesAfter: Int)] = []

    public init(method: InputMethodMode = .telex, snippets: [String: String] = [:]) {
        self.method = method
        self.snippets = snippets
    }

    public func reset(clearHistory: Bool = true) {
        rawBuffer.removeAll(keepingCapacity: true)
        renderedBuffer.removeAll(keepingCapacity: true)
        if clearHistory {
            committedHistory.removeAll(keepingCapacity: true)
        }
    }

    public func handleBackspace() {
        guard !renderedBuffer.isEmpty else {
            rawBuffer.removeAll(keepingCapacity: true)
            if !committedHistory.isEmpty {
                let idx = committedHistory.count - 1
                if committedHistory[idx].spacesAfter > 0 {
                    committedHistory[idx].spacesAfter -= 1
                    if committedHistory[idx].spacesAfter == 0 {
                        let restored = committedHistory.removeLast()
                        rawBuffer = restored.raw
                        renderedBuffer = restored.rendered
                    }
                } else {
                    committedHistory.removeLast()
                }
            }
            return
        }
        let remaining = String(renderedBuffer.dropLast())
        if remaining.isEmpty {
            reset(clearHistory: false)
            return
        }
        rawBuffer = Self.decomposeToRaw(remaining, method: method)
        renderedBuffer = remaining
    }

    /// Converts already-rendered Vietnamese text back into canonical Telex/VNI raw keystrokes
    /// so backspace keeps `renderedBuffer` 1:1 synchronized with the screen.
    private static func decomposeToRaw(_ text: String, method: InputMethodMode) -> String {
        var out = ""
        var pendingTone: ToneMark = .none
        let revTable: [Character: (base: Character, shape: VowelShape, tone: ToneMark, isDStroke: Bool)] = [
            "đ": ("d", .plain, .none, true), "Đ": ("d", .plain, .none, true),
            "á": ("a", .plain, .acute, false), "à": ("a", .plain, .grave, false), "ả": ("a", .plain, .hook, false), "ã": ("a", .plain, .tilde, false), "ạ": ("a", .plain, .dot, false),
            "â": ("a", .circumflex, .none, false), "ấ": ("a", .circumflex, .acute, false), "ầ": ("a", .circumflex, .grave, false), "ẩ": ("a", .circumflex, .hook, false), "ẫ": ("a", .circumflex, .tilde, false), "ậ": ("a", .circumflex, .dot, false),
            "ă": ("a", .breve, .none, false), "ắ": ("a", .breve, .acute, false), "ằ": ("a", .breve, .grave, false), "ẳ": ("a", .breve, .hook, false), "ẵ": ("a", .breve, .tilde, false), "ặ": ("a", .breve, .dot, false),
            "é": ("e", .plain, .acute, false), "è": ("e", .plain, .grave, false), "ẻ": ("e", .plain, .hook, false), "ẽ": ("e", .plain, .tilde, false), "ẹ": ("e", .plain, .dot, false),
            "ê": ("e", .circumflex, .none, false), "ế": ("e", .circumflex, .acute, false), "ề": ("e", .circumflex, .grave, false), "ể": ("e", .circumflex, .hook, false), "ễ": ("e", .circumflex, .tilde, false), "ệ": ("e", .circumflex, .dot, false),
            "í": ("i", .plain, .acute, false), "ì": ("i", .plain, .grave, false), "ỉ": ("i", .plain, .hook, false), "ĩ": ("i", .plain, .tilde, false), "ị": ("i", .plain, .dot, false),
            "ó": ("o", .plain, .acute, false), "ò": ("o", .plain, .grave, false), "ỏ": ("o", .plain, .hook, false), "õ": ("o", .plain, .tilde, false), "ọ": ("o", .plain, .dot, false),
            "ô": ("o", .circumflex, .none, false), "ố": ("o", .circumflex, .acute, false), "ồ": ("o", .circumflex, .grave, false), "ổ": ("o", .circumflex, .hook, false), "ỗ": ("o", .circumflex, .tilde, false), "ộ": ("o", .circumflex, .dot, false),
            "ơ": ("o", .horn, .none, false), "ớ": ("o", .horn, .acute, false), "ờ": ("o", .horn, .grave, false), "ở": ("o", .horn, .hook, false), "ỡ": ("o", .horn, .tilde, false), "ợ": ("o", .horn, .dot, false),
            "ú": ("u", .plain, .acute, false), "ù": ("u", .plain, .grave, false), "ủ": ("u", .plain, .hook, false), "ũ": ("u", .plain, .tilde, false), "ụ": ("u", .plain, .dot, false),
            "ư": ("u", .horn, .none, false), "ứ": ("u", .horn, .acute, false), "ừ": ("u", .horn, .grave, false), "ử": ("u", .horn, .hook, false), "ữ": ("u", .horn, .tilde, false), "ự": ("u", .horn, .dot, false),
            "ý": ("y", .plain, .acute, false), "ỳ": ("y", .plain, .grave, false), "ỷ": ("y", .plain, .hook, false), "ỹ": ("y", .plain, .tilde, false), "ỵ": ("y", .plain, .dot, false)
        ]

        for ch in text {
            let isUpper = ch.isUppercase
            let lower = Character(ch.lowercased())
            if let entry = revTable[lower] {
                if entry.tone != .none { pendingTone = entry.tone }
                let b = isUpper ? entry.base.uppercased() : String(entry.base)
                out.append(b)
                if entry.isDStroke {
                    out.append(method == .telex ? "d" : "9")
                } else {
                    switch entry.shape {
                    case .plain: break
                    case .circumflex: out.append(method == .telex ? b.lowercased() : "6")
                    case .breve: out.append(method == .telex ? "w" : "8")
                    case .horn: out.append(method == .telex ? "w" : "7")
                    }
                }
            } else {
                out.append(ch)
            }
        }

        if pendingTone != .none {
            let telexTones: [ToneMark: String] = [.acute: "s", .grave: "f", .hook: "r", .tilde: "x", .dot: "j"]
            let vniTones: [ToneMark: String] = [.acute: "1", .grave: "2", .hook: "3", .tilde: "4", .dot: "5"]
            if let suffix = (method == .telex ? telexTones[pendingTone] : vniTones[pendingTone]) {
                out.append(suffix)
            }
        }
        return out
    }

    public func processWordBoundarySnippet(isSpace: Bool = false) -> KeyTransformResult? {
        if !rawBuffer.isEmpty, let expansion = snippets[rawBuffer.lowercased()] {
            let backspaces = renderedBuffer.count
            reset(clearHistory: true)
            return KeyTransformResult(backspaceCount: backspaces, replacement: expansion)
        }

        if isSpace {
            if !renderedBuffer.isEmpty {
                committedHistory.append((raw: rawBuffer, rendered: renderedBuffer, spacesAfter: 1))
                if committedHistory.count > 10 {
                    committedHistory.removeFirst()
                }
                reset(clearHistory: false)
            } else if !committedHistory.isEmpty {
                committedHistory[committedHistory.count - 1].spacesAfter += 1
            }
        } else {
            reset(clearHistory: true)
        }
        return nil
    }

    public func process(character: Character) -> KeyTransformResult? {
        guard character.isLetter || (method == .vni && character.isNumber) || (character == ";" && rawBuffer.isEmpty) else {
            if ",.!?:;".contains(character) && !renderedBuffer.isEmpty {
                committedHistory.append((raw: rawBuffer, rendered: renderedBuffer, spacesAfter: 1))
                if committedHistory.count > 10 { committedHistory.removeFirst() }
                reset(clearHistory: false)
            } else {
                reset()
            }
            return nil
        }

        if rawBuffer.count >= 24 {
            // Long token (e.g. URL/ID/code): commit silently without destructive backspaces
            reset(clearHistory: false)
            rawBuffer = String(character)
            renderedBuffer = String(character)
            return nil
        }

        let previousRendered = renderedBuffer
        rawBuffer.append(character)

        let nextRendered = Self.render(raw: rawBuffer, method: method)
        renderedBuffer = nextRendered

        let prevChars = Array(previousRendered)
        let nextChars = Array(nextRendered)

        // If nextRendered simply appends the typed character, let OS handle it natively!
        if nextChars.count == prevChars.count + 1 && Array(nextChars.dropLast()) == prevChars && nextChars.last == character {
            return nil
        }

        var common = 0
        while common < prevChars.count && common < nextChars.count && prevChars[common] == nextChars[common] {
            common += 1
        }
        let backspaces = prevChars.count - common
        let replacement = String(nextChars[common...])
        return KeyTransformResult(backspaceCount: backspaces, replacement: replacement)
    }

    // MARK: - Core Transformation Pipeline

    private enum ToneMark: Int {
        case none = 0, acute = 1, grave = 2, hook = 3, tilde = 4, dot = 5
    }

    private enum VowelShape: Equatable {
        case plain, circumflex, breve, horn
    }

    private struct SyllableChar {
        var base: Character // lowercase a-z
        var isUpper: Bool
        var shape: VowelShape = .plain
        var tone: ToneMark = .none
        var isDStroke: Bool = false
        var wasStandaloneW: Bool = false
    }

    private struct ModifierState {
        var activeTone: ToneMark = .none
        var lastRawLower: Character?
        var lastActionWasCircumflexOn: Character?
        var lastActionModifiedWIndices: [Int] = []
        var usedStandaloneW: Bool = false
        var usedDelayedCircumflex: Bool = false
    }

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]

    private static let validOnsets: Set<String> = [
        "", "b", "c", "ch", "d", "dd", "g", "gh", "gi", "h", "k", "kh",
        "l", "m", "n", "ng", "ngh", "nh", "p", "ph", "qu", "r", "s", "t",
        "th", "tr", "v", "x"
    ]

    private static let standaloneWOnsets: Set<String> = [
        "", "b", "c", "ch", "d", "g", "gi", "h", "k", "kh",
        "l", "m", "n", "ng", "nh", "p", "ph", "r", "s", "t",
        "th", "tr", "v", "x"
    ]

    private static let digraphOnsets: Set<String> = [
        "ch", "gh", "gi", "kh", "ng", "ngh", "nh", "ph", "qu", "th", "tr"
    ]

    private static let validCodas: Set<String> = [
        "", "c", "ch", "m", "n", "ng", "nh", "p", "t"
    ]

    private static let validVowelClusters: Set<String> = [
        "a", "e", "i", "o", "u", "y",
        "ai", "ao", "au", "ay", "eo", "eu", "ia", "ie", "iu",
        "oa", "oe", "oi", "oo", "ua", "ue", "ui", "uo", "uu", "uy", "ya", "ye",
        "ieu", "oai", "oao", "oay", "oeo", "uai", "uao", "uay", "uoi", "uou", "uya", "uye", "uyu", "yeu"
    ]

    // Valid clusters when V2 gets circumflex (e.g. iê, uê, yê, uô, uâ)
    private static let v2CircumflexPairs: Set<String> = ["ie", "ue", "ye", "uo", "ua"]
    // Valid clusters when V1 gets circumflex (e.g. âu, ây, êu, ôi)
    private static let v1CircumflexPairs: Set<String> = ["au", "ay", "eu", "oi"]
    private static let circumflexTriphthongs: Set<String> = ["ieu", "yeu", "uoi", "uay", "uye"]

    public static func render(raw: String, method: InputMethodMode) -> String {
        guard !raw.isEmpty else { return "" }
        if raw.hasPrefix(";") { return raw }

        let pass1 = runPass(raw: raw, method: method, allowStandaloneW: true, allowDelayedCircumflex: true)

        // If tentative standalone 'w' ("window", "swift") or tentative delayed circumflex ("expect")
        // later turned out NOT to form a valid Vietnamese syllable, re-run without that tentative shortcut!
        if pass1.usedStandaloneW || pass1.usedDelayedCircumflex {
            let baseStr = String(pass1.chars.map(\.base))
            let isStandaloneD = (pass1.chars.count == 1 && pass1.chars[0].isDStroke)
            if !isStandaloneD && !isValidVietnameseSkeleton(baseStr, chars: pass1.chars) {
                let pass2 = runPass(
                    raw: raw,
                    method: method,
                    allowStandaloneW: !pass1.usedStandaloneW,
                    allowDelayedCircumflex: !pass1.usedDelayedCircumflex
                )
                let p2Base = String(pass2.chars.map(\.base))
                let p2HasShapeOrStroke = pass2.chars.contains { $0.shape != .plain || $0.isDStroke }
                if !p2HasShapeOrStroke && pass2.state.activeTone != .none && !isValidVietnameseSkeleton(p2Base, chars: pass2.chars) {
                    return raw
                }
                return composeAll(chars: pass2.chars, activeTone: pass2.state.activeTone)
            }
        }

        // GoNhanh behavior: NEVER blow up an already-composed Vietnamese word to raw ASCII!
        return composeAll(chars: pass1.chars, activeTone: pass1.state.activeTone)
    }

    private static func composeAll(chars: [SyllableChar], activeTone: ToneMark) -> String {
        var copy = chars
        if activeTone != .none {
            applyToneMark(activeTone, to: &copy)
        }
        return String(copy.map { compose($0) })
    }

    private static func runPass(
        raw: String,
        method: InputMethodMode,
        allowStandaloneW: Bool,
        allowDelayedCircumflex: Bool
    ) -> (chars: [SyllableChar], state: ModifierState, usedStandaloneW: Bool, usedDelayedCircumflex: Bool) {
        var chars: [SyllableChar] = []
        var state = ModifierState()

        for ch in raw {
            let lower = Character(ch.lowercased())
            let isUpper = ch.isUppercase

            let handled: Bool
            if method == .telex {
                handled = applyTelexModifier(
                    lower,
                    isUpper: isUpper,
                    chars: &chars,
                    state: &state,
                    allowStandaloneW: allowStandaloneW,
                    allowDelayedCircumflex: allowDelayedCircumflex
                )
            } else {
                handled = applyVNIModifier(lower, chars: &chars, activeTone: &state.activeTone)
            }

            if !handled {
                chars.append(SyllableChar(base: lower, isUpper: isUpper))
                state.lastActionWasCircumflexOn = nil
                state.lastActionModifiedWIndices = []
            }
            state.lastRawLower = lower
        }

        return (chars, state, state.usedStandaloneW, state.usedDelayedCircumflex)
    }

    private static func applyTelexModifier(
        _ lower: Character,
        isUpper: Bool,
        chars: inout [SyllableChar],
        state: inout ModifierState,
        allowStandaloneW: Bool,
        allowDelayedCircumflex: Bool
    ) -> Bool {
        // 1. Stroke: d -> đ (consecutive dd OR delayed stroke when Vietnamese context is present)
        if lower == "d", let idx = chars.firstIndex(where: { $0.base == "d" }), idx == 0 {
            let hasCodaOrCluster = chars.count >= 3 && (!vowels.contains(chars.last!.base) || chars.filter({ vowels.contains($0.base) }).count >= 2)
            let canStroke = chars.count == 1 || chars.contains(where: { $0.shape != .plain }) || state.activeTone != .none || hasCodaOrCluster
            if chars[idx].isDStroke {
                // Consecutive triple 'ddd' or repeat 'd' reverts stroke and appends 'd'
                chars[idx].isDStroke = false
                chars.append(SyllableChar(base: lower, isUpper: isUpper))
                state.lastActionWasCircumflexOn = nil
                state.lastActionModifiedWIndices = []
                return true
            } else if canStroke {
                let baseStr = String(chars.map(\.base))
                if chars.count == 1 || isValidVietnameseSkeleton(baseStr, chars: chars) {
                    chars[idx].isDStroke = true
                    state.lastActionWasCircumflexOn = nil
                    state.lastActionModifiedWIndices = []
                    return true
                }
            }
        }

        // 2. Tone marks: s, f, r, x, j, z (apply or switch tone freely when skeleton is valid Vietnamese)
        let markMap: [Character: ToneMark] = ["s": .acute, "f": .grave, "r": .hook, "x": .tilde, "j": .dot]
        if let mark = markMap[lower] {
            let baseStr = String(chars.map(\.base))
            if chars.contains(where: { vowels.contains($0.base) }), isValidVietnameseSkeleton(baseStr, chars: chars) {
                if state.activeTone == mark {
                    // Pressing same tone mark again reverts tone and appends literal letter (e.g. ass -> as)
                    state.activeTone = .none
                    chars.append(SyllableChar(base: lower, isUpper: isUpper))
                } else {
                    state.activeTone = mark
                }
                state.lastActionWasCircumflexOn = nil
                state.lastActionModifiedWIndices = []
                return true
            }
        }
        if lower == "z" {
            if state.activeTone != .none {
                state.activeTone = .none
                return true
            }
            if let shapedIdx = chars.indices.last(where: { chars[$0].shape != .plain }) {
                chars[shapedIdx].shape = .plain
                if shapedIdx >= 1 && chars[shapedIdx].base == "o" && chars[shapedIdx - 1].base == "u" && chars[shapedIdx - 1].shape == .horn {
                    chars[shapedIdx - 1].shape = .plain
                }
                return true
            }
        }

        // 3. Circumflex (^): a, e, o — Consecutive, Delayed (viejte/khongo/oio), or Shape-Switch (ơ+o -> ô, cuoiwso -> cuối)
        if lower == "a" || lower == "e" || lower == "o" {
            // 3a. Consecutive double-tap revert (aaa -> aa, eee -> ee, ooo -> oo)
            if state.lastRawLower == lower,
               state.lastActionWasCircumflexOn == lower,
               let cIdx = chars.lastIndex(where: { $0.base == lower && $0.shape == .circumflex }) {
                chars[cIdx].shape = .plain
                chars.append(SyllableChar(base: lower, isUpper: isUpper))
                state.lastActionWasCircumflexOn = nil
                return true
            }

            // 3b. Shape switch from Horn/Breve -> Circumflex (GoNhanh mod.rs:1974 & 2648: ơ+o -> ô, cưới+o -> cuối, ă+a -> â)
            if let switchIdx = chars.lastIndex(where: { $0.base == lower && ($0.shape == .horn || $0.shape == .breve) }),
               hasValidTrailingFinal(chars: chars, afterVowelIndex: switchIdx) {
                chars[switchIdx].shape = .circumflex
                // When switching 'ơ' -> 'ô' in 'ươ', also clear horn from adjacent 'u' (cưới + o -> cuối!)
                if lower == "o" {
                    if switchIdx >= 1 && chars[switchIdx - 1].base == "u" && chars[switchIdx - 1].shape == .horn {
                        chars[switchIdx - 1].shape = .plain
                        chars[switchIdx - 1].wasStandaloneW = false
                    }
                    if switchIdx + 1 < chars.count && chars[switchIdx + 1].base == "u" && chars[switchIdx + 1].shape == .horn {
                        chars[switchIdx + 1].shape = .plain
                    }
                }
                state.lastActionWasCircumflexOn = lower
                state.lastActionModifiedWIndices = []
                return true
            }

            // GoNhanh Issue #312: if any vowel already has a diacritic shape (and wasn't a same-base switch above),
            // do not trigger circumflex — let the typed vowel append raw (e.g. "chưa" + "a" -> "chưaa").
            let anyVowelAlreadyShaped = chars.contains { vowels.contains($0.base) && $0.shape != .plain }
            if !anyVowelAlreadyShaped,
               let targetIdx = findEligibleCircumflexIndex(for: lower, in: chars, activeTone: state.activeTone, allowDelayed: allowDelayedCircumflex) {
                chars[targetIdx].shape = .circumflex
                state.lastActionWasCircumflexOn = lower
                state.lastActionModifiedWIndices = []
                if targetIdx < chars.count - 1 {
                    state.usedDelayedCircumflex = true
                }
                return true
            }
        }

        // 4. Horn / Breve ('w'): ă, ơ, ư, Shape-Switch (ô+w -> ơ, cuối+w -> cưới), Standalone 'ư', Revert 'ww -> w'
        if lower == "w" {
            // 4a. Immediate double 'ww' revert on standalone 'ư'
            if state.lastRawLower == "w", let lastIdx = chars.indices.last, chars[lastIdx].wasStandaloneW {
                chars[lastIdx] = SyllableChar(base: "w", isUpper: chars[lastIdx].isUpper)
                state.usedStandaloneW = chars.contains(where: \.wasStandaloneW)
                state.lastActionModifiedWIndices = []
                return true
            }

            // 4b. Immediate double 'ww' revert after modifying vowel(s) (e.g. uww -> uw, aww -> aw, tuoww -> tuow)
            if state.lastRawLower == "w", !state.lastActionModifiedWIndices.isEmpty {
                for idx in state.lastActionModifiedWIndices where idx < chars.count {
                    chars[idx].shape = .plain
                }
                chars.append(SyllableChar(base: "w", isUpper: isUpper))
                state.lastActionModifiedWIndices = []
                return true
            }

            // 4c. Switch from Circumflex -> Horn/Breve (GoNhanh mod.rs:2675: ô+w -> ơ, cuối+w -> cưới, hộp+w -> hợp, â+w -> ă)
            if let switchIdx = chars.lastIndex(where: { ($0.base == "o" || $0.base == "a") && $0.shape == .circumflex }),
               hasValidTrailingFinal(chars: chars, afterVowelIndex: switchIdx) {
                var modified: [Int] = [switchIdx]
                if chars[switchIdx].base == "a" {
                    chars[switchIdx].shape = .breve
                } else {
                    chars[switchIdx].shape = .horn
                    if switchIdx >= 1 && chars[switchIdx - 1].base == "u" {
                        let isQu = (switchIdx >= 2 && chars[switchIdx - 2].base == "q")
                        if !isQu {
                            chars[switchIdx - 1].shape = .horn
                            modified.append(switchIdx - 1)
                        }
                    }
                }
                state.lastActionModifiedWIndices = modified
                state.lastActionWasCircumflexOn = nil
                return true
            }

            // 4d. Apply Horn/Breve to plain vowels when resulting syllable structure is valid Vietnamese
            let baseStr = String(chars.map(\.base))
            if chars.contains(where: { vowels.contains($0.base) }) {
                let hornPositions = findHornTargetPositions(in: chars)
                if !hornPositions.isEmpty {
                    var preview = chars
                    var changed: [Int] = []
                    for pos in hornPositions {
                        let targetShape: VowelShape = (preview[pos].base == "a") ? .breve : .horn
                        if preview[pos].shape != targetShape {
                            preview[pos].shape = targetShape
                            changed.append(pos)
                        }
                    }
                    if isValidVietnameseSkeleton(baseStr, chars: preview) {
                        chars = preview
                        state.lastActionModifiedWIndices = changed
                        state.lastActionWasCircumflexOn = nil
                        return true // Absorbs redundant non-consecutive 'w' cleanly if changed is empty!
                    }
                }
            }

            // 4e. Standalone 'w' -> 'ư' (only at start or after valid Vietnamese onset)
            if allowStandaloneW {
                let currentStr = String(chars.map(\.base))
                if standaloneWOnsets.contains(currentStr) {
                    chars.append(SyllableChar(base: "u", isUpper: isUpper, shape: .horn, wasStandaloneW: true))
                    state.usedStandaloneW = true
                    state.lastActionModifiedWIndices = []
                    state.lastActionWasCircumflexOn = nil
                    return true
                }
            }
            return false
        }

        return false
    }

    /// Finds eligible target vowel index for Telex circumflex (`a`, `e`, `o`), supporting:
    /// 1) Immediate doubling (`aa`, `ee`, `oo`)
    /// 2) Delayed diphthong (`oio -> ôi`, `aua -> âu`, `hieue -> hiêu`)
    /// 3) Delayed across final consonants (`viejte -> việt`, `vietej -> việt`, `khongo -> không`, `nhana -> nhân`)
    private static func findEligibleCircumflexIndex(
        for key: Character,
        in chars: [SyllableChar],
        activeTone: ToneMark,
        allowDelayed: Bool
    ) -> Int? {
        guard let firstVowelIdx = chars.firstIndex(where: { vowels.contains($0.base) }) else { return nil }
        let rawOnset = String(chars[..<firstVowelIdx].map(\.base))
        let isQu = (rawOnset == "q" && chars[firstVowelIdx].base == "u" && firstVowelIdx + 1 < chars.count && vowels.contains(chars[firstVowelIdx + 1].base))
        let isGi = (rawOnset == "g" && chars[firstVowelIdx].base == "i" && firstVowelIdx + 1 < chars.count && vowels.contains(chars[firstVowelIdx + 1].base))
        let effectiveOnset = isQu ? "qu" : (isGi ? "gi" : rawOnset)
        guard validOnsets.contains(effectiveOnset) else { return nil }

        let nucleusStart = (isQu || isGi) ? (firstVowelIdx + 1) : firstVowelIdx
        guard let idx = (nucleusStart..<chars.count).reversed().first(where: { chars[$0].base == key && chars[$0].shape == .plain }) else {
            return nil
        }

        // Case 1: Immediate consecutive doubling (target is the very last character)
        if idx == chars.count - 1 {
            let nucleusVowels = String(chars[nucleusStart...idx].map(\.base))
            if nucleusVowels.count == 1 {
                return idx
            }
            if nucleusVowels.count == 2 {
                // Only valid V2 circumflex pairs: iê, uê, yê, uô, uâ (blocks oa+a -> oâ!)
                return v2CircumflexPairs.contains(nucleusVowels) ? idx : nil
            }
            if nucleusVowels == "uye" {
                return idx
            }
            return nil
        }

        guard allowDelayed else { return nil }

        // Split characters after idx into trailing vowels vs trailing consonants
        let tail = chars[(idx + 1)...]
        let consonantsAfter = tail.filter { !vowels.contains($0.base) }.map(\.base)
        let hasNonAdjacentVowel = ((idx + 2)..<chars.count).contains { vowels.contains(chars[$0].base) }
        if hasNonAdjacentVowel {
            return nil // Blocks multi-syllable English words like "teacher"
        }

        let allNucleusVowels = String(chars[nucleusStart...].filter({ vowels.contains($0.base) }).map(\.base))

        // Case 2: No consonants after target — delayed diphthong/triphthong (e.g. oio -> ôi, aua -> âu, hieue -> hiêu)
        if consonantsAfter.isEmpty {
            if isQu && key == "e" && allNucleusVowels.contains("u") && allNucleusVowels != "eu" {
                return nil // Blocks English "queue"
            }
            if allNucleusVowels.count == 2 && v1CircumflexPairs.contains(allNucleusVowels) {
                return idx
            }
            if allNucleusVowels.count == 3 && circumflexTriphthongs.contains(allNucleusVowels) {
                return idx
            }
            return nil
        }

        // Case 3: Consonants exist after target (e.g. viejte -> việt, khongo -> không, nhana -> nhân)
        let coda = String(consonantsAfter)
        guard validCodas.contains(coda) else { return nil }

        // Check vowel cluster compatibility with circumflex
        if allNucleusVowels.count == 2 {
            let isSecondVowel = (idx > nucleusStart)
            let validPair = isSecondVowel ? v2CircumflexPairs.contains(allNucleusVowels) : v1CircumflexPairs.contains(allNucleusVowels)
            guard validPair else { return nil } // Blocks "teacher" ("ea") and "coup" ("ou")!
        } else if allNucleusVowels.count == 3 {
            guard circumflexTriphthongs.contains(allNucleusVowels) else { return nil }
        } else if allNucleusVowels.count > 3 {
            return nil
        }

        // Require Vietnamese phonological context for single-vowel + single-coda to avoid "data"->"dât" / "meme"->"mêm"
        let isDoubleCoda = (coda.count == 2) // ch, ng, nh
        let hasDigraphOnset = digraphOnsets.contains(effectiveOnset)
        let hasDStroke = chars.first?.isDStroke == true
        let hasDiphthong = (allNucleusVowels.count >= 2)
        let isExtendingFinal = (coda == "n" || coda == "c")

        if hasDiphthong || isDoubleCoda || hasDigraphOnset || hasDStroke || activeTone != .none || isExtendingFinal {
            return idx
        }
        return nil
    }

    /// Computes which vowel index/indices receive Horn/Breve according to GoNhanh `vowel.rs` (`HORN_PATTERNS`).
    private static func findHornTargetPositions(in chars: [SyllableChar]) -> [Int] {
        guard let firstVowelIdx = chars.firstIndex(where: { vowels.contains($0.base) }) else { return [] }
        let rawOnset = String(chars[..<firstVowelIdx].map(\.base))
        let isQu = (rawOnset == "q" && chars[firstVowelIdx].base == "u" && firstVowelIdx + 1 < chars.count && vowels.contains(chars[firstVowelIdx + 1].base))
        let isGi = (rawOnset == "g" && chars[firstVowelIdx].base == "i" && firstVowelIdx + 1 < chars.count && vowels.contains(chars[firstVowelIdx + 1].base))
        let nucleusStart = (isQu || isGi) ? (firstVowelIdx + 1) : firstVowelIdx

        let vIndices = (nucleusStart..<chars.count).filter { vowels.contains(chars[$0].base) }
        guard !vIndices.isEmpty else { return [] }

        // Check adjacent pairs inside nucleus: uo -> ươ, uu -> ưu, ua -> ưa (or qu+a -> quă), oa -> oă
        if vIndices.count >= 2 {
            let i0 = vIndices[0]
            let i1 = vIndices[1]
            let b0 = chars[i0].base
            let b1 = chars[i1].base

            // "quoa" -> 'a' gets breve (quoắt)
            if isQu && b0 == "o" && b1 == "a" {
                return [i1]
            }
            // "uo" (được, tương, người, hươu) -> both 'u' and 'o' get horn!
            if b0 == "u" && b1 == "o" {
                return [i0, i1]
            }
            // "uu" (hữu, lưu, cửu) -> first 'u' gets horn!
            if b0 == "u" && b1 == "u" {
                return [i0]
            }
            // "ua": if "qu" initial -> 'a' gets breve (quắn, quặp); otherwise 'u' gets horn (mưa, nữa, chữa)!
            if b0 == "u" && b1 == "a" {
                return isQu ? [i1] : [i0]
            }
            // "oa" (hoặc, xoắn) -> 'a' gets breve!
            if b0 == "o" && b1 == "a" {
                return [i1]
            }
        }

        // Fallback: last eligible 'a', 'o', or 'u' in nucleus
        if let lastTarget = vIndices.reversed().first(where: { ["a", "o", "u"].contains(chars[$0].base) }) {
            return [lastTarget]
        }
        return []
    }

    private static func hasValidTrailingFinal(chars: [SyllableChar], afterVowelIndex idx: Int) -> Bool {
        let consonantsAfter = chars[(idx + 1)...].filter { !vowels.contains($0.base) }.map(\.base)
        return validCodas.contains(String(consonantsAfter))
    }

    private static func applyVNIModifier(
        _ lower: Character,
        chars: inout [SyllableChar],
        activeTone: inout ToneMark
    ) -> Bool {
        let markMap: [Character: ToneMark] = ["1": .acute, "2": .grave, "3": .hook, "4": .tilde, "5": .dot]
        let baseStr = String(chars.map(\.base))
        if let mark = markMap[lower], chars.contains(where: { vowels.contains($0.base) }), isValidVietnameseSkeleton(baseStr, chars: chars) {
            activeTone = (activeTone == mark) ? .none : mark
            return true
        }
        if lower == "0", activeTone != .none {
            activeTone = .none
            return true
        }
        if lower == "9", let idx = chars.firstIndex(where: { $0.base == "d" }), idx == 0 {
            chars[idx].isDStroke.toggle()
            return true
        }
        if lower == "6", let idx = chars.lastIndex(where: { ["a", "e", "o"].contains($0.base) }) {
            if chars[idx].shape == .circumflex {
                chars[idx].shape = .plain
            } else {
                chars[idx].shape = .circumflex
                if chars[idx].base == "o", idx >= 1, chars[idx - 1].base == "u", chars[idx - 1].shape == .horn {
                    chars[idx - 1].shape = .plain
                }
            }
            return true
        }
        if lower == "7" {
            let positions = findHornTargetPositions(in: chars).filter { chars[$0].base == "o" || chars[$0].base == "u" }
            guard !positions.isEmpty else { return false }
            let allAlreadyHorn = positions.allSatisfy { chars[$0].shape == .horn }
            for pos in positions {
                chars[pos].shape = allAlreadyHorn ? .plain : .horn
            }
            return true
        }
        if lower == "8", let idx = chars.lastIndex(where: { $0.base == "a" }) {
            chars[idx].shape = (chars[idx].shape == .breve) ? .plain : .breve
            return true
        }
        return false
    }

    private static func isValidVietnameseSkeleton(_ base: String, chars: [SyllableChar]? = nil) -> Bool {
        let lower = base.lowercased()
        guard let firstVowelIdx = lower.firstIndex(where: { vowels.contains($0) }) else { return false }
        let onset = String(lower[..<firstVowelIdx])

        var effectiveOnset = onset
        var vowelStart = firstVowelIdx

        // Handle "qu" + vowel and "gi" + vowel special onsets
        if onset == "q", lower[firstVowelIdx...].hasPrefix("u") {
            let nextIdx = lower.index(after: firstVowelIdx)
            if nextIdx < lower.endIndex && vowels.contains(lower[nextIdx]) {
                effectiveOnset = "qu"
                vowelStart = nextIdx
            }
        } else if onset == "g", lower[firstVowelIdx...].hasPrefix("i") {
            let nextIdx = lower.index(after: firstVowelIdx)
            if nextIdx < lower.endIndex && vowels.contains(lower[nextIdx]) {
                effectiveOnset = "gi"
                vowelStart = nextIdx
            }
        }

        guard validOnsets.contains(effectiveOnset) else { return false }

        let rest = lower[vowelStart...]
        guard let lastVowelIdx = rest.lastIndex(where: { vowels.contains($0) }) else { return false }
        let codaStart = rest.index(after: lastVowelIdx)
        let vowelCluster = String(rest[..<codaStart])
        let coda = String(rest[codaStart...])
        // Ensure there are no consonants interspersed inside vowelCluster (e.g. "viete")
        if vowelCluster.contains(where: { !vowels.contains($0) }) {
            return false
        }
        guard validVowelClusters.contains(vowelCluster) && validCodas.contains(coda) else { return false }

        if let chars, vowelCluster == "uu" {
            let hasHornU = chars.contains { $0.base == "u" && $0.shape == .horn }
            if !hasHornU { return false }
        }
        if let chars, !coda.isEmpty, vowelCluster == "ui" || vowelCluster == "oi" {
            if chars.contains(where: { $0.shape == .horn }) {
                return false
            }
        }
        return true
    }

    private static func applyToneMark(_ mark: ToneMark, to chars: inout [SyllableChar]) {
        guard mark != .none else { return }
        let allVowelIndices = chars.indices.filter { idx in
            if idx == 1 && chars[0].base == "q" && chars[1].base == "u" && chars.count > 2 && vowels.contains(chars[2].base) {
                return false
            }
            if idx == 1 && chars[0].base == "g" && chars[1].base == "i" && chars.count > 2 && vowels.contains(chars[2].base) {
                return false
            }
            return vowels.contains(chars[idx].base)
        }
        guard !allVowelIndices.isEmpty else { return }

        // Anchor tone placement to the longest valid leading Vietnamese vowel cluster so
        // accidental trailing duplicate vowels (e.g. "cài" + "i" -> "caifi") stay "càii"
        // instead of shifting the tone onto the second vowel ("caìi").
        var vowelIndices = allVowelIndices
        if vowelIndices.count >= 3 {
            let fullCluster = String(vowelIndices.map { chars[$0].base })
            if !validVowelClusters.contains(fullCluster) {
                while vowelIndices.count > 1 {
                    let candidate = String(vowelIndices.map { chars[$0].base })
                    if validVowelClusters.contains(candidate) { break }
                    vowelIndices.removeLast()
                }
            }
        }

        let shaped = vowelIndices.filter { chars[$0].shape != .plain }
        let targetIdx: Int
        if let lastShaped = shaped.last {
            targetIdx = lastShaped
        } else if vowelIndices.count == 1 {
            targetIdx = vowelIndices[0]
        } else if vowelIndices.count == 2 {
            // Only shift tone to the 2nd vowel when a genuine consonant coda follows
            // (not an accidental trailing vowel like "caifi" -> "càii").
            let trailingAfterCluster = chars[(vowelIndices.last! + 1)...]
            let hasConsonantCoda = trailingAfterCluster.contains { !vowels.contains($0.base) }
            targetIdx = hasConsonantCoda ? vowelIndices[1] : vowelIndices[0]
        } else {
            targetIdx = vowelIndices[1]
        }
        chars[targetIdx].tone = mark
    }

    private static func compose(_ sc: SyllableChar) -> Character {
        if sc.base == "d" && sc.isDStroke {
            return sc.isUpper ? "Đ" : "đ"
        }
        let table: [Character: [VowelShape: [ToneMark: Character]]] = [
            "a": [
                .plain: [.none: "a", .acute: "á", .grave: "à", .hook: "ả", .tilde: "ã", .dot: "ạ"],
                .circumflex: [.none: "â", .acute: "ấ", .grave: "ầ", .hook: "ẩ", .tilde: "ẫ", .dot: "ậ"],
                .breve: [.none: "ă", .acute: "ắ", .grave: "ằ", .hook: "ẳ", .tilde: "ẵ", .dot: "ặ"]
            ],
            "e": [
                .plain: [.none: "e", .acute: "é", .grave: "è", .hook: "ẻ", .tilde: "ẽ", .dot: "ẹ"],
                .circumflex: [.none: "ê", .acute: "ế", .grave: "ề", .hook: "ể", .tilde: "ễ", .dot: "ệ"]
            ],
            "i": [
                .plain: [.none: "i", .acute: "í", .grave: "ì", .hook: "ỉ", .tilde: "ĩ", .dot: "ị"]
            ],
            "o": [
                .plain: [.none: "o", .acute: "ó", .grave: "ò", .hook: "ỏ", .tilde: "õ", .dot: "ọ"],
                .circumflex: [.none: "ô", .acute: "ố", .grave: "ồ", .hook: "ổ", .tilde: "ỗ", .dot: "ộ"],
                .horn: [.none: "ơ", .acute: "ớ", .grave: "ờ", .hook: "ở", .tilde: "ỡ", .dot: "ợ"]
            ],
            "u": [
                .plain: [.none: "u", .acute: "ú", .grave: "ù", .hook: "ủ", .tilde: "ũ", .dot: "ụ"],
                .horn: [.none: "ư", .acute: "ứ", .grave: "ừ", .hook: "ử", .tilde: "ữ", .dot: "ự"]
            ],
            "y": [
                .plain: [.none: "y", .acute: "ý", .grave: "ỳ", .hook: "ỷ", .tilde: "ỹ", .dot: "ỵ"]
            ]
        ]

        let result = table[sc.base]?[sc.shape]?[sc.tone] ?? sc.base
        return sc.isUpper ? Character(result.uppercased()) : result
    }
}
