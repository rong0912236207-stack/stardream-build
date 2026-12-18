import SwiftUI
import WebKit

/// 電腦版同款配色：奶油粉藍漸層、藍粉標題、白卡圓角
enum Theme {
    static let bg = LinearGradient(colors: [Color(red:0.92,green:0.96,blue:1.0), Color(red:1.0,green:0.93,blue:0.96), Color(red:1.0,green:0.97,blue:0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let header = LinearGradient(colors: [Color(red:0.49,green:0.78,blue:0.97), Color(red:1.0,green:0.62,blue:0.77)], startPoint: .leading, endPoint: .trailing)
    static let primary = LinearGradient(colors: [Color(red:0.29,green:0.66,blue:0.91), Color(red:0.08,green:0.40,blue:0.66)], startPoint: .top, endPoint: .bottom)
    static let pink = Color(red:0.76,green:0.09,blue:0.37)
    static let navy = Color(red:0.08,green:0.40,blue:0.66)
    static let appVersion = "3.9"
}

extension View {
    func cruiseBackground() -> some View {
        self.scrollContentBackground(.hidden).background(Theme.bg.ignoresSafeArea())
    }
}

/// 線上更新檢查：讀公開 update.json 的 ios.version，有新版提示（不強制，蘋果版需下載新版重裝）
enum UpdateChecker {
    static func check() async -> String? {
        guard let url = URL(string: "https://raw.githubusercontent.com/rong0912236207-stack/stardream-downloads/main/update.json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ios = obj["ios"] as? [String: Any],
              let version = ios["version"] as? String,
              version.compare(Theme.appVersion, options: .numeric) == .orderedDescending
        else { return nil }
        return version
    }
}

struct ContentView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var tab = 0
    @State private var updateVersion: String?

    private let tabs = [("首頁","house"),("查房間","magnifyingglass"),("攻略","map"),("聊天室","bubble.left.and.bubble.right"),("訂房","ticket"),("設定","gearshape")]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("🚢 小新郵輪助手 ✨")
                    .font(.title2).bold()
                    .foregroundStyle(Color(red:0.10,green:0.25,blue:0.40))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Theme.header)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                        Button { tab = i } label: {
                            Label(t.0, systemImage: t.1)
                                .font(.subheadline).bold()
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .foregroundStyle(tab == i ? .white : Theme.navy)
                                .background(tab == i ? AnyShapeStyle(Theme.header) : AnyShapeStyle(Color.white), in: Capsule())
                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .background(Theme.bg)

            Group {
                switch tab {
                case 0: HomeView()
                case 1: ScanView()
                case 2: GuideView()
                case 3: ChatView()
                case 4: BookingsView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .task { updateVersion = await UpdateChecker.check() }
        .alert("有新版 v\(updateVersion ?? "")", isPresented: Binding(get: { updateVersion != nil }, set: { if !$0 { updateVersion = nil } })) {
            Button("稍後再說", role: .cancel) {}
            Button("前往下載") {
                if let url = URL(string: "https://rong0912236207-stack.github.io/stardream-downloads/") {
                    UIApplication.shared.open(url)
                }
            }
        } message: {
            Text("蘋果版更新需下載新版重新安裝，帳號資料會保留。不更新也能繼續用。")
        }
    }
}

/// 探索星號攻略（外部網站，App 內開啟）
struct GuideView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GuideWebView()
            }
                .navigationTitle("探索星號攻略")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct ChatView: View { var body: some View { GuideWebView(urlString: "https://rong0912236207-stack.github.io/stardream-downloads/chat.html") } }
struct GuideWebView: UIViewRepresentable {
    var urlString: String = "https://rong0912236207-stack.github.io/stardream-downloads/guide.html"
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.allowsBackForwardNavigationGestures = true
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: urlString) {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            webView.load(request)
        }
        return webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}

    /// 攻略外連（KKday/JOYTEL/蝦皮聯盟 target=_blank）：站內留 WebView，外部連結開 Safari。
    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        private let guideHost = "rong0912236207-stack.github.io"

        private func openExternal(_ url: URL) {
            guard url.scheme == "http" || url.scheme == "https" else { return }
            UIApplication.shared.open(url)
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                if url.host == guideHost {
                    webView.load(navigationAction.request)
                } else {
                    openExternal(url)
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               url.host != guideHost {
                openExternal(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
