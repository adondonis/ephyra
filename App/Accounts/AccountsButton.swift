import EphyraCore
import SwiftUI

/// Opens the account list.
struct AccountsButton: View {
    @Environment(AccountManager.self) private var accounts
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Text(accounts.activeAccount?.initial ?? "")
                .font(.headline)
        }
        .accessibilityLabel("Accounts")
        .sheet(isPresented: $isPresented) {
            AccountsView()
        }
    }
}

extension Account {
    var initial: String {
        username.prefix(1).uppercased()
    }
}
