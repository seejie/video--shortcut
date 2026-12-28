import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
// macOS icon body: rounded square with margin
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.addPath(path); ctx.clip()
let colors = [CGColor(srgbRed: 0.16, green: 0.20, blue: 0.36, alpha: 1), CGColor(srgbRed: 0.07, green: 0.08, blue: 0.14, alpha: 1)] as CFArray
let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
ctx.restoreGState()
// video frame (player screen)
let screen = CGRect(x: 176, y: 250, width: 672, height: 524)
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.5))
ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.11, alpha: 1))
ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 36, cornerHeight: 36, transform: nil)); ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
// 4x4 grid of thumbnails
let palette: [(CGFloat, CGFloat, CGFloat)] = [(0.95,0.25,0.25),(0.20,0.80,0.30),(0.98,0.85,0.15),(0.20,0.30,0.90),(0.80,0.30,0.85),(0.20,0.85,0.90)]
let gap: CGFloat = 12
let gw = screen.width - 48
let cw = (gw - gap*3) / 4
let ch = cw * 9 / 16 * 1.25
let totalH = ch*4 + gap*3
let top = screen.midY + totalH/2
for r in 0..<4 {
  for c in 0..<4 {
    let x = screen.minX + 24 + CGFloat(c) * (cw + gap)
    let y = top - CGFloat(r+1) * ch - CGFloat(r) * gap
    let cell = CGRect(x: x, y: y, width: cw, height: ch)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: cell, cornerWidth: 8, cornerHeight: 8, transform: nil)); ctx.clip()
    let bands = 4
    for b in 0..<bands {
      let p = palette[(r*4 + c + b) % palette.count]
      ctx.setFillColor(CGColor(srgbRed: p.0, green: p.1, blue: p.2, alpha: 1))
      ctx.fill(CGRect(x: cell.minX + CGFloat(b) * cw / CGFloat(bands), y: cell.minY, width: cw / CGFloat(bands) + 0.5, height: ch))
    }
    // diagonal accent line like a video frame
    ctx.setStrokeColor(CGColor(gray: 0.05, alpha: 0.7)); ctx.setLineWidth(5)
    let k = CGFloat((r*4+c) % 4) / 4
    ctx.move(to: CGPoint(x: cell.minX, y: cell.minY + ch * (0.2 + k*0.5)))
    ctx.addLine(to: CGPoint(x: cell.maxX, y: cell.minY + ch * (0.8 - k*0.5)))
    ctx.strokePath()
    ctx.restoreGState()
  }
}
// play triangle badge bottom-right
let bc = CGPoint(x: 790, y: 236)
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: CGColor(gray: 0, alpha: 0.5))
ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.45, blue: 0.15, alpha: 1))
ctx.fillEllipse(in: CGRect(x: bc.x-92, y: bc.y-92, width: 184, height: 184))
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.setFillColor(CGColor(gray: 1, alpha: 1))
ctx.move(to: CGPoint(x: bc.x-30, y: bc.y-46))
ctx.addLine(to: CGPoint(x: bc.x+50, y: bc.y))
ctx.addLine(to: CGPoint(x: bc.x-30, y: bc.y+46))
ctx.closePath(); ctx.fillPath()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
rep.size = NSSize(width: S, height: S)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
