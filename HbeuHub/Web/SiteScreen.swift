import SwiftUI
import WebKit

/// 分享链接、分享文件、登录凭据共用一个 .sheet。
/// SwiftUI 同一视图上挂两个 .sheet 只有最后一个生效，所以走一个枚举。
enum ActiveSheet: Identifiable {
    case share(URL)
    case credential

    var id: String {
        switch self {
        case .share(let url): return "share-\(url.absoluteString)"
        case .credential: return "credential"
        }
    }
}

struct SiteScreen: View {
    @ObservedObject var model: WebViewModel

    @State private var showClearConfirm = false
    @State private var activeSheet: ActiveSheet?
    @State private var showURLAlert = false
    @State private var urlDraft = ""

    private var tint: Color { model.site.tint }

    /// 骨架只在「首帧还没出来且没报错」时露脸。
    private var showsSkeleton: Bool {
        !model.hasFinishedFirstLoad && model.errorMessage == nil
    }

    /// 二次导航（点链接、刷新）才用细进度条，首屏交给骨架。
    private var showsProgressBar: Bool {
        model.isLoading && model.hasFinishedFirstLoad && model.errorMessage == nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WebViewHost(webView: model.webView)
                    .padding(.bottom, Layout.tabBarReserve)
                    .opacity(model.hasFinishedFirstLoad ? 1 : 0)
                    .accessibilityHidden(!model.hasFinishedFirstLoad)

                if showsSkeleton {
                    SiteSkeleton(site: model.site)
                        .transition(.opacity)
                }

                if let message = model.errorMessage {
                    SiteUnavailableView(site: model.site, message: message) {
                        model.reload()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .animation(Motion.state, value: model.hasFinishedFirstLoad)
            .animation(Motion.state, value: model.errorMessage)
            .sensoryFeedback(.error, trigger: model.errorMessage)
            .overlay(alignment: .top) {
                if showsProgressBar {
                    SiteProgressBar(progress: model.progress, tint: tint)
                        .transition(.opacity)
                }
            }
            .navigationTitle(model.site.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                Button("回到首页", systemImage: "house") { model.goHome() }
            }
            .toolbar { toolbarContent }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .share(let url):
                    ActivityView(items: [url])
                case .credential:
                    CredentialSheet(site: model.site)
                }
            }
            .fullScreenCover(item: $model.scanRequest) { request in
                QRScannerView(
                    tint: tint,
                    onResult: { text in
                        defer { model.scanRequest = nil }
                        guard request.kind != "manual" else {
                            if let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
                                model.open(url)
                            }
                            return
                        }
                        model.finishScan(id: request.id, text: text)
                    },
                    onCancel: {
                        if request.kind != "manual" {
                            model.finishScan(id: request.id, text: nil)
                        }
                        model.scanRequest = nil
                    }
                )
            }
            .confirmationDialog("清除「\(model.site.title)」的登录和缓存？",
                                isPresented: $showClearConfirm,
                                titleVisibility: .visible) {
                Button("清除并回到首页", role: .destructive) {
                    model.clearSiteData()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("只清这个入口的数据，另外两个入口不受影响。存好的账号密码不会被删。")
            }
            .alert("服务器地址", isPresented: $showURLAlert) {
                TextField("https://", text: $urlDraft)
                Button("保存") {
                    SiteSettings.setOverrideURL(urlDraft, for: model.site.id)
                    model.goHome()
                }
                Button("恢复默认", role: .destructive) {
                    SiteSettings.setOverrideURL(nil, for: model.site.id)
                    model.goHome()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(addressNote)
            }
        }
        .tint(tint)
        .onAppear { model.loadIfNeeded() }
        .onChange(of: model.downloadedFile) { _, newValue in
            guard let newValue else { return }
            activeSheet = .share(newValue)
            model.downloadedFile = nil
        }
    }

    private var addressNote: String {
        let current = model.site.startURL.absoluteString
        return model.site.isURLCustomized ? "正在用改过的地址：\(current)" : "正在用默认地址：\(current)"
    }

    private var credentialLabel: String {
        CredentialStore.hasCredential(for: model.site.id) ? "登录凭据（已保存）" : "登录凭据"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                model.goBack()
            } label: {
                Image(systemName: "chevron.backward")
            }
            .disabled(!model.canGoBack)
            .accessibilityLabel("后退")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                model.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("刷新")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Section {
                    Button("回到首页", systemImage: "house") { model.goHome() }
                    Button("扫一扫", systemImage: "qrcode.viewfinder") {
                        model.scanRequest = ScanRequest(id: "manual", kind: "manual")
                    }
                }

                Section("本站设置") {
                    Button("服务器地址", systemImage: "link") {
                        urlDraft = model.site.startURL.absoluteString
                        showURLAlert = true
                    }
                    if model.site.supportsCredentialAutofill {
                        Button(credentialLabel, systemImage: "person.badge.key") {
                            activeSheet = .credential
                        }
                    }
                }

                if let url = model.webView.url, url.scheme?.hasPrefix("http") == true {
                    Section {
                        Button("用 Safari 打开", systemImage: "safari") {
                            UIApplication.shared.open(url)
                        }
                        Button("分享链接", systemImage: "square.and.arrow.up") {
                            activeSheet = .share(url)
                        }
                        Button("复制链接", systemImage: "doc.on.doc") {
                            UIPasteboard.general.url = url
                        }
                    }
                }

                Section {
                    Button("清除本站数据", systemImage: "trash", role: .destructive) {
                        showClearConfirm = true
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("更多操作")
        }
    }
}
