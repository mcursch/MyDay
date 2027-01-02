import SwiftUI
import MyDayCore

struct FinanceView: View {
    @ObservedObject var store: MyDayStore
    @State private var showingAdd = false
    @State private var editing: Expense?

    private var monthTotal: Int {
        let month = Expense.day(from: .now).prefix(7)
        return store.expenses.filter { $0.spentOn.hasPrefix(month) }.reduce(0) { $0 + $1.amountCents }
    }

    var body: some View {
        CozyList {
            if store.showingCachedData {
                Label("Showing last synced expenses", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            InvestmentsSection(store: store)
            if store.expenses.isEmpty {
                Section("Expenses") { Text("No expenses yet. Tap + to add one.").foregroundStyle(.secondary) }
            } else {
                Section("Expenses") {
                    LabeledContent("This month", value: Expense.currency(monthTotal)).font(.headline)
                    ForEach(store.expenses) { expense in
                        Button { editing = expense } label: { ExpenseRow(expense: expense) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit expense")
                    }
                    .onDelete { offsets in
                        for expense in offsets.map({ store.expenses[$0] }) { Task { await store.delete(expense) } }
                    }
                }
            }
            if let finance = store.finance { BankActivity(finance: finance) }
        }
        .navigationTitle("Finance")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingAdd = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add expense")
            }
        }
        .sheet(isPresented: $showingAdd) { ExpenseSheet(store: store, expense: nil) }
        .sheet(item: $editing) { ExpenseSheet(store: store, expense: $0) }
        .refreshable { await store.refresh(); await store.loadConnections() }
        .task { await store.loadConnections() }
    }
}

private struct ExpenseRow: View {
    let expense: Expense

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(expense.title).font(.headline)
                Text([expense.category, expense.date?.formatted(date: .abbreviated, time: .omitted)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if !expense.notes.isEmpty {
                    Text(expense.notes).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(expense.amountText).font(.headline.monospacedDigit())
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct ExpenseSheet: View {
    @ObservedObject var store: MyDayStore
    let expense: Expense?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var amount: String
    @State private var category: String
    @State private var date: Date
    @State private var notes: String
    @State private var saving = false

    init(store: MyDayStore, expense: Expense?) {
        self.store = store
        self.expense = expense
        _title = State(initialValue: expense?.title ?? "")
        _amount = State(initialValue: expense.map { String(format: "%d.%02d", $0.amountCents / 100, $0.amountCents % 100) } ?? "")
        _category = State(initialValue: expense?.category ?? "Other")
        _date = State(initialValue: expense?.date ?? .now)
        _notes = State(initialValue: expense?.notes ?? "")
    }

    private var categories: [String] {
        Expense.categories.contains(category) ? Expense.categories : Expense.categories + [category]
    }

    var body: some View {
        NavigationStack {
            CozyForm {
                Section {
                    TextField("What did you buy?", text: $title)
                    LabeledContent("Amount (USD)") {
                        TextField("0.00", text: $amount)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0) }
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section("Notes") { TextField("Optional", text: $notes, axis: .vertical) }
                if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(expense == nil ? "New expense" : "Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let cents = Expense.cents(from: amount) else { return }
                        saving = true
                        Task {
                            let draft = ExpenseDraft(title: title, amountCents: cents, category: category, date: date, notes: notes)
                            if await store.save(draft, id: expense?.id) { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || Expense.cents(from: amount) == nil || saving)
                }
            }
        }
    }
}
