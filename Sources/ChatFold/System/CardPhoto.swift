import CryptoKit
import Foundation
import Vision

struct CardPhoto: Sendable {
    let image: CGImage
    let kind: ClientKind
    let layout: CardLayout?
    private static let imageLimit = 2400

    static func read(_ url: URL, kind: ClientKind) throws -> Self {
        let image = try AvatarImage.decode(url, bound: imageLimit)
        return try recognize(image, kind: kind)
    }

    static func recognize(_ image: CGImage, kind: ClientKind) throws -> Self {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let size = CGSize(width: image.width, height: image.height)
        let lines = (request.results ?? []).compactMap { item -> CardLine? in
            guard let text = item.topCandidates(1).first?.string else { return nil }
            let box = item.boundingBox
            let pixels = CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                                width: box.width * size.width, height: box.height * size.height)
            return CardLine(text, pixels)
        }
        var layout = CardLayout.locate(lines, size: size, kind: kind)
        if layout?.estimated == true, let box = layout?.portrait {
            layout?.portrait = PortraitBounds.detect(in: image, near: box)
        }
        return Self(image: image, kind: kind, layout: layout)
    }

    var suggestion: AccountDetails? {
        guard let layout else { return nil }
        let photo = layout.portrait.flatMap { image.cropping(to: $0) }
        return AccountDetails.recognized(layout.name, photo: photo, kind: kind)
    }
}

extension AccountDetails {
    static func recognized(_ name: String, photo: CGImage?, kind: ClientKind) -> Self {
        guard let photo, let avatar = AvatarImage.png(photo) else { return Self(name: name) }
        // 只比较昵称与头像中心，避开 QQ 右下角的在线状态。单凭昵称不生成匹配标记。
        let bounds = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        let inset = bounds.width / 4
        let center = photo.cropping(to: bounds.insetBy(dx: inset, dy: inset))
        let signature = center.flatMap { AvatarImage.png($0) }.map { data -> Data in
            var hash = SHA256()
            hash.update(data: Data("\(kind.rawValue)\0\(name)\0".utf8))
            hash.update(data: data)
            return Data(hash.finalize())
        }
        return Self(name: name, avatar: avatar, signature: signature)
    }
}
