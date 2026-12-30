import Foundation
import CoreText
import CoreGraphics
let url=URL(fileURLWithPath:CommandLine.arguments[1])
guard let provider=CGDataProvider(url:url as CFURL),let font=CGFont(provider) else{fatalError("CGFont load")}
let ct=CTFontCreateWithGraphicsFont(font,32,nil,nil)
let required="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyzАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя0123456789 !?.,:;'\"+-=_*/\\()[]{}<>@#%$^&|~`—–…«»“”‘’№₽€£¥°©®™§•·×÷→←↑↓✓♥●■▲◆"
let chars=Array(required.utf16)
var glyphs=[CGGlyph](repeating:0,count:chars.count)
guard CTFontGetGlyphsForCharacters(ct,chars,&glyphs,chars.count),glyphs.allSatisfy({$0 != 0}) else{fatalError("missing character")}
var advances=[CGSize](repeating:.zero,count:glyphs.count)
CTFontGetAdvancesForGlyphs(ct,.horizontal,glyphs,&advances,glyphs.count)
guard advances.allSatisfy({abs($0.width-24)<0.001}) else{fatalError("not mono")}
guard CTFontCopyPostScriptName(ct) as String=="GraphitePixelDisplay-Regular" else{fatalError("name")}
guard CTFontGetAscent(ct)>0 && CTFontGetDescent(ct)>0 else{fatalError("metrics")}
print("CoreText PASS: \(glyphs.count) required chars, no missing glyph, advance 24pt @32pt, ascent \(CTFontGetAscent(ct)), descent \(CTFontGetDescent(ct)), PS \(CTFontCopyPostScriptName(ct))")
