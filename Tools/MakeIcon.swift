import AppKit

enum IconError: Error { case bitmap, gradient, output }

func color(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
    func channel(_ shift: Int) -> CGFloat { CGFloat((value >> shift) & 255) / 255 }
    return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: alpha)
}

func bubble(_ box: CGRect, tailRight: Bool) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: box.minX, y: box.midY))
    path.addArc(tangent1End: CGPoint(x: box.minX, y: box.minY),
                tangent2End: CGPoint(x: box.maxX, y: box.minY), radius: 108)
    path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.minY),
                tangent2End: CGPoint(x: box.maxX, y: box.maxY), radius: 108)
    path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.maxY),
                tangent2End: CGPoint(x: box.minX, y: box.maxY), radius: 108)
    let anchor = box.minX + 125
    path.addLine(to: CGPoint(x: anchor + 102, y: box.maxY))
    path.addLine(to: CGPoint(x: anchor + 14, y: box.maxY + 76))
    path.addQuadCurve(to: CGPoint(x: anchor - 12, y: box.maxY + 62),
                      control: CGPoint(x: anchor - 12, y: box.maxY + 94))
    path.addLine(to: CGPoint(x: anchor - 12, y: box.maxY))
    path.addArc(tangent1End: CGPoint(x: box.minX, y: box.maxY),
                tangent2End: CGPoint(x: box.minX, y: box.minY), radius: 108)
    path.closeSubpath()
    var flip = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * box.midX, ty: 0)
    return tailRight ? path.copy(using: &flip) ?? path : path
}

func paint(_ context: CGContext) throws {
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let plate = CGPath(roundedRect: rect, cornerWidth: 194, cornerHeight: 194, transform: nil)
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x0B1D54, 0.24))
    context.addPath(plate)
    context.setFillColor(color(0x254DBE))
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.addPath(plate)
    context.clip()
    let colors = [color(0x58ACFF), color(0x246CF5), color(0x2B41BC)]
    guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: colors as CFArray, locations: [0, 0.46, 1]) else {
        throw IconError.gradient
    }
    context.drawLinearGradient(gradient, start: CGPoint(x: 320, y: 100),
                               end: CGPoint(x: 630, y: 925), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.addPath(plate)
    context.setLineWidth(8)
    context.setStrokeColor(color(0xFFFFFF, 0.26))
    context.strokePath()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x0C297A, 0.3))
    context.addPath(bubble(CGRect(x: 370, y: 236, width: 445, height: 346), tailRight: true))
    context.setFillColor(color(0x6FF1D3))
    context.fillPath()
    context.addPath(bubble(CGRect(x: 209, y: 384, width: 456, height: 338), tailRight: false))
    context.setFillColor(color(0xFCFDFF))
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.setFillColor(color(0x2660DC))
    for x in [310, 405, 500] {
        context.fillEllipse(in: CGRect(x: x, y: 518, width: 64, height: 64))
    }
}

func render(_ size: Int, to file: URL) throws {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw IconError.bitmap
    }
    context.translateBy(x: 0, y: CGFloat(size))
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: -scale)
    try paint(context)
    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw IconError.output }
    try png.write(to: file)
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size, to: directory.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2, to: directory.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
