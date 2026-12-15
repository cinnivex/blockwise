import BlockwiseCore
import SwiftUI

/// The popover. Its height follows its content (sizingOptions = .preferredContentSize).
struct RootView: View {
    static let width: CGFloat = 320
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch store.phase {
                case .loading:
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(32)
                case .signedOut:
                    SignInView()
                case .signedIn:
                    VStack(spacing: 0) {
                        TimerSection()
                        Divider()
                        TodaySection()
                    }
                }
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: 8) {
            LogoMark()
            Text("Blockwise")
                .font(.system(size: 15, weight: .medium, design: .serif))
            Spacer()
            Menu {
                if store.phase == .signedIn {
                    Button("Open full timeline") { store.openSite("timeline") }
                    Button("Manage categories") { store.openSite("categories") }
                    Divider()
                }
                Toggle("Open at login", isOn: Binding(
                    get: { store.openAtLogin },
                    set: { store.openAtLogin = $0 }
                ))
                Text("Shortcut: ⌃⌥B")
                Divider()
                if store.phase == .signedIn {
                    if let email = store.email { Text("Signed in as \(email)") }
                    Button("Sign out") { Task { await store.signOut() } }
                }
                Button("Quit Blockwise") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct SignInView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Small blocks add up.")
                .font(.system(size: 18, weight: .medium, design: .serif))
            Text("Sign in with your Blockwise account to time your work from the menu bar.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                TextField("Email", text: $store.signInEmail)
                    .textContentType(.username)
                SecureField("Password", text: $store.signInPassword)
                    .textContentType(.password)
                    .onSubmit { Task { await store.signIn() } }
            }
            .textFieldStyle(.roundedBorder)
            .disabled(store.busy)

            if let error = store.error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                Task { await store.signIn() }
            } label: {
                Text(store.busy ? "Signing in…" : "Sign in")
            }
            .buttonStyle(PillButtonStyle(prominent: true, fullWidth: true))
            .keyboardShortcut(.defaultAction)
            .disabled(store.busy)

            HStack(spacing: 4) {
                Text("New to Blockwise?").foregroundStyle(.secondary)
                Button("Create an account") { store.openSite("signup") }
                    .buttonStyle(.link)
                    .foregroundStyle(Theme.accent)
            }
            .font(.callout)
        }
        .padding(16)
    }
}
