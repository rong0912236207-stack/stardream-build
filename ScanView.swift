import SwiftUI

struct ScanView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var showingLogin = false
    @State private var showingResults = false

    var body: some View {
        NavigationStack {
            List {
                Section("出發港口（可多選）") {
                    if session.availablePorts.isEmpty {
                        Button(session.isLoggedIn ? "掃描目前港口" : "先登入再掃描港口") {
                            if session.isLoggedIn { Task { await session.refreshPorts() } }
                            else { showingLogin = true }
                        }
                    } else {
                        ForEach(session.availablePorts) { port in
                            Toggle(port.displayName, isOn: portBinding(port))
                        }
                        Button("重新掃描港口") { Task { await session.refreshPorts() } }
                    }
                }

                Section("人數") {
                    Picker("人數", selection: $session.scanConfig.passengers) {
                        ForEach(1...4, id: \.self) { count in
                            Text("\(count) 人").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("掃描範圍") {
                    Stepper(value: $session.scanConfig.monthsToScan, in: 1...3) {
                        Text("掃描未來 \(session.scanConfig.monthsToScan) 個月")
                    }
                }

                Section {
                    if session.scanProgress.isRunning {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                ProgressView()
                                Text(session.scanProgress.message)
                                    .font(.subheadline)
                            }
                            Text("已查詢 \(session.scanProgress.checkedSailings) 個航次，找到 \(session.scanProgress.foundCabins) 間房")
                                .font(.footnote)
                                .foregroundStyle(.black)
                            Button("停止掃描", role: .destructive) {
                                session.cancelScan()
                            }
                        }
                    } else {
                        Button {
                            if session.isLoggedIn {
                                Task { await session.startScan() }
                            } else {
                                showingLogin = true
                            }
                        } label: {
                            Label(session.isLoggedIn ? "開始自動掃描" : "先登入再掃描",
                                  systemImage: "magnifyingglass")
                                .font(.title3).bold()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.navy)
                        .disabled(session.scanConfig.ports.isEmpty)

                        if let last = session.lastScanDate {
                            Text("上次掃描：\(last.formatted(date: .abbreviated, time: .shortened))，共 \(session.offers.count) 間房")
                                .font(.footnote)
                                .foregroundStyle(.black)
                        }
                        if !session.offers.isEmpty {
                            Button {
                                showingResults = true
                            } label: {
                                Label("查看掃描結果（\(session.offers.count) 間房）", systemImage: "list.bullet.rectangle")
                                    .font(.headline).bold()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.pink)
                        }
                    }
                }

                if session.offers.isEmpty && !session.scanProgress.isRunning && session.lastScanDate != nil {
                    Section {
                        Text("這次掃描沒有找到可兌換的房間。日期可選不代表有房，建議換港口或人數再掃一次。")
                            .font(.footnote)
                            .foregroundStyle(.black)
                    }
                }
            }
            .navigationTitle("查房間")
            .cruiseBackground()
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .fullScreenCover(isPresented: $showingResults) {
                ScanResultsView(session: session)
            }
            .onChange(of: session.scanProgress.isRunning) { wasRunning, isRunning in
                if wasRunning && !isRunning && !session.offers.isEmpty {
                    showingResults = true
                }
            }
            .onChange(of: session.needsLogin) { _, needs in
                if needs { showingLogin = true; session.needsLogin = false }
            }
        }
    }

    private func portBinding(_ port: DeparturePort) -> Binding<Bool> {
        Binding(
            get: { session.scanConfig.ports.contains(port) },
            set: { isOn in
                if isOn {
                    session.scanConfig.ports.insert(port)
                } else {
                    session.scanConfig.ports.remove(port)
                }
            }
        )
    }
}


/// 掃描結果獨立頁：掃完自動跳出，返回回到掃描頁；篩選/匯出/查看付款方式都在這頁
struct ScanResultsView: View {
    @ObservedObject var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var maxCredits = 0
    @State private var weekendOnly = false
    @State private var terminals: [String: String] = [:]

    var body: some View {
        NavigationStack {
            List {
                Section("篩選") {
                    Picker("扣分上限", selection: $maxCredits) {
                        Text("全部").tag(0)
                        Text("扣 1 分").tag(1)
                        Text("扣 2 分以內").tag(2)
                        Text("扣 3 分以內").tag(3)
                        Text("扣 4 分以內").tag(4)
                    }
                    Toggle("只看週五六日出發", isOn: $weekendOnly)
                }
                Section {
                    ShareLink(item: exportText) {
                        Label("匯出結果（分享文字）", systemImage: "square.and.arrow.up")
                            .font(.headline).bold()
                    }
                }
                if groupedOffers.isEmpty {
                    Section {
                        Text("目前篩選條件下沒有航次，放寬扣分上限或取消週末篩選再看。")
                            .font(.body)
                            .foregroundStyle(.black)
                    }
                } else {
                    Section {
                        ForEach(groupedOffers) { group in
                            CabinDateRow(offers: group.offers, session: session, terminalLabel: terminalLabel(for: group.offers.first))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        }
                    }
                }
            }
            .navigationTitle("掃描結果（\(groupedOffers.count)筆）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("返回", systemImage: "chevron.left")
                            .font(.headline).bold()
                    }
                }
            }
            .cruiseBackground()
            .task { await loadTerminals() }
        }
    }

    /// 基隆碼頭標籤：查不到就不顯示、不猜；非基隆出發不標
    private func terminalLabel(for offer: CabinOffer?) -> String? {
        guard let offer, offer.port.displayName.contains("基隆"),
              let dep = terminals[offer.departureDate] else { return nil }
        if let retDate = returnDate(departure: offer.departureDate, itinerary: offer.itinerary),
           let ret = terminals[retDate] {
            return "⚓ \(dep.prefix(1))上\(ret.prefix(1))下（\(dep)碼頭）"
        }
        // 備援：船期表每筆是到港日，出發日之後 7 天內的下一筆即回程到港
        if let next = terminals.keys.filter({ $0 > offer.departureDate }).sorted().first,
           let ret = terminals[next], daysBetween(offer.departureDate, next) <= 7 {
            return "⚓ \(dep.prefix(1))上\(ret.prefix(1))下（\(dep)碼頭）"
        }
        return "⚓ \(dep.prefix(1))岸上船（\(dep)碼頭）"
    }

    private func daysBetween(_ a: String, _ b: String) -> Int {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let da = f.date(from: a), let db = f.date(from: b) else { return 999 }
        return Calendar.current.dateComponents([.day], from: da, to: db).day ?? 999
    }

    /// 回程日 = 出發日 + 夜數（支援「4天3夜」「3夜」「3晚」「4天」）
    private func returnDate(departure: String, itinerary: String) -> String? {
        var nights: Int? = nil
        if let m = itinerary.range(of: #"(\d+)\s*[夜晚]"#, options: .regularExpression) {
            nights = Int(itinerary[m].filter { $0.isNumber })
        } else if let m = itinerary.range(of: #"(\d+)\s*天"#, options: .regularExpression),
                  let days = Int(itinerary[m].filter { $0.isNumber }), days > 1 {
            nights = days - 1
        }
        guard let nights else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: departure),
              let r = Calendar.current.date(byAdding: .day, value: nights, to: d) else { return nil }
        return f.string(from: r)
    }

    private func loadTerminals() async {
        guard terminals.isEmpty,
              let url = URL(string: "https://xiaoxin-chat.rong0912236207.workers.dev/terminals"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let map = obj["terminals"] as? [String: String] else { return }
        terminals = map
    }

    /// 同一日期（同港口、同行程）的幾種房間放在一起，照日期排序
    private var groupedOffers: [CabinDateGroup] {
        var map: [String: [CabinOffer]] = [:]
        for offer in session.offers {
            if maxCredits > 0 && offer.cabinCredits > maxCredits { continue }
            if weekendOnly && !isWeekend(offer.departureDate) { continue }
            let key = offer.departureDate + "|" + offer.port.rawValue + "|" + offer.itinerary
            map[key, default: []].append(offer)
        }
        var groups: [CabinDateGroup] = []
        for (key, offers) in map {
            let sorted: [CabinOffer] = offers
            groups.append(CabinDateGroup(id: key, offers: sorted))
        }
        groups.sort { a, b in
            let da = a.offers.first?.departureDate ?? ""
            let db = b.offers.first?.departureDate ?? ""
            if da != db { return da < db }
            let pa = a.offers.first?.port.displayName ?? ""
            let pb = b.offers.first?.port.displayName ?? ""
            if pa != pb { return pa < pb }
            return (a.offers.first?.itinerary ?? "") < (b.offers.first?.itinerary ?? "")
        }
        return groups
    }

    private func isWeekend(_ dateText: String) -> Bool {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: dateText) else { return false }
        let weekday = Calendar.current.component(.weekday, from: date)
        return weekday == 1 || weekday == 6 || weekday == 7
    }

    private var exportText: String {
        var lines = ["星夢郵輪查詢結果"]
        for group in groupedOffers {
            guard let first = group.offers.first else { continue }
            lines.append("")
            lines.append(first.departureDate + "・" + first.port.displayName + "出發")
            lines.append(first.itinerary)
            for offer in group.offers {
                lines.append(offer.cabinTypeDisplayName + " 扣 " + String(offer.cabinCredits) + " 分")
            }
            if first.portChargesOffsetByCredits == true {
                lines.append("港務費可用客房積分抵扣")
            }
            if let charges = first.totalPortChargesTWD {
                lines.append("港務費 NT$" + String(charges) + "（" + String(first.passengers) + " 人合計）")
            }
        }
        return lines.joined(separator: "\n")
    }

}

struct CabinDateGroup: Identifiable {
    let id: String
    let offers: [CabinOffer]
}

/// 同一日期只顯示一次：日期、行程、港務費各一次，下面列出有的房型與扣分
struct CabinDateRow: View {
    let offers: [CabinOffer]
    @ObservedObject var session: SessionStore
    var terminalLabel: String? = nil

    var body: some View {
        if let first = offers.first {
            VStack(alignment: .leading, spacing: 9) {
                Text("📅 \(first.departureDate)・\(first.port.displayName)出發")
                    .font(.title3).bold()
                if let terminalLabel {
                    Text(terminalLabel)
                        .font(.headline).bold()
                        .foregroundStyle(Color(red: 0.05, green: 0.35, blue: 0.55))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Color(red: 0.88, green: 0.95, blue: 1.0), in: Capsule())
                }

                Text("🚢 " + first.itinerary)
                    .font(.body)
                    .bold()
                    .foregroundStyle(Color(red: 0.05, green: 0.25, blue: 0.65))
                FlowPills(names: offers.map { $0.cabinTypeDisplayName })
                Text("⭐ 扣 \(first.cabinCredits) 積分")
                    .font(.title3).bold()
                    .foregroundStyle(.red)
                if first.portChargesOffsetByCredits == true {
                    Text("港務費可用客房積分抵扣" + (first.portChargesCreditsNeeded.map { "（扣 \($0) 分）" } ?? ""))
                        .font(.subheadline)
                        .foregroundStyle(.green)
                } else if first.portChargesOffsetByCredits == false {
                    Text("港務費不能用客房積分抵扣")
                        .font(.subheadline)
                        .foregroundStyle(.black)
                }
                if let charges = first.totalPortChargesTWD {
                    Text("港務費：NT$\(charges)（\(first.passengers) 人合計）")
                        .font(.subheadline)
                        .foregroundStyle(.black)
                }
                if let result = session.offsetResults[first.departureDate + "|" + first.itinerary] {
                    Text(result).font(.subheadline).foregroundStyle(.green).bold()
                    Button("再查一次付款方式") {
                        Task { await session.checkPortOffset(offer: first) }
                    }
                    .font(.subheadline).bold()
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color(red: 0.90, green: 0.96, blue: 1.0), in: Capsule())
                } else if session.offsetChecking.contains(first.departureDate + "|" + first.itinerary) {
                    HStack { ProgressView(); Text("查付款方式中…").font(.subheadline) }
                } else {
                    Button("查看付款方式（港務費能不能用積分抵）") {
                        Task { await session.checkPortOffset(offer: first) }
                    }
                    .font(.subheadline).bold()
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color(red: 0.90, green: 0.96, blue: 1.0), in: Capsule())
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.black)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(red: 0.85, green: 0.90, blue: 0.97), lineWidth: 1))
            .shadow(color: .black.opacity(0.07), radius: 8, y: 3)
        }
    }
}


/// 房型藥丸標籤：一般藍底、皇宮紫、行政金
struct FlowPills: View {
    let names: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(names, id: \.self) { name in
                Text("🛏 " + name)
                    .font(.subheadline).bold()
                    .foregroundStyle(name.contains("皇宮") ? .white : (name.contains("行政") ? Color(red:0.45,green:0.30,blue:0.0) : Theme.navy))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(name.contains("皇宮") ? Color(red:0.55,green:0.0,blue:0.75) : (name.contains("行政") ? Color(red:1.0,green:0.82,blue:0.40) : Color(red:0.90,green:0.96,blue:1.0)), in: Capsule())
            }
        }
    }
}
