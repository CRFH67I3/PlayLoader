import SwiftUI

struct AccountStage: View {
    @ObservedObject var account: AccountController
    let next: () -> Void

    var body: some View {
        Group {
            switch account.phase {
            case .signedOut, .working:
                LoginView(account: account)
            case .needsCode:
                CodeView(account: account)
            case .signedIn(let appleID, let team):
                SignedInView(account: account, appleID: appleID, team: team, next: next)
            }
        }
        .onAppear { account.restore() }
    }
}

private struct LoginView: View {
    enum Field { case appleID, password }

    @ObservedObject var account: AccountController
    @State private var appleID = ""
    @State private var password = ""
    @State private var choosingServer = false
    @State private var active = Field.appleID
    @FocusState private var focus: Field?

    private var working: Bool { account.phase == .working }

    private func coolingDown(at now: Date) -> Bool {
        account.cooldownUntil.map { $0 > now } ?? false
    }

    var body: some View {
        WizardPage("Login with Apple ID", subtitle: "Used to create a free dev team for app installation.") {
            VStack(spacing: 12) {
                CapsuleField(placeholder: "email@provider.com", text: $appleID, field: Field.appleID, focus: $focus, pasteable: true, active: active == .appleID)
                    .simultaneousGesture(TapGesture().onEnded { active = .appleID })
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                CapsuleField(placeholder: "Password", text: $password, secure: true, field: Field.password, focus: $focus, pasteable: true, active: active == .password)
                    .simultaneousGesture(TapGesture().onEnded { active = .password })
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(signIn)
            }
            .disabled(working)
            .reveal(1)
            .onChange(of: focus) { _, field in
                if let field { active = field }
            }

            TextPad(text: active == .appleID ? $appleID : $password) {
                if active == .appleID {
                    active = .password
                } else {
                    signIn()
                }
            }
            .disabled(working)
            .frame(maxWidth: .infinity)
            .reveal(2)

            Text("Your email is private and only shared with Apple's servers for provisioning. Your email is not shared nor stored by PlayLoader")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .reveal(3)

            if account.cooldownUntil != nil {
                Text("Try again kater")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let error = account.error {
                ErrorText(text: error)
            }

            HStack {
                Text("Anisette server")
                Spacer()
                Button(account.anisetteSelection == nil ? "Automatic" : host(account.anisetteServer)) {
                    choosingServer = true
                }
                .disabled(working)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        } buttons: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let waiting = coolingDown(at: context.date)
                Button(action: signIn) {
                    if working {
                        ProgressView()
                    } else if waiting, let until = account.cooldownUntil {
                        Text("Wait \(Int(until.timeIntervalSince(context.date).rounded(.up)))s")
                    } else {
                        Text("Log In")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(working || waiting || appleID.isEmpty || password.isEmpty)
            }
        }
        .sheet(isPresented: $choosingServer) {
            AnisettePicker(account: account)
        }
    }

    private func host(_ server: String) -> String {
        URL(string: server)?.host ?? server
    }

    private func signIn() {
        guard !appleID.isEmpty, !password.isEmpty, !working, !coolingDown(at: .now) else { return }
        focus = nil
        account.signIn(appleID: appleID.trimmingCharacters(in: .whitespaces), password: password)
        password = ""
    }
}

private struct CodeView: View {
    @ObservedObject var account: AccountController
    @State private var code = ""
    @FocusState private var focused: Bool

    private var working: Bool { account.phase == .working }

    var body: some View {
        WizardPage("Verification Code", subtitle: "Enter the code shown on your other Apple devices.") {
            ZStack {
                TextField("", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .focused($focused)
                    .opacity(0.02)
                    .onChange(of: code) { _, value in
                        let digits = String(value.filter(\.isNumber).prefix(6))
                        if digits != value { code = digits }
                        if digits.count == 6 { submit() }
                    }
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { index in
                        let characters = Array(code)
                        Text(index < characters.count ? String(characters[index]) : "")
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .frame(maxWidth: 48, minHeight: 56)
                            .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(index == min(characters.count, 5) ? Theme.accent : .clear, lineWidth: 2)
                            )
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
            }
            .frame(maxWidth: .infinity)
            .reveal(1)

            CodePad(code: $code)
                .disabled(working)
                .frame(maxWidth: .infinity)
                .reveal(2)

            if let error = account.error {
                ErrorText(text: error)
            }
        } buttons: {
            Button {
                submit()
            } label: {
                if working { ProgressView() } else { Text("Verify") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(code.count < 6 || working)
        }
    }

    private func submit() {
        guard code.count == 6, !working else { return }
        focused = false
        account.submit(code: code)
        code = ""
    }
}

private struct CodePad: View {
    @Binding var code: String

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(1...9, id: \.self) { digit in
                key(String(digit))
            }
            PasteButton(payloadType: String.self) { strings in
                let digits = String((strings.first ?? "").filter(\.isNumber).prefix(6))
                guard !digits.isEmpty else { return }
                Task { @MainActor in code = digits }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.roundedRectangle(radius: 10))
            .tint(Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 50)
            key("0")
            Button {
                if !code.isEmpty { code.removeLast() }
            } label: {
                Image(systemName: "delete.left")
                    .font(.title3)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete")
        }
        .frame(maxWidth: 320)
    }

    private func key(_ digit: String) -> some View {
        Button {
            if code.count < 6 { code.append(digit) }
        } label: {
            Text(digit)
                .font(.title2)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct SignedInView: View {
    @ObservedObject var account: AccountController
    let appleID: String
    let team: String?
    let next: () -> Void
    @State private var managing = false

    var body: some View {
        WizardPage("Apple ID", subtitle: "You're signed in.") {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(Theme.accent)
                    Text(appleID.prefix(1).uppercased())
                        .font(.title.bold())
                        .foregroundStyle(.white)
                }
                .frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(appleID).font(.headline)
                    if let team {
                        Text(team).foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Loading team").foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.success)
            }
            .padding(20)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .reveal(1)
            Text("Free accounts can have 3 sideloaded apps at a time, and each lasts 7 days.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .reveal(2)
            AppIDCounter(manager: account.manager)
                .reveal(3)
            HStack {
                Button("Manage Account") { managing = true }
                Button("Sign Out") { account.signOut() }
            }
            .buttonStyle(.bordered)
            .reveal(4)
        } buttons: {
            Button("Next", action: next)
                .buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $managing) {
            AccountManagerView(manager: account.manager)
        }
    }
}


private struct AnisettePicker: View {
    @ObservedObject var account: AccountController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(title: "Automatic", detail: "Switches server if one stops working", server: nil)
                }
                Section {
                    ForEach(account.anisetteServers, id: \.self) { server in
                        row(title: URL(string: server)?.host ?? server, detail: nil, server: server)
                    }
                } header: {
                    Text("Servers")
                } footer: {
                    Text("Your anisette identity is stored on this device and stays the same on every server.")
                }
            }
            .navigationTitle("Anisette Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { account.loadAnisetteServers() }
        }
    }

    private func row(title: String, detail: String?, server: String?) -> some View {
        Button {
            account.selectAnisette(server)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    if let detail {
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    } else if server == account.anisetteServer, account.anisetteSelection == nil {
                        Text("In use").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if account.anisetteSelection == server {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                }
            }
        }
    }
}
