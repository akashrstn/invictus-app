import SwiftUI

/// Pairing: 1 server address, 2 the 8-digit code (two boxes of 4), 3 Pair.
struct PairingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    @State private var form: PairingForm
    @State private var message: String?
    @State private var isPairing = false
    @State private var isAsking = false
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case address, code
    }

    /// `form` is for previews and snapshots; the app starts from the saved address.
    init(form: PairingForm? = nil) {
        _form = State(initialValue: form ?? PairingForm())
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    Text("Pair this phone")
                        .font(.display(Tokens.Text.xxxl))
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.pairing")
                    Text("Connect to your server once. The phone keeps a token and syncs from then on.")
                        .font(.system(size: Tokens.Text.md))
                        .foregroundStyle(palette.muted)
                }

                step(1, "Server address") { addressField }
                step(2, "Code") { codeSection }
                step(3, "Pair") { pairSection }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s5)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(palette.paper.ignoresSafeArea())
        .onAppear {
            if form.address.isEmpty, let saved = model.serverAddress, !model.options.fixtureServer {
                form.address = saved
            }
        }
    }

    // MARK: - Steps

    private func step<Content: View>(_ number: Int, _ title: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.s3) {
            Text("\(number)")
                .font(.system(size: Tokens.Text.sm, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.ink)
                .frame(width: 28, height: 28)
                .background(Circle().fill(palette.ink.opacity(Tokens.Alpha.wash)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                Text(title)
                    .font(.display(Tokens.Text.lg, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .padding(.top, 2)
                content()
            }
        }
    }

    @ViewBuilder
    private var addressField: some View {
        Group {
            if isSnapshot {
                Text(form.address.isEmpty ? "Server address" : form.address)
                    .foregroundStyle(form.address.isEmpty ? palette.muted : palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Server address", text: $form.address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .address)
                    .onSubmit { focus = .code }
                    .accessibilityIdentifier("pair.address")
            }
        }
        .font(.system(size: Tokens.Text.md))
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.control)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper3))
    }

    private var codeSection: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            ZStack {
                HStack(spacing: Tokens.Space.s3) {
                    codeBox(form.boxes[0], filledBefore: 0)
                    codeBox(form.boxes[1], filledBefore: 4)
                }
                .accessibilityHidden(true)
                if !isSnapshot {
                    // The real field: invisible over the boxes, so a tap anywhere on them types.
                    TextField("", text: Binding(get: { form.code }, set: { form.setCode($0) }))
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .foregroundStyle(Color.clear)
                        .tint(Color.clear)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .contentShape(Rectangle())
                        .focused($focus, equals: .code)
                        .accessibilityLabel("Pairing code")
                        .accessibilityValue(form.code)
                        .accessibilityIdentifier("pair.code")
                }
            }
            .onChange(of: form.code) { _, code in
                if code.count == PairingForm.codeLength { focus = nil }
            }

            Text(form.hint)
                .font(.system(size: Tokens.Text.sm))
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("pair.hint")

            Button {
                Task { await askForCode() }
            } label: {
                Text(isAsking ? "Asking for a code…" : "Send a new code")
            }
            .buttonStyle(PillButtonStyle(primary: false))
            .disabled(isAsking || form.address.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("pair.newCode")
        }
    }

    private func codeBox(_ digits: String, filledBefore offset: Int) -> some View {
        let characters = Array(digits)
        let cursor = focus == .code ? form.code.count - offset : -1
        return HStack(spacing: Tokens.Space.s2) {
            ForEach(0..<4, id: \.self) { index in
                Text(index < characters.count ? String(characters[index]) : " ")
                    .font(.display(Tokens.Text.xxl, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(index == cursor ? Tokens.glow : palette.ink.opacity(Tokens.Alpha.rule))
                            .frame(height: 2)
                    }
            }
        }
        .padding(.horizontal, Tokens.Space.s3)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper3))
    }

    private var pairSection: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Button {
                Task { await pair() }
            } label: {
                Text(isPairing ? "Pairing…" : "Pair")
            }
            .buttonStyle(PillButtonStyle(primary: true))
            .disabled(!form.canPair || isPairing)
            .accessibilityIdentifier("pair.button")

            if let message {
                Text(message)
                    .font(.system(size: Tokens.Text.sm))
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("pair.message")
            }
        }
    }

    // MARK: - Actions

    private func pair() async {
        guard form.canPair else { return }
        focus = nil
        isPairing = true
        defer { isPairing = false }
        message = nil
        do {
            try await model.pair(address: form.address, code: form.code)
        } catch {
            if case .some(.server(let status, _)) = error as? APIError, status == 403 {
                form.codeRefused()
                message = form.triesLeft > 0 ? "That code did not work." : "No tries left. Send a new code."
            } else {
                message = PairingForm.message(for: error)
            }
        }
    }

    private func askForCode() async {
        isAsking = true
        defer { isAsking = false }
        do {
            try await model.requestCode(address: form.address)
            form.newCodeSent()
            message = "A new code is on its way."
        } catch {
            message = PairingForm.message(for: error)
        }
    }
}
