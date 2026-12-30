import SwiftUI
import CoreGraphics
import ImageIO

/// Optional owner-supplied single static pose, bundled locally with the extension.
/// No app-group or health/account access. Public build uses original pixel fallback.
struct StaticWidgetPet: View {
    private static let localPose:CGImage? = {
        guard let u=Bundle.main.url(forResource:"PrivateWidgetMascot",withExtension:"png"),
              let size=(try? u.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              (1...1_000_000).contains(size),
              let src=CGImageSourceCreateWithURL(u as CFURL,nil),
              CGImageSourceGetCount(src)==1,
              let info=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,
              let h=info[kCGImagePropertyPixelHeight] as? Int,
              (1...512).contains(w),(1...512).contains(h) else{return nil}
        return CGImageSourceCreateImageAtIndex(src,0,nil)
    }()
    private static let glyph=[
        "................","...##########...","..#..........#..","..#.########.#..",
        "..#.#......#.#..","..#.#.#..#.#.#..","..#.#.#..#.#.#..","..#.#......#.#..",
        "..#.#..##..#.#..","..#.########.#..","..#..........#..","..#....####..#..",
        "..############..",".....##..##.....","....###..###....","................"
    ]
    var body:some View {
        Group {
            if let pose=Self.localPose {
                Image(decorative:pose,scale:1).resizable().interpolation(.none).scaledToFit()
            } else {
                Canvas {ctx,size in
                    let cell=min(size.width,size.height)/16
                    let x0=(size.width-16*cell)/2, y0=(size.height-16*cell)/2
                    for (y,row) in Self.glyph.enumerated() {
                        for (x,pixel) in row.enumerated() where pixel=="#" {
                            ctx.fill(Path(CGRect(x:x0+CGFloat(x)*cell,y:y0+CGFloat(y)*cell,width:cell,height:cell)),with:.color(.white))
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
