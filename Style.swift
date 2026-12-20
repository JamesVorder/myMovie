import AppKit

enum Effect: String, Codable, CaseIterable {
    case plain = "Plain", outline = "Outline", neon = "Neon", retro = "3D", shadow = "Shadow"
}

struct Style: Codable {
    var font = "System"
    var points = 96.0
    var ink = 0xffffff
    var background = 0
    var accent = 0xff589a
    var gradient = false
    var end = 0x252047
    var effect = Effect.plain

    static let presets: [(String, Style)] = [
        ("Classic", Style()),
        ("Postcard", Style(font: "Georgia-BoldItalic", points: 148, ink: 0xfff4cf,
            background: 0x136967, accent: 0x083f44, gradient: true, end: 0x082a42, effect: .shadow)),
        ("Disco", Style(font: "Futura-Bold", points: 168, ink: 0xffdf6e,
            background: 0x562586, accent: 0xef467e, gradient: true, end: 0x211049, effect: .retro)),
        ("Neon", Style(font: "AvenirNext-Bold", points: 160, ink: 0xdfffff,
            background: 0x06132c, accent: 0x00ddff, effect: .neon)),
        ("Pop", Style(font: "HelveticaNeue-CondensedBlack", points: 190, ink: 0xfff8ec,
            background: 0xff935c, accent: 0x472353, gradient: true, end: 0xff5374, effect: .outline))
    ]
}

func rgb(_ value: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16 & 255)/255, green: CGFloat(value >> 8 & 255)/255,
            blue: CGFloat(value & 255)/255, alpha: 1)
}

func renderCard(_ item: Item) throws -> CGImage {
    let s = item.style ?? Style()
    guard let c = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Problem("Cannot draw title") }
    c.setFillColor(rgb(s.background).cgColor)
    c.fill(CGRect(origin: .zero, size: size))
    if s.gradient, let gradient = CGGradient(colorsSpace: c.colorSpace,
        colors: [rgb(s.background).cgColor, rgb(s.end).cgColor] as CFArray, locations: nil) {
        c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1080), end: CGPoint(x: 1920, y: 0), options: [])
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    let subtitle = (item.subtitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    for p in stride(from: s.points, through: 24, by: -2) {
        let font = NSFont(name: s.font, size: p) ?? NSFont.systemFont(ofSize: p, weight: .semibold)
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph,
            .foregroundColor: rgb(s.ink)]
        let text = item.title as NSString
        let bounds = text.boundingRect(with: CGSize(width: 1600, height: 10000), options: options, attributes: attributes)
        let subAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: max(24, min(84, p * 0.48)), weight: .medium),
            .paragraphStyle: paragraph, .foregroundColor: rgb(s.ink)]
        let sub = subtitle.boundingRect(with: CGSize(width: 1600, height: 10000),
                                        options: options, attributes: subAttributes)
        let gap = subtitle.length == 0 ? 0 : max(24, p * 0.22)
        let subHeight = subtitle.length == 0 ? 0 : ceil(sub.height)
        let height = ceil(bounds.height) + gap + subHeight
        guard height < 840, bounds.width <= 1601, sub.width <= 1601 else { continue }
        let bottom = 540 - height / 2
        if subHeight > 0 {
            subtitle.draw(with: CGRect(x: 160, y: bottom, width: 1600, height: subHeight),
                          options: options, attributes: subAttributes)
        }
        let rect = CGRect(x: 160, y: bottom + subHeight + gap, width: 1600, height: ceil(bounds.height))
        switch s.effect {
        case .retro:
            var back = attributes
            back[.foregroundColor] = rgb(s.accent)
            for offset in (1...Int(p/10)).reversed() {
                text.draw(with: rect.offsetBy(dx: CGFloat(offset), dy: -CGFloat(offset)), options: options, attributes: back)
            }
        case .outline:
            attributes[.strokeWidth] = -5
            attributes[.strokeColor] = rgb(s.accent)
        case .shadow, .neon:
            let shadow = NSShadow()
            shadow.shadowColor = rgb(s.accent)
            shadow.shadowBlurRadius = p / 8
            shadow.shadowOffset = s.effect == .neon ? .zero : CGSize(width: p/18, height: -p/14)
            attributes[.shadow] = shadow
        case .plain: break
        }
        for _ in 0..<(s.effect == .neon ? 4 : 1) {
            text.draw(with: rect, options: options, attributes: attributes)
        }
        if let result = c.makeImage() { return result }
    }
    throw Problem("Please shorten the title")
}
