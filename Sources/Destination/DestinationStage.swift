import SwiftUI

enum InstallationDestination {
    case thisDevice
    case otherDevice

    static var suggested: InstallationDestination {
        if #available(iOS 27.0, *) { .thisDevice } else { .otherDevice }
    }
}

struct DestinationStage: View {
    @Binding var destination: InstallationDestination
    let next: () -> Void

    var body: some View {
        WizardPage(
            "Select Destination",
            subtitle: "Select the device you would like to use here"
        ) {
            VStack(spacing: 12) {
                DestinationRow(
                    title: "On This Device",
                    detail: "Needs iPadOS 27 or a pairing file on older versions (created by a computer)",
                    systemImage: "ipad",
                    isSelected: destination == .thisDevice
                ) {
                    withAnimation(.easeOut(duration: 0.12)) {
                        destination = .thisDevice
                    }
                }

                DestinationRow(
                    title: "On Another Device",
                    detail: "Use this device to install on an iPhone or iPad with iOS 27 or later (This device can work on any iOS version from iOS 17.4+)",
                    systemImage: "ipad.and.iphone",
                    isSelected: destination == .otherDevice
                ) {
                    withAnimation(.easeOut(duration: 0.12)) {
                        destination = .otherDevice
                    }
                }
            }
        } buttons: {
            Button("Next", action: next)
                .buttonStyle(.borderedProminent)
        }
    }
}

private struct DestinationRow: View {
    let title: String
    let detail: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isSelected ? Theme.accent : .secondary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.accent : .secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace, options: .speed(3)))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(isSelected ? Theme.accent.opacity(0.08) : Theme.field)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2)
            )
            .scaleEffect(isSelected ? 1.0 : 0.985)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
