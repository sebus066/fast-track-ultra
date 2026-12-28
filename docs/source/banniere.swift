// Modélise la carte en 3D, l'éclaire et compose la bannière du README.
// Usage : make banniere
import AppKit
import Metal
import SceneKit

let L = 1280.0, H = 440.0, ECH = 2.0
let P = 32.0, HP = 4.9, PROF = 17.0            // façade et profondeur, en cm
let ivoire = NSColor(srgbRed: 0.94, green: 0.91, blue: 0.82, alpha: 1)
func gris(_ v: Double) -> NSColor { NSColor(srgbRed: v, green: v * 1.01, blue: v * 1.04, alpha: 1) }
func X(_ f: Double) -> Double { (f - 0.5) * P }
func Y(_ py: Double) -> Double { (0.5 - py / 172) * HP }

let env = ProcessInfo.processInfo.environment
func reg(_ k: String, _ d: Double) -> Double { Double(env[k] ?? "") ?? d }
func matiere(_ c: Any, rugueux: Double, metal: Double = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = c; m.roughness.contents = rugueux; m.metalness.contents = metal
    return m
}
let coque = matiere(gris(0.065), rugueux: 0.42, metal: 0.1)
let facade = matiere(gris(0.33), rugueux: 0.5, metal: 0.25)
let alu = matiere(gris(0.80), rugueux: 0.34, metal: 0.55)
let noir = matiere(gris(0.02), rugueux: 0.45)
let caoutchouc = matiere(gris(0.06), rugueux: 0.55)
let creme = matiere(ivoire, rugueux: 0.42)
let chrome = matiere(gris(0.88), rugueux: 0.2, metal: 0.75)

let scene = SCNScene()
let carte = SCNNode()
scene.rootNode.addChildNode(carte)

func pose(_ g: SCNGeometry, _ m: SCNMaterial, _ x: Double, _ y: Double, _ z: Double, face: Bool = false, dans: SCNNode = carte) -> SCNNode {
    g.materials = [m]
    let n = SCNNode(geometry: g)
    n.position = SCNVector3(x, y, z)
    if face { n.eulerAngles.x = .pi / 2 }       // l'axe du cylindre vise l'avant
    dans.addChildNode(n)
    return n
}
func profil(_ l: Double, _ h: Double, _ r: Double, ep: Double, biseau: Double = 0) -> SCNShape {
    let c = NSBezierPath(roundedRect: NSRect(x: -l/2, y: -h/2, width: l, height: h), xRadius: r, yRadius: r)
    c.flatness = 0.004
    let s = SCNShape(path: c, extrusionDepth: ep)
    s.chamferRadius = biseau
    return s
}
func cylindre(_ r: Double, _ h: Double, biseau: Double = 0) -> SCNGeometry {
    let g: SCNGeometry
    if biseau > 0 {
        let c = SCNShape(path: { let p = NSBezierPath(ovalIn: NSRect(x: -r, y: -r, width: 2*r, height: 2*r)); p.flatness = 0.002; return p }(), extrusionDepth: h)
        c.chamferRadius = biseau; g = c
    } else { let c = SCNCylinder(radius: r, height: h); c.radialSegmentCount = 96; g = c }
    return g
}

// Boîtier : coque extrudée, filet d'aluminium, façade
_ = pose(profil(P, HP, 1.5, ep: PROF, biseau: 0.12), coque, 0, 0, -PROF/2)
_ = pose(profil(P + 0.14, HP + 0.14, 1.57, ep: 0.6, biseau: 0.08), alu, 0, 0, 0.12)
_ = pose(profil(P - 0.12, HP - 0.12, 1.44, ep: 0.3, biseau: 0.07), facade, 0, 0, 0.26)
let Z = 0.41
// Dessus : reflet doux, deux plis courbes et le nom
func dessus() -> NSImage {
    let e = 80.0, t = NSSize(width: (P - 2.6) * e, height: PROF * e), i = NSImage(size: t); i.lockFocus()
    NSGradient(colors: [NSColor(white: 1, alpha: 0.13), NSColor(white: 1, alpha: 0)])!.draw(in: NSRect(origin: .zero, size: t), relativeCenterPosition: NSPoint(x: -0.35, y: 0.25))
    for s in [-1.0, 1.0] {
        for (dx, v, a) in [(0.0, 0.0, 0.75), (0.05, 1.0, 0.28)] {
            let m = t.width / 2 + s * (t.width / 2 - 2.0 * e) + dx * e, c = NSBezierPath()
            c.move(to: NSPoint(x: m + s * 0.5 * e, y: 1.7 * e))
            c.curve(to: NSPoint(x: m + s * 0.5 * e, y: t.height - 1.7 * e), controlPoint1: NSPoint(x: m - s * 0.5 * e, y: 4.5 * e), controlPoint2: NSPoint(x: m - s * 0.5 * e, y: t.height - 4.5 * e))
            NSColor(white: v, alpha: a).setStroke(); c.lineWidth = 0.07 * e; c.lineCapStyle = .round; c.stroke()
        }
    }
    let n = NSAttributedString(string: "M-AUDIO", attributes: [.font: NSFont.systemFont(ofSize: 3.0 * e, weight: .heavy, width: .expanded), .foregroundColor: NSColor(white: 0.93, alpha: 1), .kern: 4])
    n.draw(at: NSPoint(x: (t.width - n.size().width) / 2, y: t.height * 0.47 - n.size().height / 2))
    i.unlockFocus(); return i
}
let md = matiere(dessus(), rugueux: 0.5); md.blendMode = .alpha; md.writesToDepthBuffer = false
md.diffuse.mipFilter = .linear; md.diffuse.maxAnisotropy = 16
md.lightingModel = .constant
let couvercle = pose(SCNPlane(width: P - 2.6, height: PROF), md, 0, HP/2 + 0.02, -PROF/2)
couvercle.eulerAngles.x = -.pi/2; couvercle.castsShadow = false; couvercle.renderingOrder = 4
for (x, z) in [(-12.5, -2.0), (12.5, -2.0), (-12.5, -15), (12.5, -15)] { _ = pose(cylindre(0.8, 0.5), caoutchouc, x, -HP/2 - 0.2, z) }

// Sérigraphie de la façade
func serigraphie() -> NSImage {
    let e = 80.0, t = NSSize(width: P * e, height: HP * e)
    let img = NSImage(size: t); img.lockFocus()
    let u = P * e / 1152
    func texte(_ s: String, _ f: Double, _ py: Double, _ c: Double, _ gras: Bool, _ col: NSColor, dx: Double = 0) {
        let a = NSAttributedString(string: s, attributes: [.font: NSFont(name: gras ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium", size: c * u)!, .foregroundColor: col])
        a.draw(at: NSPoint(x: f * t.width + dx * u - a.size().width / 2, y: t.height * (1 - py / 172) - a.size().height / 2))
    }
    let clair = NSColor(white: 0.86, alpha: 1)
    for (f, n, s) in [(0.082, "1", "Mic/Inst"), (0.216, "2", "Mic/Inst"), (0.350, "3", "Mic"), (0.484, "4", "Mic")] {
        texte(s, f, 21, 11, false, clair); texte(n, f, 130, 18, true, ivoire, dx: -45)
    }
    for (f, s) in [(0.612, "Ch1"), (0.694, "Ch2"), (0.776, "Ch3"), (0.858, "Ch4"), (0.938, "Main")] { texte(s, f, 18, 11, false, clair) }
    texte("Fast Track Ultra", 0.246, 152, 16, true, NSColor(white: 0.04, alpha: 1))
    clair.setStroke()
    for (f, py, r) in [0.612, 0.694, 0.776, 0.858, 0.938].map({ ($0, 57.0, 25.0) }) + [0.612, 0.694].map({ ($0, 125.0, 23.0) }) {
        for a in stride(from: -135.0, through: 135, by: 27) {
            let c = NSBezierPath(); c.lineWidth = 1.3 * u
            let s = sin(a * .pi/180), k = cos(a * .pi/180), cx = f * t.width, cy = t.height * (1 - py/172)
            c.move(to: NSPoint(x: cx + s*r*u, y: cy + k*r*u)); c.line(to: NSPoint(x: cx + s*(r+4)*u, y: cy + k*(r+4)*u)); c.stroke()
        }
    }
    img.unlockFocus(); return img
}
let deco = matiere(serigraphie(), rugueux: 0.6); deco.transparencyMode = .aOne; deco.blendMode = .alpha
deco.diffuse.mipFilter = .linear; deco.diffuse.maxAnisotropy = 16; deco.writesToDepthBuffer = false
let feuille = pose(SCNPlane(width: P, height: HP), deco, 0, 0, Z + 0.012); feuille.castsShadow = false; feuille.renderingOrder = 5

// Prises, boutons, molettes
let u = P / 1152
for (i, f) in [0.082, 0.216, 0.350, 0.484].enumerated() {
    let x = X(f), y = Y(80)
    let bague = SCNTube(innerRadius: 41 * u, outerRadius: 45.5 * u, height: 0.22); bague.radialSegmentCount = 128
    _ = pose(bague, alu, x, y, Z + 0.1, face: true)
    let puits = SCNTube(innerRadius: 34 * u, outerRadius: 41.5 * u, height: 0.14); puits.radialSegmentCount = 128
    _ = pose(puits, caoutchouc, x, y, Z + 0.08, face: true)
    _ = pose(cylindre(34 * u, 0.02), noir, x, y, Z + 0.02, face: true)
    _ = pose(SCNBox(width: 0.4, height: 0.24, length: 0.12, chamferRadius: 0.04), alu, x, y + 37 * u, Z + 0.12)
    for a in [90.0, 210, 330] {
        _ = pose(cylindre(3.6 * u, 0.2), chrome, x + 21*u*cos(a * .pi/180), y + 21*u*sin(a * .pi/180), Z + 0.1, face: true)
    }
    if i < 2 {
        let j = SCNTube(innerRadius: 9 * u, outerRadius: 12 * u, height: 0.14); j.radialSegmentCount = 64
        _ = pose(j, chrome, x, y, Z + 0.07, face: true)
    }
    _ = pose(cylindre(13.5 * u, 0.62, biseau: 0.1), creme, x + 68 * u, Y(66), Z + 0.31)
}
func molette(_ f: Double, _ py: Double, _ r0: Double, _ angle: Double) {
    let r = r0 * u, h = 1.75, haut = 0.56, n = SCNNode()
    n.position = SCNVector3(X(f), Y(py), Z); n.eulerAngles.z = -angle * .pi/180
    carte.addChildNode(n)
    let anneau = SCNTube(innerRadius: r * 1.04, outerRadius: r * 1.16, height: 0.06); anneau.radialSegmentCount = 96
    _ = pose(anneau, alu, 0, 0, 0.03, face: true, dans: n)
    let c = SCNCone(topRadius: r * haut, bottomRadius: r, height: h); c.radialSegmentCount = 96
    _ = pose(c, caoutchouc, 0, 0, h/2 + 0.03, face: true, dans: n)
    _ = pose(cylindre(r * haut, 0.12, biseau: 0.05), caoutchouc, 0, 0, h + 0.05, dans: n)
    _ = pose(SCNBox(width: 0.12, height: r * haut, length: 0.06, chamferRadius: 0.025), creme, 0, r * haut / 2, h + 0.11, dans: n)
    let pente = atan(r * (1 - haut) / h), lg = h / cos(pente)
    let flanc = pose(SCNBox(width: 0.12, height: 0.07, length: lg, chamferRadius: 0.025), creme, 0, r * (1 + haut) / 2 + 0.015, h/2 + 0.05, dans: n)
    flanc.eulerAngles.x = CGFloat(pente)
}
for (f, a) in [(0.612, -38.0), (0.694, 22), (0.776, -70), (0.858, -70), (0.938, 30)] { molette(f, 57, 21, a) }
for (f, a) in [(0.612, 12.0), (0.694, -28)] { molette(f, 125, 19, a) }
for f in [0.845, 0.912] {
    let t = SCNTube(innerRadius: 8 * u, outerRadius: 16 * u, height: 0.24); t.radialSegmentCount = 96
    _ = pose(t, chrome, X(f), Y(124), Z + 0.12, face: true)
    _ = pose(cylindre(8.2 * u, 0.02), noir, X(f), Y(124), Z + 0.03, face: true)
}
for (dx, dy) in [(22.0, 0.0), (0, 21), (22, 21)] { _ = pose(cylindre(3.4 * u, 0.06), noir, X(0.752) + dx*u, Y(124) - dy*u, Z + 0.03, face: true) }
let bleu = NSColor(srgbRed: 0.10, green: 0.36, blue: 1, alpha: 1)
let voyant = SCNMaterial(); voyant.lightingModel = .constant; voyant.diffuse.contents = NSColor.black
voyant.emission.contents = NSColor(srgbRed: 0.35, green: 0.62, blue: 1, alpha: 1); voyant.emission.intensity = 2
let led = pose(SCNSphere(radius: 5.2 * u), voyant, X(0.752), Y(124), Z + 0.05); led.castsShadow = false
func ponctuelle(_ x: Double, _ y: Double, _ z: Double, _ i: Double, _ fin: Double) {
    let l = SCNLight(); l.type = .omni; l.color = bleu; l.intensity = i
    l.attenuationStartDistance = 0; l.attenuationEndDistance = fin; l.attenuationFalloffExponent = 2
    let n = SCNNode(); n.light = l; n.position = SCNVector3(x, y, z); carte.addChildNode(n)
}
ponctuelle(X(0.752), Y(124), Z + 0.55, 9, 3)

// Fiche et câble de guitare dans l'entrée 1
let sol = -HP/2 - 0.45
_ = pose(cylindre(0.5, 2.6, biseau: 0.05), chrome, X(0.082), Y(80), Z + 1.35)
for i in 0..<7 { _ = pose(cylindre(i % 2 == 0 ? 0.56 : 0.51, 0.1, biseau: 0.02), chrome, X(0.082), Y(80), Z + 2.7 + Double(i) * 0.1) }
_ = pose(cylindre(0.46, 0.8, biseau: 0.1), chrome, X(0.082), Y(80), Z + 3.7)
func tresse() -> NSImage {
    let i = NSImage(size: NSSize(width: 512, height: 512)); i.lockFocus()
    gris(0.03).setFill(); NSRect(x: 0, y: 0, width: 512, height: 512).fill()
    NSColor(srgbRed: 0.88, green: 0.62, blue: 0.16, alpha: 1).setFill()
    let n = 8, c = 512.0 / Double(n)
    for a in 0..<n { for b in 0..<n where (a + b) % 2 == 0 {
        let x = Double(a) * c, y = Double(b) * c, d = NSBezierPath()
        d.move(to: NSPoint(x: x + c * 0.5, y: y + c * 0.08)); d.line(to: NSPoint(x: x + c * 0.86, y: y + c * 0.5))
        d.line(to: NSPoint(x: x + c * 0.5, y: y + c * 0.92)); d.line(to: NSPoint(x: x + c * 0.14, y: y + c * 0.5)); d.close(); d.fill()
    } }
    i.unlockFocus(); return i
}
let gaine = matiere(tresse(), rugueux: 0.6)
gaine.diffuse.wrapS = .repeat; gaine.diffuse.wrapT = .repeat; gaine.diffuse.mipFilter = .linear; gaine.diffuse.maxAnisotropy = 16
func tube(_ pts: [SIMD3<Double>], _ r: Double, _ m: SCNMaterial) {
    var c: [SIMD3<Double>] = []
    for i in 1..<(pts.count - 2) {                     // Catmull-Rom
        for k in 0..<24 {
            let t = Double(k) / 24, a = pts[i-1], b = pts[i], d = pts[i+1], e = pts[i+2]
            var q: SIMD3<Double> = 2 * b
            q += (d - a) * t
            let k2: SIMD3<Double> = 2 * a - 5 * b + 4 * d - e, k3: SIMD3<Double> = 3 * b - a - 3 * d + e
            q += k2 * (t * t); q += k3 * (t * t * t)
            c.append(q * 0.5)
        }
    }
    var v: [SCNVector3] = [], n: [SCNVector3] = [], uv: [CGPoint] = [], idx: [Int32] = [], long = 0.0; let S = 33
    var ref = SIMD3<Double>(0, 1, 0.01)
    for i in c.indices {
        let t = simd_normalize(c[min(i+1, c.count-1)] - c[max(i-1, 0)])
        ref = simd_normalize(ref - simd_dot(ref, t) * t); let w = simd_cross(t, ref)
        if i > 0 { long += simd_length(c[i] - c[i-1]) }
        for s in 0..<S {
            let a = 2 * Double.pi * Double(s) / Double(S - 1), d: SIMD3<Double> = cos(a) * ref + sin(a) * w, p = c[i] + r * d
            uv.append(CGPoint(x: Double(s) / Double(S - 1), y: long / (2 * .pi * r)))
            v.append(SCNVector3(p.x, p.y, p.z)); n.append(SCNVector3(d.x, d.y, d.z))
            if i + 1 < c.count && s + 1 < S {
                let q = Int32(i*S + s), q2 = Int32(i*S + s + 1), S3 = Int32(S)
                idx += [q, q2, q + S3, q2, q2 + S3, q + S3]
            }
        }
    }
    let g = SCNGeometry(sources: [SCNGeometrySource(vertices: v), SCNGeometrySource(normals: n), SCNGeometrySource(textureCoordinates: uv)], elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    m.isDoubleSided = true
    _ = pose(g, m, 0, 0, 0)
}
let gx = X(0.082), gy = Y(80), cs = sol + 0.36
let chemin: [SIMD3<Double>] = [[gx, gy, Z + 2], [gx, gy, Z + 3.9], [gx, gy - 0.1, Z + 5.4], [gx + 0.1, gy - 0.9, Z + 7.2], [gx + 0.5, cs + 0.4, Z + 9], [gx + 1.4, cs, Z + 11],
    [gx + 3.2, cs, Z + 14], [gx + 6, cs, Z + 18], [gx + 9, cs, Z + 24], [gx + 12, cs, Z + 32]]
tube(Array(chemin[0...4]), 0.42, caoutchouc)
tube(chemin, 0.36, gaine)

// Table
let table = matiere(NSColor(srgbRed: reg("TR", 0.93), green: reg("TG", 0.66), blue: reg("TB", 0.20), alpha: 1), rugueux: 0.75)
let plan = SCNPlane(width: 400, height: 400); let t = pose(plan, table, 0, sol, 0, dans: scene.rootNode); t.eulerAngles.x = -.pi/2

// Lumières : grande boîte douce au-dessus, reflets par l'environnement
func environnement() -> NSImage {
    let t = NSSize(width: 1024, height: 512), i = NSImage(size: t); i.lockFocus()
    NSGradient(colors: [gris(0.02), gris(0.05), gris(0.16)])!.draw(in: NSRect(origin: .zero, size: t), angle: 90)
    func boite(_ x: Double, _ y: Double, _ l: Double, _ h: Double, _ v: Double) {
        let o = NSShadow(); o.shadowBlurRadius = 34; o.shadowColor = NSColor(white: v, alpha: 1); o.set()
        NSColor(srgbRed: v, green: v * 0.985, blue: v * 0.95, alpha: 1).setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: l, height: h), xRadius: 14, yRadius: 14).fill()
    }
    boite(90, 330, 330, 90, 1); boite(610, 300, 150, 150, 0.8); boite(860, 250, 60, 190, 0.7)
    i.unlockFocus(); return i
}
scene.lightingEnvironment.contents = environnement(); scene.lightingEnvironment.intensity = reg("CIEL", 1.3)
func dir(_ i: Double, _ de: SCNVector3, ombre: Bool) {
    let l = SCNLight(); l.type = .directional; l.intensity = i; l.color = NSColor(srgbRed: 1, green: 0.97, blue: 0.92, alpha: 1)
    if ombre {
        l.castsShadow = true; l.shadowMode = .deferred; l.shadowMapSize = CGSize(width: 4096, height: 4096)
        l.shadowSampleCount = 64; l.shadowRadius = 14; l.shadowColor = NSColor(white: 0, alpha: 0.85)
        l.orthographicScale = 44; l.zNear = 1; l.zFar = 200; l.automaticallyAdjustsShadowProjection = false; l.shadowBias = 0.6
    }
    let n = SCNNode(); n.light = l; n.position = de; n.look(at: SCNVector3(0, 0, -4)); scene.rootNode.addChildNode(n)
}
dir(reg("SOLEIL", 850), SCNVector3(-26, 40, 14), ombre: true)
dir(reg("FACE", 650), SCNVector3(12, 12, 40), ombre: false)

// Caméra
let cam = SCNCamera(); cam.fieldOfView = 21; cam.projectionDirection = .vertical; cam.zFar = 400
cam.wantsHDR = true; cam.wantsExposureAdaptation = false; cam.exposureOffset = reg("EXPO", 0)
cam.bloomIntensity = 0.7; cam.bloomThreshold = 1.0; cam.bloomBlurRadius = 22
cam.screenSpaceAmbientOcclusionIntensity = 0.8; cam.screenSpaceAmbientOcclusionRadius = 1.2
let oeil = SCNNode(); oeil.camera = cam
let az = reg("AZ", 27) * .pi/180, el = reg("EL", 38) * .pi/180, dist = reg("DIST", 79)
let vise = SIMD3<Double>(reg("VX", -9.5), reg("VY", -1.5), reg("VZ", -2))
oeil.position = SCNVector3(vise.x + dist*cos(el)*sin(az), vise.y + dist*sin(el), vise.z + dist*cos(el)*cos(az))
scene.rootNode.addChildNode(oeil); oeil.look(at: SCNVector3(vise.x, vise.y, vise.z))

// Rendu suréchantillonné, puis texte
let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
r.scene = scene; r.pointOfView = oeil
let brut = r.snapshot(atTime: 0, with: CGSize(width: L * ECH * 2, height: H * ECH * 2), antialiasingMode: .multisampling4X)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(L * ECH), pixelsHigh: Int(H * ECH), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: L, height: H)
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!; ctx.imageInterpolation = .high; NSGraphicsContext.current = ctx
brut.draw(in: NSRect(x: -12, y: -6, width: L + 24, height: H + 12))      // rogne le liseré du rendu
NSGradient(colors: [NSColor(srgbRed: 0.55, green: 0.24, blue: 0, alpha: 0.16), NSColor(srgbRed: 0.55, green: 0.24, blue: 0, alpha: 0)])!
    .draw(in: NSRect(x: 0, y: 0, width: L, height: 170), angle: 90)
func ecrire(_ s: String, _ police: String, _ c: Double, _ y: Double, _ col: NSColor, serre: Double = 0) {
    NSAttributedString(string: s, attributes: [.font: NSFont(name: police, size: c)!, .foregroundColor: col, .kern: serre]).draw(at: NSPoint(x: 68, y: y))
}
let encre = NSColor(srgbRed: 0.09, green: 0.085, blue: 0.075, alpha: 1)
ecrire("Fast Track", "DINAlternate-Bold", 82, 262, encre, serre: -1)
ecrire("Ultra", "DINAlternate-Bold", 82, 182, encre, serre: -1)
ecrire("Le pilote qui la fait revivre", "HelveticaNeue", 25, 132, encre)
ecrire("sur les Mac actuels.", "HelveticaNeue", 25, 100, encre)
NSGraphicsContext.restoreGraphicsState()
let sortie = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "banniere.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: sortie))
