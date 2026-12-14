import SwiftUI
import UIKit
import WebKit

/// 页面要求调起扫码时，JS 侧发过来的请求。
struct ScanRequest: Identifiable, Equatable {
    let id: String
    let kind: String
}

/// WKUserContentController 会强引用 message handler，直接注册 self 就是一条自环。
/// WKScriptMessageHandler 继承自 NSObjectProtocol，必须是 NSObject 子类。
final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// 一个站点 = 一个 WKWebView + 一套独立的 WebKit 数据仓。
/// 三站互不共享 cookie，退出 App 后各自登录态仍在（WKWebsiteDataStore 按 identifier 落盘）。
final class WebViewModel: NSObject, ObservableObject {
    let site: SiteConfig
    let webView: WKWebView

    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var pageTitle: String = ""
    @Published var errorMessage: String?
    @Published var downloadedFile: URL?
    /// 非 nil 时弹全屏扫码。
    @Published var scanRequest: ScanRequest?
    /// 首帧是否已经画出来过。骨架屏靠它决定什么时候让位。
    @Published var hasFinishedFirstLoad = false

    private var observations: [NSKeyValueObservation] = []
    private var hasStarted = false
    private var downloadTargets: [ObjectIdentifier: URL] = [:]

    /// 交给系统 App 打开的 scheme。微信/支付宝 H5 支付靠它跳出去，不拦就是点了没反应。
    private static let externalSchemes: Set<String> = [
        "weixin", "weixinulapi", "weixinurlparamsapi",
        "alipay", "alipays", "alipayqr",
        "mqq", "mqqapi", "mqqwpa", "mqqbrowser",
        "itms", "itms-apps", "tel", "telprompt", "mailto", "sms", "facetime"
    ]

    /// WebView 内部允许的 scheme，其余一律当外部跳转。
    private static let internalSchemes: Set<String> = [
        "http", "https", "about", "data", "blob", "javascript", "file"
    ]

    init(site: SiteConfig) {
        self.site = site

        let proxy = ScriptMessageProxy()
        let userContent = WKUserContentController()
        if site.needsScannerBridge {
            userContent.addUserScript(ScannerBridge.userScript)
            userContent.add(proxy, name: ScannerBridge.messageName)
        }

        let config = WKWebViewConfiguration()
        config.userContentController = userContent
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: site.dataStoreID)
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.suppressesIncrementalRendering = false

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        proxy.target = self
        webView.scrollView.refreshControl = makeRefreshControl()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        // 页面内容之外的留白（回弹区、短页面下方）跟着系统走，深色模式下不会闪白。
        webView.underPageBackgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.allowsLinkPreview = true
        if let ua = site.userAgent {
            webView.customUserAgent = ua
        }

        observe()

        // 退出前台之前把 session cookie 固化成持久 cookie，否则进程一结束登录态就没了。
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.persistSessionCookies()
        }
    }

    // MARK: - 对外操作

    /// 首屏懒加载：切到该 Tab 才真正发请求，启动快。
    /// 先把本地存档的 cookie 恢复回 HTTPCookieStore，再发第一次请求，否则首帧不带登录态。
    func loadIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        restoreArchivedCookies { [weak self] in
            self?.goHome()
        }
    }

    private func restoreArchivedCookies(completion: @escaping () -> Void) {
        let archived = CookieArchive.load(for: site.id)
        guard !archived.isEmpty else {
            completion()
            return
        }
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for cookie in archived {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) { completion() }
    }

    func goHome() {
        errorMessage = nil
        var request = URLRequest(url: site.startURL)
        request.timeoutInterval = 30
        request.cachePolicy = .useProtocolCachePolicy
        webView.load(request)
    }

    func open(_ url: URL) {
        guard url.scheme?.lowercased() != "about" else { return }
        errorMessage = nil
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        webView.load(request)
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil {
            goHome()
        } else {
            webView.reload()
        }
    }

    func reloadFromOrigin() {
        errorMessage = nil
        webView.reloadFromOrigin()
    }

    func goBack() {
        guard webView.canGoBack else { return }
        webView.goBack()
    }

    func goForward() {
        guard webView.canGoForward else { return }
        webView.goForward()
    }

    /// 清掉这个站点独占的那份数据：cookie、localStorage、indexedDB、缓存。
    /// 只影响本入口，另外两个站点的登录态不受牵连。
    func clearSiteData(completion: (() -> Void)? = nil) {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let siteID = site.id
        store.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            DispatchQueue.main.async {
                self?.hasStarted = false
                self?.hasFinishedFirstLoad = false
                CookieArchive.clear(for: siteID)
                self?.goHome()
                completion?()
            }
        }
    }

    /// 扫码结果回传。text 为 nil 表示用户取消。
    func finishScan(id: String, text: String?) {
        let script = ScannerBridge.deliveryScript(id: id, text: text)
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// 正方下发的 JSESSIONID 没有 Expires，是 session cookie。
    /// WKWebsiteDataStore 只会把带过期时间的 cookie 写进 Cookies.binarycookies，
    /// 所以这里读出来补一个过期时间再写回去，冷启动还能带上登录态。
    ///
    /// 坑：响应头里只有 `Path=/jwglxt; HttpOnly`，没有 `Domain`，属于 host-only cookie。
    /// 这种 cookie 的 `properties` 里没有 domain，直接拿去重建 `HTTPCookie` 会返回 nil，
    /// setCookie 静默失败——washpayer 那边 cookie 带 Domain 所以能过，正方就过不去。
    /// 有效期只是本地占位，服务端会话该超时还会超时。
    func persistSessionCookies() {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let expiry = Date().addingTimeInterval(60 * 60 * 24 * 14)
        let fallbackHost = webView.url?.host
        let siteID = site.id
        store.getAllCookies { cookies in
            for cookie in cookies where cookie.expiresDate == nil {
                var props = cookie.properties ?? [:]
                let existingDomain = (props[.domain] as? String) ?? ""
                if existingDomain.isEmpty {
                    let host = cookie.domain.isEmpty ? (fallbackHost ?? "") : cookie.domain
                    guard !host.isEmpty else { continue }
                    props[.domain] = host
                }
                props[.expires] = expiry
                if let persistent = HTTPCookie(properties: props) {
                    store.setCookie(persistent, completionHandler: nil)
                } else {
                    NSLog("[HbeuHub] cookie 持久化失败 name=%@ domain=%@",
                          cookie.name, cookie.domain)
                }
            }
            // WebKit 不保证把 setCookie 的结果写盘，本地再存一份兜底
            CookieArchive.save(cookies, for: siteID)
        }
    }

    /// 有存好的凭据就填进登录页。页面不是登录页的话脚本自己会退出。
    private func fillSavedCredential() {
        guard site.supportsCredentialAutofill,
              let credential = CredentialStore.load(for: site.id) else { return }
        let script = CredentialAutofill.script(username: credential.username,
                                               password: credential.password)
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: - 下拉刷新

    private func makeRefreshControl() -> UIRefreshControl {
        let control = UIRefreshControl()
        control.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        return control
    }

    @objc private func handlePullToRefresh() {
        errorMessage = nil
        if webView.url == nil {
            goHome()
        } else {
            webView.reload()
        }
    }

    private func endRefreshing() {
        DispatchQueue.main.async { [weak self] in
            self?.webView.scrollView.refreshControl?.endRefreshing()
        }
    }

    // MARK: - KVO

    private func observe() {
        observations = [
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.progress = view.estimatedProgress }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async {
                    self?.isLoading = view.isLoading
                    if !view.isLoading { self?.progress = 0 }
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.canGoForward = view.canGoForward }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                DispatchQueue.main.async { self?.pageTitle = view.title ?? "" }
            }
        ]
    }

    // MARK: - 内部

    private func present(title: String?, message: String, confirm: String, cancel: String?,
                         textField: ((UITextField) -> Void)? = nil,
                         completion: @escaping (Bool, String?) -> Void) {
        guard let root = Self.topViewController else {
            completion(false, nil)
            return
        }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if let textField {
            alert.addTextField(configurationHandler: textField)
        }
        alert.addAction(UIAlertAction(title: confirm, style: .default) { _ in
            completion(true, alert.textFields?.first?.text)
        })
        if let cancel, !cancel.isEmpty {
            alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in
                completion(false, nil)
            })
        }
        root.present(alert, animated: true)
    }

    private static var topViewController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private func failureReason(for error: Error) -> String? {
        let nsError = error as NSError
        // 用户自己点链接造成的取消不算错误
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return nil }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return nil }

        switch nsError.code {
        case NSURLErrorNotConnectedToInternet: return "设备没有联网"
        case NSURLErrorTimedOut: return "连接超时，学校的服务器这会儿可能不通"
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "域名解析失败，检查一下是不是校园网"
        case NSURLErrorSecureConnectionFailed: return "HTTPS 握手失败"
        default: return nsError.localizedDescription
        }
    }
}

// MARK: - WKNavigationDelegate

extension WebViewModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""

        // 1. 微信、支付宝、电话、邮件：交给系统
        if Self.externalSchemes.contains(scheme) {
            UIApplication.shared.open(url, options: [:]) { [weak self] opened in
                guard !opened else { return }
                DispatchQueue.main.async {
                    self?.errorMessage = "打不开 \(scheme):// 链接。装了对应 App 才能跳。"
                }
            }
            decisionHandler(.cancel)
            return
        }

        // 2. 正常网页：放行。targetFrame == nil 说明是 target=_blank
        if Self.internalSchemes.contains(scheme) {
            if navigationAction.targetFrame == nil && navigationAction.navigationType == .linkActivated {
                webView.load(URLRequest(url: url))
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }

        // 3. 其他未知 scheme：能开就开，不能开就报
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        } else {
            errorMessage = "不认识的链接类型：\(scheme)://"
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // 教务系统的附件（成绩单、证明材料）是 attachment，WebKit 渲染不了，转下载
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().contains("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        errorMessage = nil
        endRefreshing()
        hasFinishedFirstLoad = true
        fillSavedCredential()
        // 登录成功那一刻就把会话 cookie 固化，别等进后台
        persistSessionCookies()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        errorMessage = failureReason(for: error)
        endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        errorMessage = failureReason(for: error)
        endRefreshing()
    }

    /// WebContent 进程被系统回收（内存压力、长时间后台）。不处理就是一片白屏。
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reload()
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard site.trustAnyCertificate,
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

// MARK: - WKUIDelegate

extension WebViewModel: WKUIDelegate {
    /// target="_blank" 的链接。不实现这个，WKWebView 直接把点击吞掉，用户会觉得按钮坏了。
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            let scheme = url.scheme?.lowercased() ?? ""
            if Self.externalSchemes.contains(scheme) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            } else {
                webView.load(navigationAction.request)
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        present(title: nil, message: message, confirm: "好", cancel: nil) { _, _ in
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        present(title: nil, message: message, confirm: "确定", cancel: "取消") { confirmed, _ in
            completionHandler(confirmed)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        present(title: nil, message: prompt, confirm: "确定", cancel: "取消",
                textField: { $0.text = defaultText }) { confirmed, text in
            completionHandler(confirmed ? (text ?? "") : nil)
        }
    }
}

// MARK: - WKDownloadDelegate

extension WebViewModel: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let manager = FileManager.default
        guard let base = manager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            completionHandler(nil)
            return
        }
        let folder = base.appendingPathComponent("Downloads", isDirectory: true)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)

        var destination = folder.appendingPathComponent(suggestedFilename)
        var index = 2
        let nsName = suggestedFilename as NSString
        while manager.fileExists(atPath: destination.path) {
            let stem = nsName.deletingPathExtension
            let ext = nsName.pathExtension
            let name = ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
            destination = folder.appendingPathComponent(name)
            index += 1
        }

        downloadTargets[ObjectIdentifier(download)] = destination
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadTargets.removeValue(forKey: ObjectIdentifier(download)) else { return }
        downloadedFile = url
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadTargets.removeValue(forKey: ObjectIdentifier(download))
        errorMessage = "下载失败：\(error.localizedDescription)"
    }
}

// MARK: - WKScriptMessageHandler

extension WebViewModel: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == ScannerBridge.messageName,
              let payload = message.body as? [String: Any],
              let id = payload["id"] as? String else { return }
        let kind = payload["kind"] as? String ?? "weixin"
        scanRequest = ScanRequest(id: id, kind: kind)
    }
}
