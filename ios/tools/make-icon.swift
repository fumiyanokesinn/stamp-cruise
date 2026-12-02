#!/usr/bin/env swift
// アプリのアイコンを、今ある絵（宇宙の背景・アクアリス星・ハミー）を重ねて作る。新しい絵も外部のサービスも使わない。
// usage: swift ios/tools/make-icon.swift   （リポジトリのどこからでもよい）
// 出力: ios/StampCruise/Assets.xcassets/AppIcon.appiconset/AppIcon.png（1024×1024、透明なし）
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let catalog = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("StampCruise/Assets.xcassets")

func art(_ name: String) -> CGImage {
    let url = catalog.appendingPathComponent("\(name).imageset/\(name).png")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("絵が読めない: \(url.path)") }
    return image
}

let side = 1024.0
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
context.interpolationQuality = .high

/// 左上を原点にした場所（x・y は中心）に、幅 width で描く
func draw(_ image: CGImage, x: Double, y: Double, width: Double) {
    let height = width * Double(image.height) / Double(image.width)
    context.draw(image, in: CGRect(x: x - width / 2, y: side - y - height / 2, width: width, height: height))
}

// 宇宙の背景
draw(art("background-space"), x: 512, y: 620, width: 1080)
// アクアリス星（まわりを青く光らせる）
let sea = CGColor(colorSpace: space, components: [0.36, 0.85, 0.96, 0.9])!
context.setShadow(offset: .zero, blur: 90, color: sea)
draw(art("planet-aquaris"), x: 512, y: 470, width: 1200)
// ハミー
let shade = CGColor(colorSpace: space, components: [0.027, 0.06, 0.16, 0.75])!
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: shade)
draw(art("hammy-cheer"), x: 512, y: 800, width: 800)

let url = catalog.appendingPathComponent("AppIcon.appiconset/AppIcon.png")
guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
else { fatalError("作れない") }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("書けない: \(url.path)") }
print(url.path)
