import Foundation

/// Everything Mise saves: one small file per item, plus the recipe pictures.
/// It lives in the app's Documents folder, so iPhone backups include it.
final class Store {
    static let shared = Store()
    private let fm = FileManager.default
    private let db: URL, blobs: URL

    private init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        db = docs.appendingPathComponent("db", isDirectory: true)
        blobs = docs.appendingPathComponent("pictures", isDirectory: true)
        try? fm.createDirectory(at: db, withIntermediateDirectories: true)
        try? fm.createDirectory(at: blobs, withIntermediateDirectories: true)
        addStarterRecipes()
    }

    private func file(_ path: String) -> URL {
        let ok = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return db.appendingPathComponent(path.addingPercentEncoding(withAllowedCharacters: ok)! + ".json")
    }

    /// The recipes brought over from the claude.ai version, added once.
    private func addStarterRecipes() {
        let done = db.appendingPathComponent(".starter")
        guard !fm.fileExists(atPath: done.path),
              let url = Bundle.main.url(forResource: "seed", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]] else { return }
        do {
            for row in rows {
                guard row.count == 2, let path = row[0] as? String else { continue }
                try JSONSerialization.data(withJSONObject: row[1]).write(to: file(path), options: .atomic)
            }
            try Data().write(to: done)
        } catch { NSLog("Mise: starter recipes failed: \(error)") }
    }

    /// [[path, item], ...] as JSON
    func loadAll() throws -> String {
        var rows: [[Any]] = []
        for url in try fm.contentsOfDirectory(at: db, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
            guard let path = url.deletingPathExtension().lastPathComponent.removingPercentEncoding else { continue }
            do { rows.append([path, try JSONSerialization.jsonObject(with: Data(contentsOf: url))]) }
            catch { NSLog("Mise: skipped a damaged item: \(error)") }
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: rows), as: UTF8.self)
    }

    func put(_ path: String, json: String) throws { try Data(json.utf8).write(to: file(path), options: .atomic) }

    func delete(_ path: String) throws {
        let f = file(path)
        if fm.fileExists(atPath: f.path) { try fm.removeItem(at: f) }
    }

    private func isID(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }

    func addPicture(_ data: Data) throws -> String {
        let id = UUID().uuidString.lowercased()
        try data.write(to: blobs.appendingPathComponent(id + ".jpg"), options: .atomic)
        return id
    }

    func picture(_ id: String) -> Data? {
        guard isID(id) else { return nil }
        if let d = try? Data(contentsOf: blobs.appendingPathComponent(id + ".jpg")) { return d }
        return Bundle.main.url(forResource: id, withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
    }

    func removePicture(_ id: String) {
        guard isID(id) else { return }
        try? fm.removeItem(at: blobs.appendingPathComponent(id + ".jpg"))
    }
}
