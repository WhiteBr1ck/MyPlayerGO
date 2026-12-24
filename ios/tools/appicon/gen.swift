// The app icon out of the brand's own pictures (assets/brand/logo-*.png):
//   xcrun swift ios/tools/appicon/gen.swift   (from the repository's root)
// iOS cuts the corners itself and wants the square filled: the plate is a
// little larger than the square, and behind its round corners lies its own edge.
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

let out = URL(filePath: "ios/App/Resources/Assets.xcassets/AppIcon.appiconset")
let side = 1024.0, square = CGRect(x: 0, y: 0, width: side, height: side)
let context = CIContext(), rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func icon(_ name: String) -> CIImage {
    let logo = CIImage(contentsOf: URL(filePath: "assets/brand/\(name).png"))!
    func scaled(_ k: Double) -> CIImage {
        logo.transformed(by: CGAffineTransform(translationX: side / 2, y: side / 2).scaledBy(x: k, y: k).translatedBy(x: -side / 2, y: -side / 2))
    }
    return scaled(1.035).composited(over: scaled(1.3).clampedToExtent().applyingGaussianBlur(sigma: 14)).composited(over: scaled(1.6)).cropped(to: square)
}

func write(_ image: CIImage, _ file: String) throws {
    try context.writePNGRepresentation(of: image, to: out.appending(path: file), format: .RGBX8, colorSpace: rgb)
}

let dark = icon("logo-dark")
try write(icon("logo-light"), "light.png")
try write(dark, "dark.png")
let grey = CIFilter.photoEffectMono(); grey.inputImage = dark
try write(grey.outputImage!.cropped(to: square), "tinted.png")
let look = { (v: String) in "[{\"appearance\":\"luminosity\",\"value\":\"\(v)\"}]" }
try """
{"images":[
{"filename":"light.png","idiom":"universal","platform":"ios","size":"1024x1024"},
{"appearances":\(look("dark")),"filename":"dark.png","idiom":"universal","platform":"ios","size":"1024x1024"},
{"appearances":\(look("tinted")),"filename":"tinted.png","idiom":"universal","platform":"ios","size":"1024x1024"}
],"info":{"author":"xcode","version":1}}
""".write(to: out.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
