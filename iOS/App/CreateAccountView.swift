import SwiftUI

/// The fields for creating the account, inside a Form.
struct CreateAccountFields: View {
    @ObservedObject var store: MyDayStore
    var onDone: () -> Void = {}
    @State private var username = ""
    @State private var password = ""
    @State private var again = ""
    @State private var code = ""
    @State private var failure: String?
    @State private var saving = false
    /// Fixed when the form opens, so that the code field does not vanish while signing in.
    private let needsCode: Bool

    init(store: MyDayStore, onDone: @escaping () -> Void = {}) {
        self.store = store
        self.onDone = onDone
        needsCode = !store.isConnected
    }

    private var ready: Bool {
        username.trimmingCharacters(in: .whitespaces).count >= 3 && password.count >= 12 && password == again && (!needsCode || !code.isEmpty) && !saving
    }

    var body: some View {
        Section {
            TextField("Username", text: $username)
                .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Password", text: $password).textContentType(.newPassword)
            SecureField("Repeat password", text: $again).textContentType(.newPassword)
        } footer: {
            if !again.isEmpty && password != again { Text("The passwords do not match.").foregroundStyle(.red) }
            else { Text("Use at least 12 characters for the password. There is no email reset, so save it in a password manager.") }
        }
        if needsCode {
            Section {
                SecureField("Setup code", text: $code)
            } footer: { Text("This proves the server is yours. It is MYDAY_WRITE_TOKEN in the server’s .env file.") }
        }
        if let failure { Section { Text(failure).foregroundStyle(.red) } }
        Section {
            Button(saving ? "Creating…" : "Create account") { create() }.disabled(!ready)
        } footer: { Text("Everything already in MyDay will belong to this account. Use it to sign in on the website too.") }
    }

    private func create() {
        saving = true
        Task {
            failure = await store.createAccount(username: username.trimmingCharacters(in: .whitespaces), password: password,
                                                setupCode: needsCode ? code.trimmingCharacters(in: .whitespacesAndNewlines) : nil)
            saving = false
            if failure == nil { onDone() }
        }
    }
}

/// For an iPhone that still uses the original token.
struct CreateAccountSheet: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CozyForm { CreateAccountFields(store: store) { dismiss() } }
                .navigationTitle("Create your account")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
