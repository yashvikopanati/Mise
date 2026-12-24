import UIKit
import WebKit

/// Opens a recipe link in a private, invisible browser page and takes out the recipe data, the words and the main photo.
/// Nothing from Mise is shared with the site, and no cookies are kept.
final class PageReader: NSObject, WKNavigationDelegate {
    struct Problem: LocalizedError { let errorDescription: String? }
    typealias Reply = (Result<String, Error>) -> Void

    private var waiting: [(URL, Reply)] = []
    private var web: WKWebView?
    private var reply: Reply?
    private var timer: Timer?
    private var status = 200

    func read(_ link: String, _ reply: @escaping Reply) {
        guard var parts = URLComponents(string: link), ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), parts.host?.contains(".") == true
        else { return reply(.failure(Problem(errorDescription: "That link doesn't look right. Copy it again from the page."))) }
        parts.scheme = "https"
        guard let url = parts.url else { return reply(.failure(Problem(errorDescription: "That link doesn't look right. Copy it again from the page."))) }
        // TikTok gives out a post's caption and picture for anyone to embed
        if let host = parts.host, host == "tiktok.com" || host.hasSuffix(".tiktok.com") { return tiktok(url, reply) }
        waiting.append((url, reply)); next()
    }

    private func next() {
        guard web == nil, !waiting.isEmpty else { return }
        let (url, reply) = waiting.removeFirst()
        self.reply = reply; status = 200
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        page.navigationDelegate = self
        web = page
        page.load(URLRequest(url: url, timeoutInterval: 25))
        wait(20) // adverts can keep a page loading for ever, so take what is there by then
    }

    private func wait(_ seconds: Double) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.take() }
    }

    func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) { wait(1.5) }
    func webView(_ page: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ page: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ page: WKWebView) { finish(.failure(Problem(errorDescription: "That page couldn't be opened. Try again."))) }

    func webView(_ page: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(["https", "about"].contains(action.request.url?.scheme ?? "") ? .allow : .cancel)
    }

    func webView(_ page: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse { status = http.statusCode }
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }

    private func failed(_ error: Error) {
        let code = (error as NSError).code
        if code == NSURLErrorCancelled { return } // the page moved on to another address
        finish(.failure(Problem(errorDescription: code == NSURLErrorNotConnectedToInternet ? "You're offline. Connect to the internet and try again." : "That page couldn't be opened. Check the link and try again.")))
    }

    private func take() {
        guard let page = web else { return }
        if status >= 400 {
            return finish(.failure(Problem(errorDescription: status == 404 || status == 410 ? "That page doesn't exist any more." : "That site won't let Mise read it. Copy the recipe text and paste it instead, or add screenshots.")))
        }
        page.evaluateJavaScript(Self.script, in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            guard let text = try? result.get() as? String,
                  let found = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: String]
            else { return self.finish(.failure(Problem(errorDescription: "That page couldn't be read. Copy the recipe text and paste it instead."))) }
            Self.withPhoto(found) { self.finish(.success($0)) }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let reply else { return }
        self.reply = nil
        timer?.invalidate(); timer = nil
        web?.navigationDelegate = nil; web?.stopLoading(); web = nil
        reply(result); next()
    }

    private func tiktok(_ url: URL, _ reply: @escaping Reply) {
        var ask = URLComponents(string: "https://www.tiktok.com/oembed")!
        ask.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        URLSession.shared.dataTask(with: ask.url!) { data, _, _ in
            DispatchQueue.main.async {
                guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let caption = o["title"] as? String, !caption.isEmpty else {
                    return reply(.failure(Problem(errorDescription: "TikTok didn't share that post. Save the video to your phone and add it here instead.")))
                }
                Self.withPhoto(["title": "TikTok video", "about": "Caption: " + caption, "image": o["thumbnail_url"] as? String ?? ""]) { reply(.success($0)) }
            }
        }.resume()
    }

    /// Adds the page's main photo, when it has one that opens.
    private static func withPhoto(_ found: [String: String], _ done: @escaping (String) -> Void) {
        var out = found
        func send() { done(String(decoding: (try? JSONSerialization.data(withJSONObject: out)) ?? Data("{}".utf8), as: UTF8.self)) }
        guard let link = found["image"], let url = URL(string: link), url.scheme == "https" else { return send() }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 15)) { data, _, _ in
            var small: Data?
            if let data, data.count < 20_000_000, let picture = UIImage(data: data), min(picture.size.width, picture.size.height) >= 150 {
                let k = min(1, 1300 / max(picture.size.width, picture.size.height))
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                let size = CGSize(width: picture.size.width * k, height: picture.size.height * k)
                small = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }
            }
            DispatchQueue.main.async { if let small { out["photo"] = small.base64EncodedString() }; send() }
        }.resume()
    }

    private static let script = #"""
    (()=>{
      const meta=n=>document.querySelector(`meta[property="${n}"],meta[name="${n}"]`)?.content||'';
      const found=[],walk=(x,d=0)=>{if(!x||typeof x!=='object'||d>6)return;if(Array.isArray(x)){x.forEach(y=>walk(y,d+1));return}
        if([].concat(x['@type']||[]).includes('Recipe')){found.push(x);return}for(const k of['@graph','mainEntity','mainEntityOfPage','itemListElement','item'])walk(x[k],d+1)};
      for(const s of document.querySelectorAll('script[type="application/ld+json"]'))try{walk(JSON.parse(s.textContent))}catch{}
      const keep=['name','description','recipeYield','prepTime','cookTime','totalTime','recipeIngredient','ingredients','recipeInstructions','nutrition','recipeCategory','recipeCuisine'];
      const data=found.slice(0,8).map(r=>JSON.stringify(Object.fromEntries(keep.filter(k=>r[k]).map(k=>[k,r[k]])))).join('\n').slice(0,16000);
      const pic=x=>typeof x==='string'?x:Array.isArray(x)?pic(x[0]):x?.url||x?.contentUrl||'';
      let more='';if(/(^|\.)youtube\.com$/.test(location.hostname))for(const s of document.scripts){const m=s.textContent.match(/"shortDescription":("(?:[^"\\]|\\.)*")/);if(m){try{more=JSON.parse(m[1])}catch{}break}}
      const root=document.querySelector('[class*="recipe-card"],[class*="wprm-recipe-container"],article,main,[role=main]'),whole=(document.body?.innerText||'').trim();
      let text=(root?.innerText||'').trim();if(text.length<600)text=whole;
      let image=pic(found[0]?.image)||meta('og:image')||meta('twitter:image');try{image=image?new URL(image,location.href).href.replace(/^http:/,'https:'):''}catch{image=''}
      return JSON.stringify({title:document.title||meta('og:title'),about:[meta('og:description')||meta('description'),more].filter(Boolean).join('\n').slice(0,8000),data,text:text.replace(/\n{3,}/g,'\n\n').slice(0,data?6000:14000),image});
    })()
    """#
}
