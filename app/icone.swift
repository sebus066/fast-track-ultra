// Dessine l'icône de l'app : deux curseurs et une jauge sur fond anthracite.
import AppKit

@main struct Icone {
    static func main() {
        let dossier = CommandLine.arguments[1]
        for base in [16, 32, 128, 256, 512] { for e in [1, 2] {
            let n = base * e
            let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
            let t = NSAffineTransform(); t.scale(by: CGFloat(n) / 1024); t.concat()
            dessiner()
            NSGraphicsContext.restoreGraphicsState()
            let nom = "icon_\(base)x\(base)\(e == 2 ? "@2x" : "").png"
            try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dossier + "/" + nom))
        } }
    }
    static func pave(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ h: CGFloat, _ r: CGFloat, _ c: NSColor) {
        c.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: l, height: h), xRadius: r, yRadius: r).fill()
    }
    static func dessiner() {
        let fond = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGradient(starting: NSColor(white: 0.25, alpha: 1), ending: NSColor(white: 0.08, alpha: 1))!.draw(in: fond, angle: -90)
        let ambre = NSColor(red: 1, green: 0.69, blue: 0.18, alpha: 1)
        for (x, y) in [(290.0, 560.0), (500.0, 380.0)] {
            pave(x - 13, 240, 26, 544, 13, NSColor(white: 0.02, alpha: 1))
            pave(x - 13, 240, 26, y - 240, 13, ambre)
            pave(x - 72, y - 40, 144, 80, 22, NSColor(red: 0.93, green: 0.91, blue: 0.85, alpha: 1))
            pave(x - 72, y - 5, 144, 10, 0, NSColor(white: 0.2, alpha: 1))
        }
        for i in 0..<9 {
            let c = i > 7 ? NSColor(red: 1, green: 0.32, blue: 0.27, alpha: 1) : i > 5 ? ambre : NSColor(red: 0.25, green: 0.82, blue: 0.5, alpha: 1)
            pave(660, 240 + CGFloat(i) * 61, 110, 46, 10, i < 7 ? c : c.withAlphaComponent(0.28))
        }
    }
}
