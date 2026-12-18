import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            List {
                if session.isLoggedIn {
                    accountSection
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("尚未登入")
                                .font(.headline)
                            Text("登入後可以查看客房積分、自動掃描可兌換房間與已訂房間。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("前往官方網站登入") {
                                showingLogin = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let message = session.statusMessage {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("說明") {
                    Text("本 App 只負責查詢：顯示有什麼房間、扣多少客房積分、港務費多少。訂房與付款請到官方網站完成。本 App 為非官方工具，與麗星郵輪、星夢郵輪無隸屬或合作關係；查詢結果僅供參考，實際房況、扣分與費用以官方網站為準。攻略分頁內容為第三方網站所有，非官方資料。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Link("開啟官方網站", destination: WebSession.homeURL)
                }
            }
            .navigationTitle("首頁")
            .cruiseBackground()
            .toolbar {
                if session.isLoggedIn {
                    ToolbarItem(placement: .primaryAction) {
                        Button("重新整理") {
                            Task { await session.refreshAccountAndBookings() }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingLogin, onDismiss: {
                Task {
                    await session.refreshLoginState()
                    if session.isLoggedIn {
                        await session.refreshAccountAndBookings()
                    }
                }
            }) {
                LoginView()
            }
            .task {
                await session.refreshLoginState()
                if session.isLoggedIn {
                    await session.refreshAccountAndBookings()
                }
            }
        }
    }

    private var accountSection: some View {
        Section("我的帳戶") {
            if let account = session.account {
                if let name = account.memberName {
                    LabeledContent("會員", value: name)
                }
                if let tier = account.tier {
                    LabeledContent("等級", value: tier)
                }
                LabeledContent("客房積分") {
                    Text(account.cabinCredits.map { "\($0) 分" } ?? "讀取中…")
                        .bold()
                }
                if let expiry = account.cabinCreditsExpiry {
                    LabeledContent("客房積分到期日", value: expiry)
                }
                if let rewards = account.rewardsPoints {
                    LabeledContent("獎賞積分", value: String(format: "%.0f HKD", rewards))
                }
                if let tierPoints = account.tierPoints {
                    LabeledContent("等級積分", value: String(format: "%.0f HKD", tierPoints))
                }
                Text("只有客房積分可以兌換房間；獎賞積分與等級積分不能換房。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    ProgressView()
                    Text("正在讀取帳戶資料…")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
