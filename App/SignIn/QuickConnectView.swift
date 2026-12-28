import EphyraCore
import SwiftUI

struct QuickConnectView: View {
    let client: JellyfinClient
    let onSignIn: () -> Void

    @Environment(AccountManager.self) private var accounts
    @Environment(\.highlight) private var highlight
    @State private var code: String?
    @State private var message: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 24) {
            if let message {
                ContentUnavailableView {
                    Label("Quick Connect Failed", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Get New Code") { attempt += 1 }
                        .buttonStyle(.glassProminent)
                        .tint(highlight)
                }
            } else if let code {
                Text(code)
                    .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                    .textSelection(.enabled)
                    .accessibilityLabel("Code")
                    .accessibilityValue(code.map(String.init).joined(separator: " "))
                Text("In a Jellyfin app where you are signed in, open Quick Connect from your user settings and enter this code.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                ProgressView("Waiting for approval")
            } else {
                ProgressView()
            }
        }
        .padding()
        .frame(maxWidth: 480)
        .navigationTitle("Quick Connect")
        .navigationBarTitleDisplayMode(.inline)
        // Leaving this screen cancels the wait.
        .task(id: attempt) {
            code = nil
            message = nil
            do {
                let request = try await client.startQuickConnect()
                code = request.code
                try accounts.add(try await client.signIn(whenApproved: request))
                onSignIn()
            } catch {
                message = errorMessage(for: error)
            }
        }
    }
}
