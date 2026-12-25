import CoreGraphics
import Foundation

// 名片的留白随客户端版本变化。只在昵称左侧的小范围内找头像，背景太复杂时留给用户框选。
enum PortraitBounds {
    private static let resolution = 96
    private static let channels = 4
    private static let contrast = 24

    static func detect(in image: CGImage, near box: CGRect) -> CGRect? {
        let margin = box.width / 5
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let region = box.insetBy(dx: -margin, dy: -margin).integral.intersection(bounds)
        guard let crop = image.cropping(to: region),
              let context = CGContext(data: nil, width: resolution, height: resolution,
                                      bitsPerComponent: 8, bytesPerRow: resolution * channels,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: resolution, height: resolution))
        guard let raw = context.data else { return nil }
        let pixels = raw.assumingMemoryBound(to: UInt8.self)
        let projection = project(pixels)
        guard let horizontal = span(projection.x), let vertical = span(projection.y) else { return nil }
        let sx = region.width / CGFloat(resolution)
        let sy = region.height / CGFloat(resolution)
        let width = CGFloat(horizontal.count) * sx
        let height = CGFloat(vertical.count) * sy
        guard (0.8...1.25).contains(width / height) else { return nil }
        let side = floor(min(width, height))
        let x = region.minX + CGFloat(horizontal.lowerBound) * sx + (width - side) / 2
        let y = region.minY + CGFloat(vertical.lowerBound) * sy + (height - side) / 2
        let result = CGRect(x: x.rounded(), y: y.rounded(), width: side, height: side)
        return bounds.contains(result) && side > 0 ? result : nil
    }

    private static func project(_ pixels: UnsafePointer<UInt8>) -> (x: [Int], y: [Int]) {
        let last = resolution - 1
        let corners = [0, last, resolution * last, resolution * resolution - 1]
        let rgb = 0..<3
        let background = rgb.map { channel in
            corners.map { Int(pixels[$0 * channels + channel]) }.sorted()[1]
        }
        var columns = [Int](repeating: 0, count: resolution)
        var rows = columns
        for index in 0..<(resolution * resolution) {
            let offset = index * channels
            guard rgb.contains(where: { abs(Int(pixels[offset + $0]) - background[$0]) >= contrast }) else { continue }
            columns[index % resolution] += 1
            rows[index / resolution] += 1
        }
        return (columns, rows)
    }

    private static func span(_ counts: [Int]) -> Range<Int>? {
        let middle = resolution / 2
        let cutoff = resolution / 10
        let first = counts[..<middle].lastIndex { $0 < cutoff }.map { $0 + 1 } ?? 0
        let end = counts[middle...].firstIndex { $0 < cutoff } ?? resolution
        guard end - first >= resolution / 3, end - first < resolution else { return nil }
        return first..<end
    }
}
