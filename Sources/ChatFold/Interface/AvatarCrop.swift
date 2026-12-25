import SwiftUI

// 显式使用属性包装器，兼容不带 SwiftUIMacros 插件的命令行工具包。
typealias ViewState<Value> = SwiftUI.State<Value>

struct AvatarCrop: View {
    @Environment(\.dismiss) private var dismiss
    let card: CardPhoto
    let save: (CGRect) -> Void
    @ViewState private var center: CGPoint
    @ViewState private var side: CGFloat
    private let scale: CGFloat
    private let size: CGSize
    private let range: ClosedRange<CGFloat>

    init(card: CardPhoto, save: @escaping (CGRect) -> Void) {
        self.card = card
        self.save = save
        let pixels = CGSize(width: card.image.width, height: card.image.height)
        let factor = min(380 / pixels.width, 265 / pixels.height)
        scale = factor
        size = CGSize(width: pixels.width * factor, height: pixels.height * factor)
        let limit = min(pixels.width, pixels.height)
        let minimum = min(12, limit / 2)
        range = minimum...limit
        let initial = card.layout?.portrait
        _side = State(initialValue: min(limit, max(minimum, initial?.width ?? limit / 3)))
        _center = State(initialValue: CGPoint(x: initial?.midX ?? pixels.width / 2, y: initial?.midY ?? pixels.height / 2))
    }

    private var rect: CGRect {
        let x = min(CGFloat(card.image.width) - side, max(0, center.x - side / 2))
        let y = min(CGFloat(card.image.height) - side, max(0, center.y - side / 2))
        return CGRect(x: floor(x), y: floor(y), width: floor(side), height: floor(side))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("拖动选框，对准本人头像").font(.headline)
            picture.frame(maxWidth: .infinity)
            HStack {
                Text("选框大小")
                Slider(value: $side, in: range).accessibilityLabel("选框大小")
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("使用头像") { save(rect); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 422)
    }

    private var picture: some View {
        let box = rect.applying(.init(scaleX: scale, y: scale))
        return Image(decorative: card.image, scale: 1)
            .resizable().frame(width: size.width, height: size.height)
            .overlay {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    path.addEllipse(in: box)
                }.fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
            }
            .overlay(alignment: .topLeading) {
                Circle().stroke(.white, lineWidth: 2)
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
            .clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                center = CGPoint(x: drag.location.x / scale, y: drag.location.y / scale)
            })
    }
}
