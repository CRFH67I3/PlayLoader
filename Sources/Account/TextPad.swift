import SwiftUI

struct TextPad: View {
    @Binding var text: String
    let onReturn: () -> Void
    @State private var symbols = false
    @State private var shift = false

    private static let letterRows = ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"]
    private static let symbolRows = ["1234567890", "-/:;()$&@\"", "[]{}#%^*+=", "_\\|~<>,?!'"]

    var body: some View {
        VStack(spacing: 8) {
            let rows = symbols ? Self.symbolRows : Self.letterRows
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    if index == rows.count - 1, !symbols {
                        iconKey(shift ? "shift.fill" : "shift", label: "Shift") { shift.toggle() }
                    }
                    ForEach(Array(rows[index]).map(String.init), id: \.self) { character in
                        characterKey(character)
                    }
                    if index == rows.count - 1 {
                        iconKey("delete.left", label: "Delete") {
                            if !text.isEmpty { text.removeLast() }
                        }
                    }
                }
            }
            HStack(spacing: 6) {
                Button {
                    symbols.toggle()
                    shift = false
                } label: {
                    Text(symbols ? "ABC" : "#+=")
                        .font(.callout.weight(.medium))
                        .keyCap()
                }
                .buttonStyle(.plain)
                .frame(width: 64)
                characterKey("@").frame(width: 48)
                characterKey(".").frame(width: 48)
                Button {
                    text.append(" ")
                } label: {
                    Image(systemName: "space").keyCap()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Space")
                iconKey("return", label: "Return", action: onReturn)
                    .frame(width: 64)
            }
        }
        .frame(maxWidth: 560)
    }

    private func characterKey(_ character: String) -> some View {
        let value = shift ? character.uppercased() : character
        return Button {
            text.append(value)
            shift = false
        } label: {
            Text(value)
                .font(.title3)
                .keyCap()
        }
        .buttonStyle(.plain)
    }

    private func iconKey(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .keyCap()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private extension View {
    func keyCap() -> some View {
        frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
    }
}
