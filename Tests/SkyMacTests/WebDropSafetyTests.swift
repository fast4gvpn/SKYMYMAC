import Foundation
import Testing
@testable import SkyMacCore

struct WebDropSafetyTests {
    @Test(arguments: ["-1", "+1", "abc", "999999999999999999999999999", "1 2"])
    func rejectsInvalidLength(value: String) {
        #expect(SkyLinkWebPortal.parseContentLength("POST / HTTP/1.1\r\nContent-Length: \(value)\r\n") == nil)
    }

    @Test func rejectsAmbiguousLength() {
        #expect(SkyLinkWebPortal.parseContentLength("POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n") == nil)
        #expect(SkyLinkWebPortal.parseContentLength("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n") == nil)
        #expect(SkyLinkWebPortal.parseContentLength("POST / HTTP/1.1\r\nContent-Length: 123\r\n") == 123)
    }

    @Test func uploadsNeverOverwrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SkyDrop-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try SkyLinkWebPortal.saveUpload(Data("first".utf8), name: "a.txt", directory: root)
        let second = try SkyLinkWebPortal.saveUpload(Data("second".utf8), name: "a.txt", directory: root)
        #expect(first != second)
        #expect(try Data(contentsOf: first) == Data("first".utf8))
        #expect(try Data(contentsOf: second) == Data("second".utf8))
    }
}
