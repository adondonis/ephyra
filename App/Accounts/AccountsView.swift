import EphyraCore
import SwiftUI

struct AccountsView: View {
    @Environment(AccountManager.self) private var accounts
    @Environment(\.dismiss) private var dismiss
    @State private var signingOut: Account?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(accounts.accounts) { account in
                        row(for: account)
                    }
                }
                Section {
                    NavigationLink("Add Account") {
                        ServerAddressView { dismiss() }
                    }
                }
            }
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    private func row(for account: Account) -> some View {
        HStack {
            Button {
                accounts.switchTo(account.id)
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(account.username)
                            .foregroundStyle(.primary)
                        Text(account.server.displayName)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if account.id == accounts.activeAccount?.id {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(account.id == accounts.activeAccount?.id ? .isSelected : [])

            Menu("Options for \(account.username)", systemImage: "ellipsis") {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    signingOut = account
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .confirmationDialog(
                "Sign out \(account.username)?",
                isPresented: Binding(
                    get: { signingOut?.id == account.id },
                    set: { if !$0 { signingOut = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Sign Out", role: .destructive) {
                    Task { await accounts.signOut(account.id) }
                }
            }
        }
    }
}
