import EphyraCore
import SwiftUI

/// Switches between accounts, adds more and signs out.
struct AccountsSection: View {
    let dismiss: () -> Void

    @Environment(AccountManager.self) private var accounts
    @Environment(\.highlight) private var highlight
    @State private var signingOut: Account?

    var body: some View {
        Section("Accounts") {
            ForEach(accounts.accounts) { account in
                row(for: account)
            }
            NavigationLink("Add Account") {
                ServerAddressView { dismiss() }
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
                            .foregroundStyle(highlight)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(account.id == accounts.activeAccount?.id ? .isSelected : [])

            MoreMenu(
                title: "Options for \(account.username)",
                reach: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
            ) {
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
            } message: {
                Text("This deletes the downloads of this account from this device.")
            }
        }
    }
}
