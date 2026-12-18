import Foundation
import AppKit
import SQLite3

public enum MaccyImporter {
    private static let coreDataEpochOffset: TimeInterval = 978_307_200 // 2001-01-01T00:00:00Z

    public static func defaultDatabaseURLs(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [
            home.appendingPathComponent("Library/Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy/Storage.sqlite"),
            home.appendingPathComponent("Library/Application Support/Maccy/Storage.sqlite")
        ]
    }

    public static func locateDatabase(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        defaultDatabaseURLs(home: home).first { FileManager.default.fileExists(atPath: $0.path) }
    }

    public static func importItems(
        from dbURL: URL,
        imagesDirectory: URL,
        limit: Int = 200
    ) -> [ClipItem] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 2000)

        let sql = """
        SELECT
            i.Z_PK,
            i.ZTITLE,
            i.ZLASTCOPIEDAT,
            i.ZPIN,
            i.ZAPPLICATION,
            c.ZTYPE,
            c.ZVALUE
        FROM ZHISTORYITEM i
        LEFT JOIN ZHISTORYITEMCONTENT c ON c.ZITEM = i.Z_PK
        ORDER BY i.ZLASTCOPIEDAT DESC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, limit * 3)))

        struct RawRow {
            let pk: Int64
            let title: String
            let date: Date
            let isPinned: Bool
            let bundleID: String?
            let type: String
            let data: Data?
        }

        var grouped: [Int64: [RawRow]] = [:]
        var orderedPKs: [Int64] = []

        while sqlite3_step(stmt) == SQLITE_ROW {
            let pk = sqlite3_column_int64(stmt, 0)
            let title = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let ts = sqlite3_column_double(stmt, 2)
            let date = ts > 0 ? Date(timeIntervalSince1970: ts + coreDataEpochOffset) : Date()
            let isPinned = sqlite3_column_type(stmt, 3) != SQLITE_NULL
            let bundleID = sqlite3_column_text(stmt, 4).map { String(cString: $0) }
            let contentType = sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? ""
            var valueData: Data?
            if let blob = sqlite3_column_blob(stmt, 6) {
                let len = Int(sqlite3_column_bytes(stmt, 6))
                if len > 0 {
                    valueData = Data(bytes: blob, count: len)
                }
            }

            if grouped[pk] == nil {
                orderedPKs.append(pk)
            }
            grouped[pk, default: []].append(RawRow(
                pk: pk,
                title: title,
                date: date,
                isPinned: isPinned,
                bundleID: bundleID,
                type: contentType,
                data: valueData
            ))
        }

        var items: [ClipItem] = []
        for pk in orderedPKs.prefix(limit) {
            guard let rows = grouped[pk], let first = rows.first else { continue }
            let pasteboardTypes = rows.map { NSPasteboard.PasteboardType($0.type) }
            if ClipboardPrivacy.isSensitive(bundleID: first.bundleID, pasteboardTypes: pasteboardTypes) {
                continue
            }

            // Prefer file URL, then image, then plain text
            if let fileRow = rows.first(where: { $0.type == "public.file-url" }),
               let data = fileRow.data,
               let urlStr = String(data: data, encoding: .utf8),
               let url = URL(string: urlStr) {
                items.append(ClipItem(
                    type: .file,
                    title: first.title.isEmpty ? url.lastPathComponent : first.title,
                    detail: url.path,
                    fileURLs: [url.path],
                    sourceBundleID: first.bundleID,
                    timestamp: first.date,
                    isPinned: first.isPinned
                ))
                continue
            }

            if let imgRow = rows.first(where: { $0.type == "public.png" || $0.type == "public.tiff" }),
               let data = imgRow.data,
               let rep = NSBitmapImageRep(data: data),
               let pngData = rep.representation(using: .png, properties: [:]) {
                let hash = ClipboardPrivacy.sha256Hex(pngData)
                let fileName = "maccy-\(hash.prefix(12)).png"
                let dest = imagesDirectory.appendingPathComponent(fileName)
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try? pngData.write(to: dest, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
                }
                let dims = "\(rep.pixelsWide)×\(rep.pixelsHigh)"
                items.append(ClipItem(
                    type: .image,
                    title: first.title.isEmpty ? "Image (\(dims))" : first.title,
                    detail: dims,
                    imageFileName: fileName,
                    contentHash: hash,
                    sourceBundleID: first.bundleID,
                    timestamp: first.date,
                    isPinned: first.isPinned
                ))
                continue
            }

            let textRow = rows.first(where: { $0.type == "public.utf8-plain-text" })
            let text = textRow?.data.flatMap { String(data: $0, encoding: .utf8) } ?? first.title
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let type: ClipType
            var colorHex: String?
            if let hex = ClipboardPrivacy.parseHexColor(trimmed) {
                type = .color
                colorHex = hex
            } else if let url = URL(string: trimmed),
                      let scheme = url.scheme?.lowercased(),
                      ["http", "https"].contains(scheme),
                      url.host != nil {
                type = .url
            } else {
                type = .text
            }

            let singleLine = trimmed.replacingOccurrences(of: "\n", with: " ")
            items.append(ClipItem(
                type: type,
                title: String(singleLine.prefix(160)),
                detail: trimmed,
                plainText: text,
                colorHex: colorHex,
                sourceBundleID: first.bundleID,
                timestamp: first.date,
                isPinned: first.isPinned
            ))
        }
        return items
    }
}
