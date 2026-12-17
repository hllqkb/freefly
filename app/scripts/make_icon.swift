#!/usr/bin/env swift
// Generate Freefly's macOS AppIcon.icns: a white parachute on blue.
// Usage: swift app/scripts/make_icon.swift [output.icns]
import AppKit
import CoreGraphics
import Foundation

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "app/Resources/AppIcon.icns"

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    CGColor(
        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        components: [
            CGFloat((hex >> 16) & 0xFF) / 255.0,
            CGFloat((hex >> 8) & 0xFF) / 255.0,
            CGFloat(hex & 0xFF) / 255.0,
            alpha,
        ]
    )!
}

func drawIcon(size px: Int) -> NSBitmapImageRep {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    // Flip to top-left origin (y grows downward).
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // Standard macOS Big Sur+ icon inset (~9.7% margin, continuous-feel rounded rect).
    let inset = s * (100.0 / 1024.0)
    let box = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = box.width * 0.225
    let squircle = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle outer elevation shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.032, color: color(0x000000, alpha: 0.32))
    ctx.addPath(squircle)
    ctx.setFillColor(color(0x0E1222))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for background + glow + rim.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Blue sky gradient background (Freefly primary blue).
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(0x57A0FF), color(0x1E6FFF), color(0x0B3FB3)] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: box.midX, y: box.minY),
        end: CGPoint(x: box.midX, y: box.maxY),
        options: []
    )

    // Soft light behind the canopy.
    let glowGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(0xFFFFFF, alpha: 0.28), color(0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    let glowCenter = CGPoint(x: box.midX, y: box.minY + box.height * 0.36)
    ctx.drawRadialGradient(
        glowGrad, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: box.width * 0.5, options: [])

    // Glass inner rim.
    ctx.addPath(squircle)
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.18))
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.strokePath()

    // Parachute on a 28x28 grid: a dome with a scalloped hem, four lines and a small rider.
    let markSize = box.width * 0.74
    let markOrigin = CGPoint(x: box.midX - markSize * 0.5, y: box.midY - markSize * 0.5)
    let k = markSize / 28.0
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: markOrigin.x + x * k, y: markOrigin.y + y * k)
    }
    let hemY: CGFloat = 13.2
    let joints: [CGFloat] = [4, 10.67, 17.33, 24]
    let apexY = hemY - 9.2
    let rider = pt(14, 23.6)

    let canopy = CGMutablePath()
    let dome = CGAffineTransform(translationX: pt(14, hemY).x, y: pt(14, hemY).y).scaledBy(x: 1, y: 0.92)
    canopy.addArc(center: .zero, radius: 10 * k, startAngle: .pi, endAngle: 2 * .pi, clockwise: false, transform: dome)
    for i in stride(from: joints.count - 1, to: 0, by: -1) {
        canopy.addQuadCurve(to: pt(joints[i - 1], hemY), control: pt((joints[i] + joints[i - 1]) / 2, hemY - 2.6))
    }
    canopy.closeSubpath()

    // Suspension lines, drawn first so the canopy covers their tops.
    ctx.saveGState()
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.92))
    ctx.setLineWidth(max(1.0, 0.5 * k))
    ctx.setLineCap(.round)
    for x in joints {
        ctx.move(to: pt(x, hemY))
        ctx.addLine(to: rider)
    }
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.014), blur: s * 0.03, color: color(0x0B2E7A, alpha: 0.45))
    ctx.addPath(canopy)
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    // Panels: the two outer ones tinted, plus seams from the apex.
    ctx.saveGState()
    ctx.addPath(canopy)
    ctx.clip()
    let shade = CGGradient(
        colorsSpace: cs, colors: [color(0xFFFFFF), color(0xDCE9FF)] as CFArray, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(shade, start: pt(14, apexY), end: pt(14, hemY), options: [])
    ctx.setStrokeColor(color(0x1E6FFF, alpha: 0.55))
    ctx.setLineWidth(max(0.75, 0.38 * k))
    for (x, bend) in [(joints[1], CGFloat(10.6)), (joints[2], CGFloat(17.4))] {
        ctx.move(to: pt(14, apexY))
        ctx.addQuadCurve(to: pt(x, hemY - 0.2), control: pt(bend, apexY + 3.4))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // The rider.
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: rider.x - 1.7 * k, y: rider.y - 1.7 * k, width: 3.4 * k, height: 3.4 * k))

    ctx.restoreGState()  // unclip squircle
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Freefall-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: tmpDir)
try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)

// iconset names: icon_<pt>x<pt>.png and the 2x variant with an "@2x" suffix.
let specs: [(String, Int)] = [16, 32, 128, 256, 512].flatMap { pt in
    [1, 2].map { scale in ("icon_\(pt)x\(pt)\(scale == 2 ? "@" + "2x" : "").png", pt * scale) }
}

for (name, px) in specs {
    let rep = drawIcon(size: px)
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: tmpDir.appendingPathComponent(name))
}

let outURL = URL(fileURLWithPath: outPath)
try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outURL.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}

// Keep a 512px preview copy only if FREEFALL_ICON_PREVIEW is set.
if let preview = ProcessInfo.processInfo.environment["FREEFALL_ICON_PREVIEW"], !preview.isEmpty {
    try? fm.removeItem(atPath: preview)
    try fm.copyItem(at: tmpDir.appendingPathComponent("icon_512x512.png"), to: URL(fileURLWithPath: preview))
}

try? fm.removeItem(at: tmpDir)
print("wrote \(outURL.path)")
