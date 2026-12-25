import SwiftUI
import Vision
import WebKit

/// Shows Mise's screens, which are bundled inside the app, and connects them to the iPhone.
struct WebScreen: UIViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "mise")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "mise")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        context.coordinator.claude.web = web
        #if DEBUG
        web.isInspectable = true
        #endif
        web.load(URLRequest(url: URL(string: "mise://app/index.html")!))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

final class Bridge: NSObject, WKURLSchemeHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let scanner = BarcodeScanner()
    private let reader = PageReader()
    let claude = Claude()

    // MARK: files inside the app

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let name = url.lastPathComponent
        var data: Data?, type = "text/html"
        if url.path.hasPrefix("/_blob/") {
            data = Store.shared.picture(name); type = "image/jpeg"
        } else if ["index.html", "native.js"].contains(name) {
            data = Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? Data(contentsOf: $0) }
            if name.hasSuffix(".js") { type = "text/javascript" }
        }
        let headers = ["Content-Type": type.hasPrefix("text") ? type + "; charset=utf-8" : type,
                       "Content-Length": "\(data?.count ?? 0)", "Cache-Control": "no-cache"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
        if let data { task.didReceive(data) }
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    // MARK: links open in Safari; a crashed page reloads

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme else { return decisionHandler(.cancel) }
        if scheme == "mise" || scheme == "about" { return decisionHandler(.allow) }
        if scheme == "https", action.navigationType == .linkActivated { UIApplication.shared.open(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Reminders.shared.open = { [weak webView] go in
            webView?.evaluateJavaScript("fromNotice('\(["water", "prep"].contains(go) ? go : "log")')")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: requests from the screens

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        let a = message.body as? [String: Any] ?? [:]
        func text(_ key: String) -> String { a[key] as? String ?? "" }
        do {
            switch text("op") {
            case "load": replyHandler(try Store.shared.loadAll(), nil)
            case "put": try Store.shared.put(text("path"), json: text("json")); replyHandler(true, nil)
            case "delete": try Store.shared.delete(text("path")); replyHandler(true, nil)
            case "upload":
                guard let data = Data(base64Encoded: text("data")) else { return replyHandler(nil, "That picture couldn't be read.") }
                replyHandler(try Store.shared.addPicture(data), nil)
            case "removeBlob": Store.shared.removePicture(text("id")); replyHandler(true, nil)
            case "scan":
                scanner.scan(from: message.webView?.window?.rootViewController) { result in
                    switch result {
                    case .success(let hit): replyHandler(hit?.json ?? NSNull(), nil)
                    case .failure(let problem): replyHandler(nil, problem.localizedDescription)
                    }
                }
            case "readBarcode":
                let data = Data(base64Encoded: text("data")) ?? Data()
                DispatchQueue.global(qos: .userInitiated).async {
                    let hit = BarcodeScanner.read(data)
                    DispatchQueue.main.async { replyHandler(hit?.json ?? NSNull(), nil) }
                }
            case "ai": replyHandler(claude.connected, nil)
            case "connect": claude.connect { replyHandler($0, nil) }
            case "disconnect": claude.disconnect(); replyHandler(true, nil)
            case "ask": claude.ask(text("id"), body: text("body")); replyHandler(true, nil)
            case "stop": claude.stop(text("id")); replyHandler(true, nil)
            case "awake": claude.awake(a["on"] as? Bool ?? false); replyHandler(true, nil)
            case "listen":
                Listener.listen(to: Data(base64Encoded: text("data")) ?? Data()) { lines in
                    let d = (try? JSONSerialization.data(withJSONObject: lines)) ?? Data("[]".utf8)
                    replyHandler(String(decoding: d, as: UTF8.self), nil)
                }
            case "page":
                reader.read(text("url")) { result in
                    switch result {
                    case .success(let json): replyHandler(json, nil)
                    case .failure(let problem): replyHandler(nil, problem.localizedDescription)
                    }
                }
            case "notify": Reminders.shared.set(a["list"] as? [[String: Any]] ?? []) { replyHandler($0, nil) }
            case "settings":
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                replyHandler(true, nil)
            case "product": product(text("code"), replyHandler)
            default: replyHandler(nil, "Unknown request")
            }
        } catch { replyHandler(nil, error.localizedDescription) }
    }

    /// Looks a barcode up in Open Food Facts. Only the barcode number is sent.
    private func product(_ code: String, _ reply: @escaping (Any?, String?) -> Void) {
        guard !code.isEmpty, code.allSatisfy({ $0.isASCII && $0.isNumber }),
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=product_name,brands,serving_size,serving_quantity,quantity,product_quantity,nutriments")
        else { return reply(NSNull(), nil) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("MiseRecipeApp/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let data, status == 200 { reply(String(decoding: data, as: UTF8.self), nil) }
                else if status == 404 { reply(NSNull(), nil) }
                else { reply(nil, error?.localizedDescription ?? "The food database answered with \(status).") }
            }
        }.resume()
    }
}
