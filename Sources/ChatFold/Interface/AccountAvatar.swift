import SwiftUI

// 缺少照片时用备注、昵称或账号序号。颜色跟随账号，拖动排序后不变。
struct AccountAvatar: View {
    let profile: Profile
    var diameter: CGFloat = 36
    var muted = false
    @Environment(\.colorScheme) private var scheme
    private var color: Palette { Palette(scheme: scheme) }

    private static let colors = [0x315FC6, 0xA45426, 0x087564, 0x7552B2, 0xAD426C, 0x316D95]
    private var background: Color {
        let offset = profile.instance.app.kind == .qq ? 2 : 0
        let index = (max(1, profile.number) - 1) % Self.colors.count
        return Color(hex: Self.colors[(index + offset) % Self.colors.count])
    }

    private var initial: String {
        let name = profile.alias.isEmpty ? profile.nickname ?? "" : profile.alias
        guard let first = name.first(where: { !$0.isWhitespace }) else { return String(profile.number) }
        return String(first).uppercased()
    }

    var body: some View {
        Group {
            if let data = profile.avatar, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
                    .saturation(muted ? 0 : 1).opacity(muted ? 0.62 : 1)
            } else {
                Circle().fill(muted ? color.dim.opacity(0.14) : background)
                    .overlay {
                        Text(initial)
                            .font(.system(size: diameter / 2, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(muted ? color.ink.opacity(0.72) : .white)
                            .padding(.horizontal, diameter / 8)
                    }
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
