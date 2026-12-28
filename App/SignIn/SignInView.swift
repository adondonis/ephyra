import EphyraCore
import SwiftUI

/// Second step of signing in: password or Quick Connect.
struct SignInView: View {
    let server: ServerAddress
    let serverName: String
    @State var username = ""
    var onSignIn: () -> Void = {}

    private enum Field {
        case username, password
    }

    @Environment(AccountManager.self) private var accounts
    @FocusState private var focus: Field?
    @State private var password = ""
    @State private var isSigningIn = false
    @State private var message: String?
    @State private var offersQuickConnect = false

    private var client: JellyfinClient {
        JellyfinClient(server: server, identity: accounts.identity)
    }

    var body: some View {
        Form {
            Section {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(signIn)
            } header: {
                Text(serverName)
            } footer: {
                if let message {
                    Text(message)
                        .foregroundStyle(.red)
                }
            }
            Section {
                // Jellyfin allows accounts without a password.
                ProgressButton("Sign In", isBusy: isSigningIn, action: signIn)
                    .disabled(username.isEmpty)
            }
            if offersQuickConnect {
                Section {
                    NavigationLink("Use Quick Connect") {
                        QuickConnectView(client: client, onSignIn: onSignIn)
                    }
                } footer: {
                    Text("Sign in by approving a code in another Jellyfin app.")
                }
            }
        }
        .navigationTitle("Sign In")
        .task {
            offersQuickConnect = (try? await client.isQuickConnectEnabled()) ?? false
        }
    }

    private func signIn() {
        guard !isSigningIn, !username.isEmpty else { return }
        isSigningIn = true
        message = nil
        Task {
            defer { isSigningIn = false }
            do {
                try accounts.add(try await client.signIn(username: username, password: password))
                onSignIn()
            } catch JellyfinError.unauthorized {
                message = "Wrong username or password."
            } catch {
                message = errorMessage(for: error)
            }
        }
    }
}
