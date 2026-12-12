import Foundation
#if os(macOS)
import ObjectiveC
#endif

// Real SF Symbols on a Mac, without anything to install: macOS draws every symbol by name, and the image it
// makes (NSImage(systemSymbolName:)) can draw itself as shapes. The artwork is the same as on iOS of the same
// year. Nothing is stored or copied into this project: the outlines are asked for while rendering.
//
// The glyph is drawn into a PDF in memory, whose content is its fills in order: a fill with opacity 1 adds to
// the outline, one with opacity 0 cuts out of it (the cross in xmark.circle.fill, the gap along a slash).
//
// Used when Apple's fonts are (so not with --open-fonts). A symbol macOS does not know, and every symbol if a
// macOS release changes these accessors, falls back to the other sources in SymbolLibrary.
//
// AppKit is loaded by path, at the first symbol drawn: this package has an AppKit module of its own, so it
// cannot be imported, and renders without symbols should not pay for loading it.
@MainActor
final class SystemSymbols {
    static let shared = SystemSymbols()

    struct Outline {
        /// The shapes in drawing order, in points with y down, positioned in `size`.
        var layers: [SymbolGlyph.Layer]
        /// The outline's box in `size`.
        var ink: CGRect
        /// The symbol image's unrounded size.
        var size: CGSize

        func layers(dx: CGFloat, dy: CGFloat) -> [SymbolGlyph.Layer] {
            layers.map { var layer = $0; layer.path = layer.path.offsetBy(dx: dx, dy: dy); return layer }
        }
    }

    /// True on a Mac that draws with Apple's fonts.
    var isAvailable: Bool {
        #if os(macOS)
        let fonts = FontLibrary.shared
        return (fonts.fontFile(named: "SFNS.ttf") ?? fonts.fontFile(named: "SF-Pro.ttf")) != nil && appKit != nil
        #else
        return false
        #endif
    }

    /// A symbol as an image. `frame` is the size iOS gives the image when it has been measured (SymbolFrames);
    /// without one the image has its own size. `imageBounds` false sizes it to its outline (tvOS).
    func glyph(named name: String, weight: CGFloat, pointSize: CGFloat, scale: Image.Scale, frame: CGSize?, imageBounds: Bool) -> SymbolGlyph? {
        guard let outline = outline(named: name, weight: weight, pointSize: pointSize, scale: scale) else { return nil }
        let ink = outline.ink
        if !imageBounds {
            return SymbolGlyph(size: ink.size, viewBox: ink.size, layers: outline.layers(dx: -ink.minX, dy: -ink.minY))
        }
        let size = frame ?? CGSize(width: (outline.size.width * 3).rounded() / 3, height: (outline.size.height * 3).rounded() / 3)
        let dx = (size.width - outline.size.width) / 2, dy = (size.height - outline.size.height) / 2
        var glyph = SymbolGlyph(size: size, viewBox: size, layers: outline.layers(dx: dx, dy: dy))
        glyph.inkInsets = (max(0, ink.minY + dy), max(0, ink.minX + dx),
                           max(0, size.height - ink.maxY - dy), max(0, size.width - ink.maxX - dx))
        return glyph
    }

    #if os(macOS)
    private struct Key: Hashable { var name: String; var weight: CGFloat; var pointSize: CGFloat; var scale: Int }
    private var cache: [Key: Outline?] = [:]

    private func outline(named name: String, weight: CGFloat, pointSize: CGFloat, scale: Image.Scale) -> Outline? {
        let key = Key(name: name, weight: weight, pointSize: pointSize, scale: scale == .small ? 1 : scale == .large ? 3 : 2)
        if let known = cache[key] { return known }
        let made = autoreleasepool { appKit?.outline(named: name, weight: SystemSymbols.appKitWeight(weight), pointSize: pointSize, scale: key.scale) }
        cache[key] = .some(made)
        return made
    }

    /// NSFont.Weight's values for the font weights 100 to 900, linear in between.
    private static func appKitWeight(_ weight: CGFloat) -> CGFloat {
        let table: [(CGFloat, CGFloat)] = [(100, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4), (800, 0.56), (900, 0.62)]
        guard let hi = table.firstIndex(where: { $0.0 >= weight }) else { return 0.62 }
        guard hi > 0 else { return -0.8 }
        let (a, b) = (table[hi - 1], table[hi])
        return a.1 + (b.1 - a.1) * (weight - a.0) / (b.0 - a.0)
    }

    private lazy var appKit: AppKitBridge? = AppKitBridge()

    /// The few AppKit messages and Core Graphics calls needed, without importing either.
    @MainActor private struct AppKitBridge {
        typealias Configuration = @convention(c) (AnyClass, ObjectiveC.Selector, CGFloat, CGFloat, Int) -> Unmanaged<AnyObject>?
        typealias MakeConsumer = @convention(c) (NSMutableData) -> UnsafeMutableRawPointer?
        typealias MakeContext = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CGRect>, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
        typealias BeginPage = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?) -> Void
        typealias Use = @convention(c) (UnsafeMutableRawPointer) -> Void

        let image: NSObject.Type
        let configurationClass: AnyClass
        let configure: Configuration
        let makeConsumer: MakeConsumer
        let makeContext: MakeContext
        let beginPage: BeginPage
        let endPage: Use, close: Use, release: Use

        init?() {
            let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
            guard dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY) != nil,
                  let send = dlsym(everywhere, "objc_msgSend"),
                  let consumer = dlsym(everywhere, "CGDataConsumerCreateWithCFData"),
                  let context = dlsym(everywhere, "CGPDFContextCreate"),
                  let begin = dlsym(everywhere, "CGPDFContextBeginPage"),
                  let end = dlsym(everywhere, "CGPDFContextEndPage"),
                  let close = dlsym(everywhere, "CGPDFContextClose"),
                  let release = dlsym(everywhere, "CFRelease"),
                  let image = NSClassFromString("NSImage") as? NSObject.Type,
                  let configuration = NSClassFromString("NSImageSymbolConfiguration"),
                  let rep = NSClassFromString("NSSymbolImageRep"),
                  rep.instancesRespond(to: NSSelectorFromString("vectorGlyph")) else { return nil }
            self.image = image
            self.configurationClass = configuration
            self.configure = unsafeBitCast(send, to: Configuration.self)
            self.makeConsumer = unsafeBitCast(consumer, to: MakeConsumer.self)
            self.makeContext = unsafeBitCast(context, to: MakeContext.self)
            self.beginPage = unsafeBitCast(begin, to: BeginPage.self)
            self.endPage = unsafeBitCast(end, to: Use.self)
            self.close = unsafeBitCast(close, to: Use.self)
            self.release = unsafeBitCast(release, to: Use.self)
        }

        func outline(named name: String, weight: CGFloat, pointSize: CGFloat, scale: Int) -> Outline? {
            guard let plain = image.perform(NSSelectorFromString("imageWithSystemSymbolName:accessibilityDescription:"), with: name, with: nil)?
                    .takeUnretainedValue() as? NSObject,
                  let configuration = configure(configurationClass, NSSelectorFromString("configurationWithPointSize:weight:scale:"), pointSize, weight, scale)?
                    .takeUnretainedValue(),
                  let configured = plain.perform(NSSelectorFromString("imageWithSymbolConfiguration:"), with: configuration)?.takeUnretainedValue() as? NSObject,
                  let rep = (configured.value(forKey: "representations") as? [NSObject])?.first,
                  rep.responds(to: NSSelectorFromString("vectorGlyph")),
                  let glyph = rep.perform(NSSelectorFromString("vectorGlyph"))?.takeUnretainedValue() as? NSObject,
                  ["alignmentRectUnrounded", "contentBoundsUnrounded", "scale", "drawInContext:"].allSatisfy({ glyph.responds(to: NSSelectorFromString($0)) }),
                  let ink = (glyph.value(forKey: "alignmentRectUnrounded") as? NSValue)?.rectValue,
                  let content = (glyph.value(forKey: "contentBoundsUnrounded") as? NSValue)?.rectValue,
                  let pixels = (glyph.value(forKey: "scale") as? NSNumber)?.doubleValue, pixels > 0,
                  let document = pdf(of: glyph), let drawn = SystemSymbols.layers(inPDF: document) else { return nil }
            // The glyph draws in pixels, y up, with the bottom left of its alignment rectangle at the origin.
            let place = CGAffineTransform(a: 1 / pixels, b: 0, c: 0, d: -1 / pixels, tx: ink.minX, ty: ink.maxY)
            return Outline(layers: drawn.map { var layer = $0; layer.path = layer.path.applying(place); return layer }, ink: ink, size: content.size)
        }

        private func pdf(of glyph: NSObject) -> Data? {
            let data = NSMutableData()
            var page = CGRect(x: 0, y: 0, width: 4096, height: 4096)
            guard let consumer = makeConsumer(data) else { return nil }
            defer { release(consumer) }
            guard let context = makeContext(consumer, &page, nil) else { return nil }
            defer { release(context) }
            beginPage(context, nil)
            _ = glyph.perform(NSSelectorFromString("drawInContext:"), with: Unmanaged<AnyObject>.fromOpaque(context).takeUnretainedValue())
            endPage(context)
            close(context)
            return data as Data
        }
    }

    /// The fills of a one-page PDF, or nil when it holds anything else.
    nonisolated static func layers(inPDF data: Data) -> [SymbolGlyph.Layer]? {
        guard let text = String(data: data, encoding: .isoLatin1),
              let streamStart = data.range(of: Data("stream\n".utf8))?.upperBound,
              let streamEnd = data.range(of: Data("endstream".utf8), in: streamStart..<data.endIndex)?.lowerBound,
              streamEnd - streamStart > 2,
              // Foundation's zlib is raw deflate: without the two header bytes.
              let content = try? (data.subdata(in: (streamStart + 2)..<streamEnd) as NSData).decompressed(using: .zlib) as Data,
              let program = String(data: content, encoding: .isoLatin1) else { return nil }

        /// True when the named graphics state has opacity 0.
        func cuts(_ state: Substring) -> Bool? {
            guard let reference = text.range(of: "/\(state) [0-9]+ 0 R", options: .regularExpression) else { return nil }
            let number = text[reference].split(separator: " ")[1]
            guard let object = text.range(of: "\n\(number) 0 obj\n"),
                  let end = text.range(of: "endobj", range: object.upperBound..<text.endIndex),
                  let alpha = text.range(of: "/ca [0-9.]+", options: .regularExpression, range: object.upperBound..<end.lowerBound) else { return nil }
            return Double(text[alpha].dropFirst(4)) == 0
        }

        var result: [SymbolGlyph.Layer] = [], current = Path(), cutting = false
        var last = CGPoint.zero
        var numbers: [CGFloat] = []
        var name: Substring = ""
        for token in program.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            if let value = Double(token) { numbers.append(CGFloat(value)); continue }
            if token.hasPrefix("/") { name = token.dropFirst(); continue }
            func point(_ i: Int) -> CGPoint { CGPoint(x: numbers[i], y: numbers[i + 1]) }
            switch (token, numbers.count) {
            case ("m", 2): last = point(0); current.move(to: last)
            case ("l", 2): last = point(0); current.addLine(to: last)
            case ("c", 6): last = point(4); current.addCurve(to: last, control1: point(0), control2: point(2))
            case ("v", 4): let from = last; last = point(2); current.addCurve(to: last, control1: from, control2: point(0))
            case ("y", 4): last = point(2); current.addCurve(to: last, control1: point(0), control2: last)
            case ("re", 4): current.addRect(CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
            case ("h", 0): current.closeSubpath()
            case ("f", 0), ("f*", 0):
                result.append(.init(path: current, stroke: nil, evenOdd: token == "f*", cutsOut: cutting))
                current = Path()
            case ("gs", 0):
                guard let cut = cuts(name) else { return nil }
                cutting = cut
            case ("q", 0), ("Q", 0), ("cs", 0), ("sc", _): break
            default: return nil
            }
            numbers.removeAll(keepingCapacity: true)
        }
        return result.isEmpty ? nil : result
    }
    #else
    private func outline(named name: String, weight: CGFloat, pointSize: CGFloat, scale: Image.Scale) -> Outline? { nil }
    #endif
}
