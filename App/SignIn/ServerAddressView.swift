import EphyraCore
import SwiftUI

/// First step of signing in: which server.
struct ServerAddressView: View {
    var onSignIn: () -> Void = {}

    private struct Server: Hashable {
        let address: ServerAddress
        let info: ServerInfo
    }

    @Environment(AccountManager.self) private var accounts
    @State private var input = ""
    @State private var isConnecting = false
    @State private var message: String?
    @State private var server: Server?

    var body: some View {
        Form {
            Section {
                TextField("Server address", text: $input, prompt: Text(verbatim: "music.example.com"))
                    // With a separate prompt, the title is not used as the accessibility label.
                    .accessibilityLabel("Server address")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.continue)
                    .onSubmit(connect)
            } footer: {
                if let message {
                    Text(message)
                        .foregroundStyle(.red)
                } else {
                    Text("The address you use to open Jellyfin in a browser.")
                }
            }
            Section {
                ProgressButton("Connect", isBusy: isConnecting, action: connect)
                    .disabled(input.isEmpty)
            }
        }
        .navigationTitle("Connect to Jellyfin")
        .navigationDestination(item: $server) { server in
            SignInView(server: server.address, serverName: server.info.name, onSignIn: onSignIn)
        }
    }

    private func connect() {
        guard !isConnecting, !input.isEmpty else { return }
        isConnecting = true
        message = nil
        Task {
            defer { isConnecting = false }
            do {
                let address = try ServerAddress(input)
                let info = try await JellyfinClient(server: address, identity: accounts.identity).serverInfo()
                server = Server(address: address, info: info)
            } catch {
                message = errorMessage(for: error)
            }
        }
    }
}
