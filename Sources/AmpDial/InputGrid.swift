// The input picker: a grid of tiles, three per row, one per visible input.
// The icon shows the connector type (from Hegel's input name), so an input renamed to
// "Turntable" still shows the analogue icon. The active input is filled with the accent colour.

import HegelCore
import SwiftUI

struct InputGrid: View {
    @Environment(AmpController.self) private var amp
    @Environment(AppSettings.self) private var settings

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Input").font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(settings.menuInputs(current: amp.input), id: \.number) { item in
                    let hegelName = settings.model.inputName(item.number) ?? ""
                    Button {
                        amp.selectInput(item.number)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: Self.symbol(forHegelInput: hegelName))
                                .font(.system(size: 15, weight: .medium))
                                .frame(height: 18)
                            Text(item.name)
                                .font(.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(InputTileStyle(isSelected: amp.input == item.number))
                    .help(item.name == hegelName ? hegelName : "\(item.name) (\(hegelName))")
                    .accessibilityLabel(item.name)
                    .accessibilityAddTraits(amp.input == item.number ? .isSelected : [])
                }
            }
        }
    }

    /// An SF Symbol for the connector type, chosen from Hegel's own input name.
    /// All names below were checked to exist on this Mac's macOS version.
    static func symbol(forHegelInput name: String) -> String {
        let lower = name.lowercased()
        if lower.hasPrefix("balanced") || lower.hasPrefix("xlr") { return "cable.connector" }
        if lower.hasPrefix("analog") { return "waveform" }
        if lower.hasPrefix("phono") { return "record.circle" }
        if lower.hasPrefix("coaxial") || lower.hasPrefix("bnc") { return "circle.circle" }
        if lower.hasPrefix("optical") { return "rays" }
        if lower.hasPrefix("usb") { return "laptopcomputer" }
        if lower.hasPrefix("network") { return "network" }
        return "circle"
    }
}

/// Tile look. A ButtonStyle gets the pressed state for free, so no view state is needed
/// (the app avoids @State; see AmpDialApp).
struct InputTileStyle: ButtonStyle {
    let isSelected: Bool
    /// Fill when selected: the accent colour for inputs, orange for mute.
    var selectedColor: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? selectedColor : Color.primary.opacity(configuration.isPressed ? 0.16 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isSelected ? 0 : 0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: isSelected)
    }
}
