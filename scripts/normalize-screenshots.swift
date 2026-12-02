import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Pad screenshots to a shared canvas without scaling or cropping their pixels.
// Run from the repository root: swift scripts/normalize-screenshots.swift
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let directory = root.appendingPathComponent("docs/screenshots")
let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension.lowercased() == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !files.isEmpty else { fatalError("No PNG screenshots found") }

let images: [(url: URL, image: CGImage)] = try files.map { url in
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw NSError(domain: "ScreenshotNormalization", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Cannot read \(url.lastPathComponent)"])
    }
    return (url, image)
}
let width = images.map { $0.image.width }.max()!
let height = images.map { $0.image.height }.max()!
let backup = root.appendingPathComponent(".build/screenshot-originals/\(UUID().uuidString)")
try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)

// Back up every input before replacing any file.
for item in images {
    try FileManager.default.copyItem(at: item.url, to: backup.appendingPathComponent(item.url.lastPathComponent))
}

for item in images {
    let colorSpace = item.image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("Cannot create screenshot canvas; originals are in \(backup.path)")
    }
    context.interpolationQuality = .none
    context.setBlendMode(.copy)
    let x = (width - item.image.width) / 2
    let y = height - item.image.height
    context.draw(item.image, in: CGRect(x: x, y: y, width: item.image.width, height: item.image.height))
    guard let output = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(item.url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Cannot prepare output; originals are in \(backup.path)")
    }
    CGImageDestinationAddImage(destination, output, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Cannot write screenshot; originals are in \(backup.path)")
    }
    print("\(item.url.lastPathComponent): \(width) × \(height)")
}
print("Originals: \(backup.path)")
