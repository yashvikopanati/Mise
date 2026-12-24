import Security
import UIKit
import WebKit

/// Talks to Claude. The person's key stays in the iPhone's Keychain and is never handed to the screens.
@MainActor
final class Claude {
    static let model = "claude-opus-5-6"
    weak var web: WKWebView?
    private var running: [String: Task<Void, Never>] = [:]
    private var busy = false

    private static var base: String {
        #if DEBUG
        if let test = UserDefaults.standard.string(forKey: "apiBase") { return test }
        #endif
        return "https://api.anthropic.com"
    }

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 180
        c.timeoutIntervalForResource = 1800
        return URLSession(configuration: c)
    }()

    // MARK: the key

    private static let slot: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "Mise", kSecAttrAccount as String: "claude-key"]

    private static var key: String? {
        var q = slot; q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func save(_ key: String) -> Bool {
        SecItemDelete(slot as CFDictionary)
        var q = slot
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    var connected: Bool { Self.key != nil }
    func disconnect() { running.values.forEach { $0.cancel() }; SecItemDelete(Self.slot as CFDictionary) }

    /// Asks for the key, checks it with Claude, then keeps it. Replies true once connected, false if cancelled.
    func connect(problem: String? = nil, _ reply: @escaping (Bool) -> Void) {
        guard let screen = web?.window?.rootViewController else { return reply(false) }
        let a = UIAlertController(title: "Connect Claude", message: problem ?? "Paste your Claude API key. It's kept in this iPhone's Keychain and only sent to Claude.", preferredStyle: .alert)
        a.addTextField { $0.placeholder = "sk-ant-…"; $0.isSecureTextEntry = true; $0.autocorrectionType = .no; $0.autocapitalizationType = .none }
        a.addAction(UIAlertAction(title: "Connect", style: .default) { [weak self, weak a] _ in
            let key = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor in
                guard let self else { return reply(false) }
                if let wrong = await self.check(key) { return self.connect(problem: wrong, reply) }
                if Self.save(key) { reply(true) } else { self.connect(problem: "The iPhone couldn't save the key. Try again.", reply) }
            }
        })
        a.addAction(UIAlertAction(title: "Get a key", style: .default) { _ in
            UIApplication.shared.open(URL(string: "https://platform.claude.com/settings/keys")!); reply(false)
        })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply(false) })
        screen.present(a, animated: true)
    }

    /// Looking up a model is free, so checking a key costs nothing. Returns what's wrong, or nil.
    private func check(_ key: String) async -> String? {
        guard key.hasPrefix("sk-ant-"), key.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { return "That doesn't look like a Claude key. It starts with sk-ant-." }
        var r = request("/v1/models/" + Self.model, key); r.timeoutInterval = 20
        do {
            let code = (try await session.data(for: r).1 as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200: return nil
            case 401: return "Claude didn't accept that key. Copy the whole key and try again."
            case 403, 404: return "That key works, but it isn't allowed to use \(Self.model)."
            default: return "Claude answered with error \(code). Try again in a moment."
            }
        } catch { return "Couldn't reach Claude. Check your connection and try again." }
    }

    private func request(_ path: String, _ key: String) -> URLRequest {
        var r = URLRequest(url: URL(string: Self.base + path)!)
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        return r
    }

    // MARK: asking

    /// Sends one request and passes the answer to the page as it arrives: window.__ai(id, kind, value)
    func ask(_ id: String, body: String) {
        guard let key = Self.key else { return tell(id, "http", ["status": 401, "body": ""]) }
        var r = request("/v1/messages", key)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        r.httpBody = Data(body.utf8)
        let grace = UIApplication.shared.beginBackgroundTask()
        running[id] = Task { @MainActor in
            defer {
                running[id] = nil; awake()
                if grace != .invalid { UIApplication.shared.endBackgroundTask(grace) }
            }
            do {
                let (bytes, response) = try await session.bytes(for: r)
                let http = response as? HTTPURLResponse
                if http?.statusCode != 200 {
                    var text = ""
                    for try await line in bytes.lines where text.count < 20_000 { text += line }
                    return tell(id, "http", ["status": http?.statusCode ?? 0, "body": text,
                                             "after": http?.value(forHTTPHeaderField: "retry-after") ?? "",
                                             "again": http?.value(forHTTPHeaderField: "x-should-retry") ?? ""])
                }
                var lines: [String] = [], sent = Date()
                for try await line in bytes.lines where line.hasPrefix("data:") {
                    lines.append(String(line.dropFirst(5)))
                    if Date().timeIntervalSince(sent) > 0.1 { tell(id, "data", lines); lines = []; sent = Date() }
                }
                tell(id, "data", lines); tell(id, "end", "")
            } catch { tell(id, Task.isCancelled ? "cancelled" : "offline", "") }
        }
        awake()
    }

    func stop(_ id: String) { running[id]?.cancel() }

    /// The screen stays on while something is being read, since iOS pauses apps when it locks.
    func awake(_ on: Bool? = nil) {
        if let on { busy = on }
        UIApplication.shared.isIdleTimerDisabled = busy || !running.isEmpty
    }

    private func tell(_ id: String, _ kind: String, _ value: Any) {
        guard let d = try? JSONSerialization.data(withJSONObject: [id, kind, value]) else { return }
        web?.evaluateJavaScript("window.__ai(...\(String(decoding: d, as: UTF8.self)))")
    }
}
