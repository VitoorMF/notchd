import AppKit

let size = 1024
let space = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Coordenadas com y para baixo, como na tela.
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
let aqua = rgb(0x35/255, 0xD0/255, 0xC3/255), coral = rgb(1, 0x6A/255, 0x4D/255), sol = rgb(1, 0xD1/255, 0x66/255)
let skin = rgb(0.80, 0.47, 0.36)

// Ladrilho do ícone (o macOS deixa uma margem em volta) com sombra.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
ctx.addPath(shape); ctx.setFillColor(rgb(0.1, 0.12, 0.22)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let base = CGGradient(colorsSpace: space, colors: [rgb(0.10, 0.15, 0.28), rgb(0.24, 0.15, 0.38)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(base, start: tile.origin, end: CGPoint(x: tile.maxX, y: tile.maxY), options: [])
func glow(_ color: CGColor, _ c: CGPoint, _ r: CGFloat, _ alpha: CGFloat) {
    let comps = color.components!
    let g = CGGradient(colorsSpace: space, colors: [rgb(comps[0], comps[1], comps[2], alpha), rgb(comps[0], comps[1], comps[2], 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
}
glow(aqua, CGPoint(x: 210, y: 860), 520, 0.55)
glow(coral, CGPoint(x: 900, y: 560), 480, 0.5)
glow(sol, CGPoint(x: 560, y: 980), 300, 0.22)

// O bichinho, pendurado de cabeça para baixo na borda do notch (desenhado antes dele,
// para os pés ficarem escondidos atrás).
let notch = CGRect(x: 512 - 250, y: tile.minY, width: 500, height: 150)
let u: CGFloat = 30
ctx.saveGState()
ctx.translateBy(x: 590, y: notch.maxY - 6)
ctx.rotate(by: -14 * .pi / 180)
func px(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
    ctx.setFillColor(color); ctx.fill(CGRect(x: x * u, y: y * u, width: w * u, height: h * u))
}
// Origem no meio dos pés; x de -5 a 5.
for leg in [-4.0, -2.0, 1.0, 3.0] { px(leg, 0, 1, 2, skin) }   // pernas
px(-5, 2, 10, 7, skin)                                         // corpo
px(-7, 5, 2, 2, skin); px(5, 5, 2, 2, skin)                    // braços
px(-3, 5, 1, 2, rgb(0.08, 0.08, 0.1)); px(2, 5, 1, 2, rgb(0.08, 0.08, 0.1)) // olhos
ctx.restoreGState()

// O notch: preto, colado no topo, com os cantos de baixo arredondados e as curvas
// côncavas em cima que "derretem" na borda.
let flare: CGFloat = 26, radius: CGFloat = 46
let p = CGMutablePath()
p.move(to: CGPoint(x: notch.minX - flare, y: notch.minY))
p.addQuadCurve(to: CGPoint(x: notch.minX, y: notch.minY + flare), control: CGPoint(x: notch.minX, y: notch.minY))
p.addArc(tangent1End: CGPoint(x: notch.minX, y: notch.maxY), tangent2End: CGPoint(x: notch.minX + radius, y: notch.maxY), radius: radius)
p.addArc(tangent1End: CGPoint(x: notch.maxX, y: notch.maxY), tangent2End: CGPoint(x: notch.maxX, y: notch.maxY - radius), radius: radius)
p.addLine(to: CGPoint(x: notch.maxX, y: notch.minY + flare))
p.addQuadCurve(to: CGPoint(x: notch.maxX + flare, y: notch.minY), control: CGPoint(x: notch.maxX, y: notch.minY))
p.closeSubpath()
ctx.addPath(p); ctx.setFillColor(rgb(0, 0, 0)); ctx.fillPath()

// Dentro do notch, o resumo da ilha fechada: anel de progresso e equalizador.
ctx.setLineWidth(13); ctx.setLineCap(.round)
let ring = CGPoint(x: notch.minX + 78, y: notch.midY + 4)
ctx.setStrokeColor(rgb(1, 1, 1, 0.2)); ctx.addArc(center: ring, radius: 26, startAngle: 0, endAngle: .pi * 2, clockwise: false); ctx.strokePath()
ctx.setStrokeColor(aqua); ctx.addArc(center: ring, radius: 26, startAngle: -.pi / 2, endAngle: .pi * 0.75, clockwise: false); ctx.strokePath()
for (i, h) in [30.0, 54.0, 40.0, 22.0].enumerated() {
    let x = notch.maxX - 118 + CGFloat(i) * 21
    let bar = CGRect(x: x, y: notch.midY + 32 - h, width: 12, height: h)
    ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 6, cornerHeight: 6, transform: nil)); ctx.setFillColor(sol); ctx.fillPath()
}
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
