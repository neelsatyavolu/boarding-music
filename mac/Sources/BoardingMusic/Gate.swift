import SwiftUI

/// The Gate design system (../DESIGN.md). DIN Alternate is the DIN that comes with macOS.
enum Gate {
    static let canvas = Color(hex: 0x17191C), panel = Color(hex: 0x202327), hover = Color(hex: 0x2A2E33), line = Color(hex: 0x363B41)
    static let field = Color(hex: 0x7D858E), ink = Color(hex: 0xF5F5F2), muted = Color(hex: 0xAEB4BB), signal = Color(hex: 0xFFC72C), danger = Color(hex: 0xFF8A7A)
    static let corner = 4.0
    static func din(_ size: CGFloat) -> Font { .custom("DIN Alternate", fixedSize: size) }
}

extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// A 40-point button: outlined, or filled yellow for the main action.
struct GateButton: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Gate.din(14))
            .foregroundStyle(main ? Gate.canvas : Gate.ink)
            .padding(.horizontal, 14)
            .frame(minWidth: 44, minHeight: 40)
            .background(main ? Gate.signal.opacity(configuration.isPressed ? 0.8 : 1) : over || configuration.isPressed ? Gate.hover : .clear, in: .rect(cornerRadius: Gate.corner))
            .overlay { if !main { RoundedRectangle(cornerRadius: Gate.corner).strokeBorder(Gate.field) } }
            .contentShape(.rect)
            .opacity(enabled ? 1 : 0.4)
            .onHover { over = $0 }
    }
}

/// The section and region tabs: plain words, with a yellow line under the open region.
struct TabWords: View {
    let title: String, size: CGFloat, open: Bool, underline: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Gate.din(size))
                .foregroundStyle(open || over ? Gate.ink : Gate.muted)
                .frame(minHeight: 40)
                .overlay(alignment: .bottom) { if underline, open { Rectangle().fill(Gate.signal).frame(height: 3) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// A search field in the app's own shape.
struct GateField: View {
    let prompt: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding
    let submit: () -> Void

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Gate.muted))
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(Gate.ink)
            .focused(focus)
            .onSubmit(submit)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .overlay { RoundedRectangle(cornerRadius: Gate.corner).strokeBorder(focus.wrappedValue ? Gate.signal : Gate.field, lineWidth: focus.wrappedValue ? 2 : 1) }
            .contentShape(.rect)
            .onTapGesture { focus.wrappedValue = true }
    }
}
