import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct Palette {
    let scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var base: Color { Color(hex: dark ? 0x1F2229 : 0xF7F9FD) }
    var control: Color { dark ? Color(hex: 0x2C313C) : .white }
    var ink: Color { Color(hex: dark ? 0xEEF2FA : 0x17243E) }
    var dim: Color { Color(hex: dark ? 0xA9B4C9 : 0x5E6D85) }
    var accent: Color { Color(hex: dark ? 0x89B7FF : 0x2059CC) }
    var action: Color { Color(hex: dark ? 0x215DD5 : 0x205DE1) }
    var marked: Color { Color(hex: dark ? 0x263B60 : 0xE1EDFF) }
    var unread: Color { Color(hex: dark ? 0xFF9AA6 : 0xB32340) }
    var badge: Color { Color(hex: 0xCB2441) }
    var hovering: Color { ink.opacity(0.06) }
    var rule: Color { ink.opacity(0.10) }
}

struct IconAction: View {
    let symbol: String
    let label: String
    let run: () -> Void
    @ViewState private var hovering = false

    init(_ symbol: String, _ label: String, run: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.run = run
    }

    var body: some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .background(.primary.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        let palette = Palette(scheme: scheme)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(palette.action, in: RoundedRectangle(cornerRadius: 11))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct Wordmark: View {
    var english = false

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 34, height: 34)
            Text("叠语").font(.system(size: 17, weight: .semibold))
            if english {
                Text("ChatFold").font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
