import SwiftUI

struct BookingsView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            List {
                if !session.isLoggedIn {
                    Section {
                        Text("登入後顯示你的已訂房間。")
                            .foregroundStyle(.black)
                        Button("前往官方網站登入") {
                            showingLogin = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if session.bookings.isEmpty {
                    Section {
                        Text("目前讀不到訂房紀錄。官方頁面載入較慢，請按重新整理再試；若仍無資料，代表目前沒有訂房。")
                            .font(.footnote)
                            .foregroundStyle(.black)
                    }
                } else {
                    Section("我的客房積分預訂（\(session.bookings.count) 筆）") {
                        ForEach(session.bookings) { booking in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(booking.bookingNumber)
                                        .font(.headline)
                                    Spacer()
                                    if let status = booking.status {
                                        Text(statusDisplayName(status))
                                            .font(.subheadline)
                                            .foregroundStyle(.black)
                                    }
                                }
                                if let itinerary = booking.itinerary {
                                    Text(itinerary)
                                        .font(.subheadline)
                                }
                                HStack(spacing: 12) {
                                    if let port = booking.departingPort {
                                        Text("出發港口：\(port)")
                                    }
                                    if let date = booking.departureDate {
                                        Text("出發日期：\(date)")
                                    }
                                }
                                .font(.footnote)
                                .foregroundStyle(.black)
                                if let cabin = booking.cabinType {
                                    Text("艙型：\(cabin)")
                                        .font(.footnote)
                                }
                                if let used = booking.cabinCreditsUsed {
                                    Text("扣除客房積分：\(used) 分")
                                        .font(.footnote)
                                }
                                if booking.portChargesPaidByCredits == true {
                                    Label("港務費以客房積分抵扣", systemImage: "checkmark.circle.fill")
                                        .font(.footnote)
                                        .foregroundStyle(.green)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("我的訂房")
            .cruiseBackground()
            .onAppear { if session.isLoggedIn { Task { await session.refreshAccountAndBookings() } } }
            .toolbar {
                if session.isLoggedIn {
                    ToolbarItem(placement: .primaryAction) {
                        Button("重新整理") {
                            Task { await session.refreshAccountAndBookings() }
                        }
                    }
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
        }
    }

    private func statusDisplayName(_ status: String) -> String {
        switch status.lowercased() {
        case "completed": return "已完成"
        case "upcoming": return "即將出發"
        case "confirmed": return "已確認"
        case "cancelled", "canceled": return "已取消"
        default: return status
        }
    }
}
