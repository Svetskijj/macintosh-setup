import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let root=URL(fileURLWithPath:CommandLine.arguments.count>1 ? CommandLine.arguments[1]:FileManager.default.currentDirectoryPath,isDirectory:true)
let source=root.appendingPathComponent("Assets/IconSource.png")
let src=CGImageSourceCreateWithURL(source as CFURL,nil)!
let image=CGImageSourceCreateImageAtIndex(src,0,nil)!
precondition(image.width==32 && image.height==32)
let context=CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:1024*4,
    space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(red:0.105,green:0.11,blue:0.115,alpha:1)
context.fill(CGRect(x:0,y:0,width:1024,height:1024))
context.interpolationQuality = .none
// Integer scaling and centered safe padding retain original glyph geometry.
context.draw(image,in:CGRect(x:64,y:64,width:896,height:896))
let result=context.makeImage()!
precondition(result.width==1024 && result.height==1024)
for platform in ["Phone","Watch"] {
    let path=root.appendingPathComponent("\(platform)/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
    let out=CGImageDestinationCreateWithURL(path as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(out,result,nil)
    precondition(CGImageDestinationFinalize(out))
    let check=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(path as CFURL,nil)!,0,nil)!
    precondition(check.width==1024 && check.height==1024)
    precondition(check.alphaInfo == .none || check.alphaInfo == .noneSkipFirst || check.alphaInfo == .noneSkipLast)
}
print("PASS: original glyph 32x32, 28x nearest-neighbor, centered 1024x1024 opaque sRGB PNG both targets")
