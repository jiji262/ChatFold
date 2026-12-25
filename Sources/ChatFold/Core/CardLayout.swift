import Foundation

struct CardLine {
    let text: String
    let box: CGRect

    init(_ text: String, _ box: CGRect) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.box = box
    }
}

// 所有坐标以图片左上角为原点，单位为像素。只有设置窗口的模板用屏幕点。
struct CardLayout {
    let name: String
    var portrait: CGRect?
    var estimated = false
    static let settingsSize = CGSize(width: 640, height: 560)
    static let accountArea = CGRect(x: 176, y: 35, width: 340, height: 110)
    private static let portraitInSettings = CGRect(x: 200, y: 93, width: 36, height: 36)

    static func locate(_ lines: [CardLine], size: CGSize, kind: ClientKind) -> Self? {
        guard size.width > 0, size.height > 0 else { return nil }
        if kind == .wechat, let settings = settings(lines, size: size) { return settings }
        let anchors = lines.filter { isAccount($0.text, kind: kind) }
        guard anchors.count == 1, let box = anchors.first?.box, box.height > 0 else { return nil }
        let candidates = lines.filter {
            let gap = (box.minY - $0.box.maxY) / box.height
            return (-0.25...1.9).contains(gap) && abs($0.box.minX - box.minX) < box.height &&
                $0.box.height >= box.height * 0.8 && validName($0.text)
        }
        guard candidates.count == 1, let name = candidates.first else { return nil }
        let pair = name.box.union(box)
        let side = min(pair.height * 1.32, pair.minX - box.height)
        let avatar = CGRect(x: pair.minX - box.height * 0.8 - side, y: pair.midY - side / 2,
                            width: side, height: side).integral
        let fits = side >= pair.height * 0.75 && CGRect(origin: .zero, size: size).contains(avatar)
        return Self(name: name.text, portrait: fits ? avatar : nil, estimated: true)
    }

    private static func settings(_ lines: [CardLine], size: CGSize) -> Self? {
        let aspect = size.width / size.height
        let clipped = abs(aspect - accountArea.width / accountArea.height) < 0.04
        let template = clipped ? accountArea : CGRect(origin: .zero, size: settingsSize)
        let scale = size.width / template.width
        guard abs(size.height / scale - template.height) < 2 else { return nil }
        func inside(_ line: CardLine, _ reference: CGPoint) -> Bool {
            let x = line.box.minX / scale + template.minX
            let y = line.box.midY / scale + template.minY
            let tolerance: CGFloat = 8
            return abs(x - reference.x) <= tolerance && abs(y - reference.y) <= tolerance
        }
        guard lines.contains(where: { ["账号", "帐号"].contains($0.text) && inside($0, CGPoint(x: 198, y: 58)) }),
              lines.contains(where: { inside($0, CGPoint(x: 242, y: 122)) }) else { return nil }
        let names = lines.filter { inside($0, CGPoint(x: 242, y: 101)) && validName($0.text) }
        guard names.count == 1, let name = names.first else { return nil }
        let rect = portraitInSettings.offsetBy(dx: -template.minX, dy: -template.minY)
        return Self(name: name.text, portrait: rect.applying(.init(scaleX: scale, y: scale)).integral)
    }

    private static func isAccount(_ text: String, kind: ClientKind) -> Bool {
        let value = text.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "：", with: ":")
        let pattern = kind == .wechat ? "^微信号:[A-Za-z0-9_-]{5,40}$" : "^QQ(号|号码)?[:：]?[1-9][0-9]{4,11}$"
        return value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func validName(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= Roster.nameLimit,
              !["设置", "微信", "QQ", "编辑资料", "个人资料", "我的资料", "账号", "帐号"].contains(text)
        else { return false }
        return text.range(of: "^[0-9]{1,2}[:：][0-9]{2}$", options: .regularExpression) == nil
    }
}
