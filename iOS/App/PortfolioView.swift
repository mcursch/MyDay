import Charts
import MyDayCore
import SwiftUI

/// The top of Finance: investment value over time, or how to connect a brokerage.
struct InvestmentsSection: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    /// Set while the person is on the provider's page, so that coming back loads their accounts.
    @State private var linking = false

    private var brokerage: Connection? { store.connections.first { $0.provider == "snaptrade" } }

    var body: some View {
        Section {
            if let portfolio = store.finance?.portfolio, !portfolio.points.isEmpty {
                PortfolioChart(portfolio: portfolio)
                if let finance = store.finance {
                    NavigationLink("Accounts and holdings") {
                        CozyList { AccountSections(finance: finance) }.navigationTitle("Investments").navigationBarTitleDisplayMode(.inline)
                    }
                }
                if let error = brokerage?.error { Text(error).font(.footnote).foregroundStyle(.red) }
            } else if let brokerage {
                connect(brokerage)
            } else if let message = store.connectionMessage {
                Text(message).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: { Text("Investments") } footer: {
            if let portfolio = store.finance?.portfolio {
                Text("Your brokerage’s value updates about once a day. Changes include deposits and withdrawals."
                     + (portfolio.estimated ? " Values from before you connected are estimates." : " To see up to a year before you connected, turn on the free balance history add-on at dashboard.snaptrade.com/add-ons.")
                     + (portfolio.mixed ? " Only \(portfolio.currency) accounts are included." : ""))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, linking, let brokerage else { return }
            linking = false
            Task { await store.syncConnection(brokerage) }
        }
    }

    @ViewBuilder private func connect(_ item: Connection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("See your investments here", systemImage: "chart.line.uptrend.xyaxis").font(.headline)
            Text(status(item)).font(.subheadline).foregroundStyle(.secondary)
            if let message = store.connectionMessage ?? item.error { Text(message).font(.footnote).foregroundStyle(.red) }
        }
        .padding(.vertical, 4)
        if item.configured {
            Button("Connect Robinhood or another brokerage") {
                Task { if let url = await store.startConnection(item) { linking = true; openURL(url) } }
            }
            .disabled(store.changingImports)
            Button(store.changingImports ? "Syncing…" : "Already linked on SnapTrade? Sync now") { Task { await store.syncConnection(item) } }
                .disabled(store.changingImports)
        }
    }

    private func status(_ item: Connection) -> String {
        if !item.configured { return "Your server doesn’t have its SnapTrade keys yet. Add them to its .env file, then restart MyDay." }
        if item.connected, item.lastSync != nil, item.error == nil { return "SnapTrade is connected, but it hasn’t sent an account value yet. Right after linking, wait a few minutes and sync again." }
        return "MyDay can read your balances and holdings. It can’t trade."
    }
}

private struct PortfolioChart: View {
    let portfolio: Portfolio
    @AppStorage("portfolioRange") private var range = Portfolio.Range.month
    @State private var touched: Date?

    private func money(_ value: Double) -> String { value.formatted(.currency(code: portfolio.currency)) }

    var body: some View {
        let points = portfolio.points(in: range)
        let selected = touched.flatMap { date in points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
        let shown = selected ?? points.last
        let first = points.first?.value ?? 0, change = (shown?.value ?? 0) - first
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1
        // A flat line still needs some height around it.
        let span = (points.last?.date ?? .now).timeIntervalSince(points.first?.date ?? .now)
        let dates: Date.FormatStyle = span < 6 * 3600 ? .dateTime.hour().minute() : span < 2 * 86_400 ? .dateTime.hour()
            : span < 200 * 86_400 ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated)
        let isNew = portfolio.points.count == 1
        let room = max((high - low) * 0.12, high * 0.005, 1)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(money(shown?.value ?? 0)).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(isNew ? "Your graph starts today" : "\(change < 0 ? "▼" : change > 0 ? "▲" : "") \(money(abs(change)))\(first > 0 ? " (\((abs(change) / first).formatted(.percent.precision(.fractionLength(2)))))" : "") "
                     + (selected.map { "by " + $0.date.formatted(date: .abbreviated, time: range == .day || range == .week ? .shortened : .omitted) } ?? range.title))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Chart {
                ForEach(points) { LineMark(x: .value("Date", $0.date), y: .value("Value", $0.value)).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round)) }
                if let shown {
                    if selected != nil { RuleMark(x: .value("Date", shown.date)).foregroundStyle(.secondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1)) }
                    PointMark(x: .value("Date", shown.date), y: .value("Value", shown.value)).symbolSize(60)
                }
            }
            .foregroundStyle(.tint)
            .chartYScale(domain: (low - room)...(high + room))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: span < 2 * 86_400 ? 3 : 4)) { _ in AxisGridLine(); if !isNew { AxisValueLabel(format: dates) } } }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel { if let amount = value.as(Double.self) { Text(amount.formatted(.currency(code: portfolio.currency).precision(.fractionLength(high - low + 2 * room < 10 ? 2 : 0)))) } }
            } }
            .chartXSelection(value: $touched)
            .frame(height: 190)
            .accessibilityLabel("Investment value, \(range.title): from \(money(first)) to \(money(points.last?.value ?? 0))")
            Picker("Range", selection: $range) { ForEach(Portfolio.Range.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
        }
        .padding(.vertical, 6)
    }
}
