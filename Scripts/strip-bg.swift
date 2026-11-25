// strip-bg.swift — remove a uniform image background, keep everything else.
// Flood-fills from the image borders inward, so interior details that happen
// to match the background color are never touched. If the four corners
// disagree (gradient/photo background) the pixels are left as-is.
// Usage: swift strip-bg.swift <in.png> <out.png> [tolerance=32]

import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write("usage: strip-bg.swift <in> <out> [tolerance]\n".data(using: .utf8)!)
    exit(2)
}
let tol: Int = args.count > 3 ? Int(args[3]) ?? 32 : 32

guard let image = NSImage(contentsOfFile: args[1]),
      let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let cg = rep.cgImage else {
    FileHandle.standardError.write("cannot read \(args[1])\n".data(using: .utf8)!)
    exit(1)
}

let w = cg.width
let h = cg.height
guard let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
guard let base = ctx.data else { exit(1) }
let px = base.bindMemory(to: UInt8.self, capacity: w * h * 4)

func rgba(_ i: Int) -> (Int, Int, Int, Int) {
    let o = i * 4
    return (Int(px[o]), Int(px[o + 1]), Int(px[o + 2]), Int(px[o + 3]))
}

// Background color = average of the four corners.
let corners = [rgba(0), rgba(w - 1), rgba((h - 1) * w), rgba((h - 1) * w + w - 1)]
let rs = corners.map { $0.0 }, gs = corners.map { $0.1 }, bs = corners.map { $0.2 }, as_ = corners.map { $0.3 }
let spread = max(rs.max()! - rs.min()!, gs.max()! - gs.min()!, bs.max()! - bs.min()!)
let bg = (rs.reduce(0, +) / 4, gs.reduce(0, +) / 4, bs.reduce(0, +) / 4)
let opaqueCorners = as_.min()! > 200

func matches(_ i: Int) -> Bool {
    let o = i * 4
    return max(abs(Int(px[o]) - bg.0),
           max(abs(Int(px[o + 1]) - bg.1),
               abs(Int(px[o + 2]) - bg.2))) <= tol
}

var stripped = 0
if opaqueCorners && spread <= 24 {
    var visited = [Bool](repeating: false, count: w * h)
    var queue: [Int] = []
    var head = 0

    func seed(_ i: Int) {
        guard !visited[i], matches(i) else { return }
        visited[i] = true
        queue.append(i)
    }
    for x in 0..<w { seed(x); seed((h - 1) * w + x) }
    for y in 0..<h { seed(y * w); seed(y * w + w - 1) }

    while head < queue.count {
        let i = queue[head]; head += 1
        let o = i * 4
        px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0
        stripped += 1
        let x = i % w, y = i / w
        if x > 0 { seed(i - 1) }
        if x < w - 1 { seed(i + 1) }
        if y > 0 { seed(i - w) }
        if y < h - 1 { seed(i + w) }
    }
}

// Crop to the glyph's alpha bounding box (+8px pad) so the icon fills its box.
var minX = w, minY = h, maxX = -1, maxY = -1
for y in 0..<h {
    for x in 0..<w {
        if px[(y * w + x) * 4 + 3] > 8 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}
guard var out = ctx.makeImage() else { exit(1) }
if maxX >= 0 {
    let pad = 8
    let cx0 = max(0, minX - pad), cy0 = max(0, minY - pad)
    let cw = min(w, maxX + 1 + pad) - cx0
    let ch = min(h, maxY + 1 + pad) - cy0
    out = out.cropping(to: CGRect(x: cx0, y: cy0, width: cw, height: ch)) ?? out
}

let outRep = NSBitmapImageRep(cgImage: out)
guard let png = outRep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: args[2]))

if !opaqueCorners {
    print("corners already transparent — nothing stripped")
} else if spread > 24 {
    print("corners disagree (spread \(spread)) — background kept")
} else {
    let pct = Double(stripped) / Double(w * h) * 100
    print(String(format: "removed uniform background — %.1f%% of pixels cleared", pct))
}
