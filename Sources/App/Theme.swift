import SwiftUI

enum Theme {
    static let accent = Color.teal
    static let field = Color(uiColor: .tertiarySystemFill)
    static let group = Color(uiColor: .secondarySystemGroupedBackground)
    static let success = Color.green
    static let failure = Color.red
}

struct WizardStep {
    let number: Int
    let count: Int
}

private struct WizardStepKey: EnvironmentKey {
    static let defaultValue: WizardStep? = nil
}

private struct WizardBackKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var wizardStep: WizardStep? {
        get { self[WizardStepKey.self] }
        set { self[WizardStepKey.self] = newValue }
    }

    var wizardBack: (() -> Void)? {
        get { self[WizardBackKey.self] }
        set { self[WizardBackKey.self] = newValue }
    }
}

struct WizardPage<Content: View, Buttons: View>: View {
    let title: String
    let subtitle: String
    let content: Content
    let buttons: Buttons
    @Environment(\.wizardStep) private var step
    @Environment(\.wizardBack) private var back
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(_ title: String, subtitle: String, @ViewBuilder content: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
        self.buttons = buttons()
    }

    var body: some View {
        let regular = sizeClass == .regular
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                if let step {
                    Text("Step \(step.number) of \(step.count)")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.title.bold())
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, regular ? 28 : 16)
            .padding(.bottom, 16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .scrollDismissesKeyboard(.interactively)

            Divider()

            HStack(spacing: 12) {
                if let back {
                    Button("Back", action: back)
                        .buttonStyle(.bordered)
                }
                Spacer(minLength: 0)
                buttons
            }
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: regular ? 680 : .infinity, maxHeight: regular ? 760 : .infinity)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: regular ? 20 : 0, style: .continuous))
        .overlay {
            if regular {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color(uiColor: .separator), lineWidth: 0.5)
            }
        }
        .padding(regular ? 24 : 0)
    }
}

struct StatusRow: View {
    enum Status: Equatable {
        case idle(String)
        case busy(String)
        case ok(String)
        case failed(String)
    }

    let title: String
    let status: Status

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 22)
            Text(title)
            Spacer()
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }

    @ViewBuilder private var icon: some View {
        switch status {
        case .idle: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .busy: ProgressView().controlSize(.small)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.failure)
        }
    }

    private var text: String {
        switch status {
        case .idle(let text), .busy(let text), .ok(let text), .failed(let text): text
        }
    }
}

struct Panel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct Reveal: ViewModifier {
    let order: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .scaleEffect(shown ? 1 : 0.97, anchor: .top)
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.82).delay(0.07 * Double(order))) {
                    shown = true
                }
            }
    }
}

extension View {
    func reveal(_ order: Int) -> some View {
        modifier(Reveal(order: order))
    }
}

struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1).")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(step)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct ErrorText: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(Theme.failure)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct CapsuleField<Field: Hashable>: View {
    let placeholder: String
    @Binding var text: String
    var secure = false
    let field: Field
    var focus: FocusState<Field?>.Binding
    var pasteable = false
    var active: Bool?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .focused(focus, equals: field)
            if pasteable {
                PasteButton(payloadType: String.self) { strings in
                    guard let value = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !value.isEmpty else { return }
                    Task { @MainActor in text = value }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
                .tint(Theme.accent)
            }
        }
        .font(.title3)
        .padding(.leading, 22)
        .padding(.trailing, pasteable ? 8 : 22)
        .frame(minHeight: 56)
        .background(Theme.field, in: Capsule())
        .overlay(Capsule().stroke(active ?? (focus.wrappedValue == field) ? Theme.accent : .clear, lineWidth: 2))
        .contentShape(Capsule())
        .onTapGesture { focus.wrappedValue = field }
    }
}
