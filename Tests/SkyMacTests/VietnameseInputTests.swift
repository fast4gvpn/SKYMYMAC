import Testing
@testable import SkyMacCore

struct VietnameseInputTests {
    @Test
    func telexRenderingAndDoubleKeyRevert() {
        #expect(VietnameseInputEngine.render(raw: "vieejt", method: .telex) == "việt")
        #expect(VietnameseInputEngine.render(raw: "viejte", method: .telex) == "việt")
        #expect(VietnameseInputEngine.render(raw: "vietej", method: .telex) == "việt")
        #expect(VietnameseInputEngine.render(raw: "vieetj", method: .telex) == "việt")
        #expect(VietnameseInputEngine.render(raw: "cuoiwso", method: .telex) == "cuối")
        #expect(VietnameseInputEngine.render(raw: "cuoiosw", method: .telex) == "cưới")
        #expect(VietnameseInputEngine.render(raw: "hojpow", method: .telex) == "hợp")
        #expect(VietnameseInputEngine.render(raw: "khongo", method: .telex) == "không")
        #expect(VietnameseInputEngine.render(raw: "nhana", method: .telex) == "nhân")
        #expect(VietnameseInputEngine.render(raw: "ddoongf", method: .telex) == "đồng")
        #expect(VietnameseInputEngine.render(raw: "dd", method: .telex) == "đ")
        #expect(VietnameseInputEngine.render(raw: "DD", method: .telex) == "Đ")
        #expect(VietnameseInputEngine.render(raw: "dduw", method: .telex) == "đư")
        #expect(VietnameseInputEngine.render(raw: "tuow", method: .telex) == "tươ")
        #expect(VietnameseInputEngine.render(raw: "uw", method: .telex) == "ư")
        #expect(VietnameseInputEngine.render(raw: "dand", method: .telex) == "đan")
        #expect(VietnameseInputEngine.render(raw: "huouw", method: .telex) == "hươu")
        #expect(VietnameseInputEngine.render(raw: "huuwx", method: .telex) == "hữu")
        #expect(VietnameseInputEngine.render(raw: "huwux", method: .telex) == "hữu")
        #expect(VietnameseInputEngine.render(raw: "hwux", method: .telex) == "hữu")
        #expect(VietnameseInputEngine.render(raw: "luuw", method: .telex) == "lưu")
        #expect(VietnameseInputEngine.render(raw: "cuuwr", method: .telex) == "cửu")
        #expect(VietnameseInputEngine.render(raw: "laij", method: .telex) == "lại")
        #expect(VietnameseInputEngine.render(raw: "laji", method: .telex) == "lại")
        #expect(VietnameseInputEngine.render(raw: "nuwax", method: .telex) == "nữa")
        #expect(VietnameseInputEngine.render(raw: "nuawx", method: .telex) == "nữa")
        #expect(VietnameseInputEngine.render(raw: "chuawx", method: .telex) == "chữa")
        #expect(VietnameseInputEngine.render(raw: "quawpj", method: .telex) == "quặp")
        #expect(VietnameseInputEngine.render(raw: "tuwowng", method: .telex) == "tương")
        #expect(VietnameseInputEngine.render(raw: "thuongw", method: .telex) == "thương")
        #expect(VietnameseInputEngine.render(raw: "nguoiwf", method: .telex) == "người")
        #expect(VietnameseInputEngine.render(raw: "duocwj", method: .telex) == "dược")
        #expect(VietnameseInputEngine.render(raw: "dduocwj", method: .telex) == "được")
        #expect(VietnameseInputEngine.render(raw: "giuwowngf", method: .telex) == "giường")
        #expect(VietnameseInputEngine.render(raw: "giair", method: .telex) == "giải")
        #expect(VietnameseInputEngine.render(raw: "gioongs", method: .telex) == "giống")
        #expect(VietnameseInputEngine.render(raw: "quaf", method: .telex) == "quà")
        #expect(VietnameseInputEngine.render(raw: "VIEEJt", method: .telex) == "VIỆt")
        #expect(VietnameseInputEngine.render(raw: "w", method: .telex) == "ư")

        // Double-key revert (including ww -> w!)
        #expect(VietnameseInputEngine.render(raw: "ww", method: .telex) == "w")
        #expect(VietnameseInputEngine.render(raw: "aaa", method: .telex) == "aa")
        #expect(VietnameseInputEngine.render(raw: "ass", method: .telex) == "as")
    }

    @Test
    func englishWordsAreNotMangled() {
        #expect(VietnameseInputEngine.render(raw: "class", method: .telex) == "class")
        #expect(VietnameseInputEngine.render(raw: "window", method: .telex) == "window")
        #expect(VietnameseInputEngine.render(raw: "github", method: .telex) == "github")
        #expect(VietnameseInputEngine.render(raw: "swift", method: .telex) == "swift")
        #expect(VietnameseInputEngine.render(raw: "dad", method: .telex) == "dad")
        #expect(VietnameseInputEngine.render(raw: "did", method: .telex) == "did")
        #expect(VietnameseInputEngine.render(raw: "teacher", method: .telex) == "teacher")
        #expect(VietnameseInputEngine.render(raw: "expect", method: .telex) == "expect")
        #expect(VietnameseInputEngine.render(raw: "data", method: .telex) == "data")
        #expect(VietnameseInputEngine.render(raw: "chuwax", method: .telex) == "chữa")
        // GoNhanh Issue #312: typing 'a' after "chưa" appends 'a' ("chưaa"), never blows up into "chuwaa"!
        #expect(VietnameseInputEngine.render(raw: "chuwaa", method: .telex) == "chưaa")
        #expect(VietnameseInputEngine.render(raw: "khoas", method: .telex) == "khóa")
        #expect(VietnameseInputEngine.render(raw: "tieengs", method: .telex) == "tiếng")
        #expect(VietnameseInputEngine.render(raw: "vaang", method: .telex) == "vâng")
        #expect(VietnameseInputEngine.render(raw: "tooi", method: .telex) == "tôi")
    }

    @Test
    func vniRendering() {
        #expect(VietnameseInputEngine.render(raw: "vie65t", method: .vni) == "việt")
        #expect(VietnameseInputEngine.render(raw: "d9o62ng", method: .vni) == "đồng")
    }

    @Test
    func incrementalProcessDiffingAndSnippets() {
        let engine = VietnameseInputEngine(method: .telex, snippets: [";tks": "Cảm ơn!"])
        #expect(engine.process(character: "w") == KeyTransformResult(backspaceCount: 0, replacement: "ư"))
        #expect(engine.process(character: "w") == KeyTransformResult(backspaceCount: 1, replacement: "w"))

        engine.reset()
        for ch in "vieej" {
            _ = engine.process(character: ch)
        }
        // Pressing backspace once deletes 'ệ' on screen -> screen shows "vi"
        engine.handleBackspace()
        // Typing 't' must append directly (bs=0), NOT backspace into 'i'!
        #expect(engine.process(character: "t") == nil)

        engine.reset()
        _ = engine.process(character: "d")
        #expect(engine.process(character: "d") == KeyTransformResult(backspaceCount: 1, replacement: "đ"))
        engine.handleBackspace() // Screen is now empty!
        _ = engine.process(character: "d")
        // Second 'd' must replace only 1 char ('d' -> 'đ'), never 2 chars
        #expect(engine.process(character: "d") == KeyTransformResult(backspaceCount: 1, replacement: "đ"))

        engine.reset()
        for ch in ";tks" {
            _ = engine.process(character: ch)
        }
        let expanded = engine.processWordBoundarySnippet()
        #expect(expanded == KeyTransformResult(backspaceCount: 4, replacement: "Cảm ơn!"))
    }

    @Test
    func trailingDuplicateVowelNeverShiftsToneIntoCaii() {
        #expect(VietnameseInputEngine.render(raw: "caif", method: .telex) == "cài")
        #expect(VietnameseInputEngine.render(raw: "caifi", method: .telex) == "càii")
        #expect(VietnameseInputEngine.render(raw: "mays", method: .telex) == "máy")
        #expect(VietnameseInputEngine.render(raw: "maysy", method: .telex) == "máyy")
        #expect(VietnameseInputEngine.render(raw: "ngoaif", method: .telex) == "ngoài")
        #expect(VietnameseInputEngine.render(raw: "ngoaifi", method: .telex) == "ngoàii")

        // Incremental typing: typing an extra 'i' after "cài" appends directly (nil), never mangling into "caìi"
        let engine = VietnameseInputEngine(method: .telex)
        #expect(engine.process(character: "c") == nil)
        #expect(engine.process(character: "a") == nil)
        #expect(engine.process(character: "i") == nil)
        #expect(engine.process(character: "f") == KeyTransformResult(backspaceCount: 2, replacement: "ài"))
        #expect(engine.process(character: "i") == nil)

        // "thao tacs" -> "thao tác" (bs=2, replacement="ác") and GoNhanh delay presets
        engine.reset()
        #expect(engine.process(character: "t") == nil)
        #expect(engine.process(character: "a") == nil)
        #expect(engine.process(character: "c") == nil)
        #expect(engine.process(character: "s") == KeyTransformResult(backspaceCount: 2, replacement: "ác"))

        let veryHigh = VietnameseInputManager.resolveDelayTuple(base: (1000, 3000, 1500), preset: .veryHigh)
        #expect(veryHigh.0 == 12000 && veryHigh.1 == 25000 && veryHigh.2 == 12000)
        let autoKeep = VietnameseInputManager.resolveDelayTuple(base: (8000, 25000, 8000), preset: .auto)
        #expect(autoKeep.0 == 8000 && autoKeep.1 == 25000 && autoKeep.2 == 8000)
    }

    @Test
    func networkRateFormatting() {
        #expect(NetworkMonitorManager.formatRate(0) == "0K")
        #expect(NetworkMonitorManager.formatRate(512_000) == "500K")
        #expect(NetworkMonitorManager.formatRate(2_621_440) == "2.5M")
    }
}
