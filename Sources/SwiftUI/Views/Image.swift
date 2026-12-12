internal import CSkia

// Image: bitmap assets and system symbols.

/// A decoded bitmap (Skia image) with its point size.
package final class Bitmap: @unchecked Sendable {
    package let image: OpaquePointer
    package let pointSize: CGSize
    init?(path: String, scale: CGFloat) {
        guard let data = sk_data_new_from_file(path) else { return nil }
        defer { sk_data_unref(data) }
        guard let image = sk_image_new_from_encoded(data) else { return nil }
        self.image = image
        pointSize = CGSize(width: CGFloat(sk_image_get_width(image)) / scale, height: CGFloat(sk_image_get_height(image)) / scale)
    }
    /// Takes ownership of a Skia image (ImageRenderer output).
    init(image: OpaquePointer, pointSize: CGSize) {
        self.image = image
        self.pointSize = pointSize
    }
    deinit { sk_image_unref(image) }
}

/// Finds named images and colors in the asset directories given to the renderer:
/// `.xcassets` catalogs (imagesets / colorsets) and loose image files.
@MainActor
package final class AssetCatalog {
    package static let shared = AssetCatalog()
    var directories: [String] = [] { didSet { index = nil; bitmaps = [:] } }
    private var index: [String: [String]]?
    private var bitmaps: [String: Bitmap?] = [:]

    /// name -> candidate file paths (imageset members or loose files), built lazily.
    private func buildIndex() -> [String: [String]] {
        var result: [String: [String]] = [:]
        let fm = FileManager.default
        for dir in directories {
            guard let walker = fm.enumerator(atPath: dir) else { continue }
            for case let rel as String in walker {
                let path = dir + "/" + rel
                let ns = rel as NSString
                let ext = ns.pathExtension.lowercased()
                if ext == "imageset" || ext == "colorset" {
                    let name = (ns.lastPathComponent as NSString).deletingPathExtension
                    let files = ((try? fm.contentsOfDirectory(atPath: path)) ?? []).sorted().map { path + "/" + $0 }
                    result[ext == "colorset" ? "color:" + name : name, default: []] += files
                } else if ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(ext), !rel.contains(".imageset/") {
                    var name = (ns.lastPathComponent as NSString).deletingPathExtension
                    for suffix in ["@2x", "@3x"] where name.hasSuffix(suffix) { name.removeLast(3) }
                    result[name, default: []].append(path)
                }
            }
        }
        return result
    }

    package func bitmap(named name: String, scheme: ColorScheme) -> Bitmap? {
        let key = name + (scheme == .dark ? "#dark" : "")
        if let cached = bitmaps[key] { return cached }
        if index == nil { index = buildIndex() }
        let stem = (name as NSString).deletingPathExtension
        let candidates = (index?[name] ?? index?[stem] ?? []).filter {
            ["png", "jpg", "jpeg", "webp", "gif"].contains(($0 as NSString).pathExtension.lowercased())
        }
        // Prefer the highest-resolution variant.
        func scale(_ path: String) -> CGFloat { path.contains("@3x") ? 3 : path.contains("@2x") ? 2 : 1 }
        let best = candidates.max { scale($0) < scale($1) }
        if best == nil, (index?[name] ?? index?[stem] ?? []).contains(where: { ["pdf", "svg"].contains(($0 as NSString).pathExtension.lowercased()) }) {
            Runtime.current?.warn("Image asset \"\(name)\" is a vector image (PDF/SVG), which is not supported yet")
        }
        let bitmap = best.flatMap { Bitmap(path: $0, scale: scale($0)) }
        bitmaps[key] = bitmap
        return bitmap
    }

    package func color(named name: String, scheme: ColorScheme) -> RGBA? {
        if index == nil { index = buildIndex() }
        guard let contents = index?["color:" + name]?.first(where: { $0.hasSuffix("Contents.json") }),
              let data = FileManager.default.contents(atPath: contents),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let colors = json["colors"] as? [[String: Any]] else { return nil }
        func isDark(_ entry: [String: Any]) -> Bool {
            ((entry["appearances"] as? [[String: Any]]) ?? []).contains { ($0["value"] as? String) == "dark" }
        }
        // High-contrast variants are only for "Increase Contrast"; the standard look skips them.
        func isHighContrast(_ entry: [String: Any]) -> Bool {
            ((entry["appearances"] as? [[String: Any]]) ?? []).contains { ($0["appearance"] as? String) == "contrast" }
        }
        let standard = colors.filter { !isHighContrast($0) }
        let candidates = standard.isEmpty ? colors : standard
        let entry = candidates.first { isDark($0) == (scheme == .dark) } ?? candidates.first { !isDark($0) } ?? candidates.first
        guard let color = entry?["color"] as? [String: Any] else { return nil }
        if let reference = color["reference"] as? String {
            Runtime.current?.warn("Color \"\(name)\" refers to the system color \(reference), which asset catalogs are not resolved for; it renders magenta")
            return nil
        }
        guard let components = color["components"] as? [String: Any] else { return nil }
        func component(_ key: String) -> Double {
            guard let raw = components[key] else { return 0 }
            if let n = raw as? NSNumber { return n.doubleValue }
            guard let s = raw as? String else { return 0 }
            if s.hasPrefix("0x") { return Double(UInt8(s.dropFirst(2), radix: 16) ?? 0) / 255 }
            let v = Double(s) ?? 0
            return v > 1 ? v / 255 : v
        }
        let alpha = components["alpha"] == nil ? 1 : component("alpha")
        // Gray color spaces store one "white" component.
        if components["white"] != nil, components["red"] == nil {
            let w = component("white")
            return RGBA(w, w, w, alpha)
        }
        var (r, g, b) = (component("red"), component("green"), component("blue"))
        if (color["color-space"] as? String) == "display-p3" { (r, g, b) = AssetCatalog.displayP3ToSRGB(r, g, b) }
        return RGBA(r, g, b, alpha)
    }

    /// Display P3 to sRGB (both with the sRGB transfer curve): linearize, convert primaries, re-encode, clamp.
    static func displayP3ToSRGB(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func encoded(_ v: Double) -> Double {
            let c = min(max(v, 0), 1)
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        let (lr, lg, lb) = (linear(r), linear(g), linear(b))
        return (encoded(1.2249401 * lr - 0.2249404 * lg + 0.0000001 * lb),
                encoded(-0.0420569 * lr + 1.0420571 * lg - 0.0000002 * lb),
                encoded(-0.0196376 * lr - 0.0786361 * lg + 1.0982735 * lb))
    }
}

public struct Image: Equatable, Sendable {
    public enum ResizingMode: Hashable, Sendable { case tile, stretch }
    public enum TemplateRenderingMode: Hashable, Sendable { case template, original }
    public enum Interpolation: Hashable, Sendable { case none, low, medium, high }
    public enum Scale: Hashable, Sendable { case small, medium, large }
    public enum Orientation: UInt8, Hashable, Sendable { case up, upMirrored, down, downMirrored, left, leftMirrored, right, rightMirrored }

    package enum Source: Equatable, Sendable {
        case named(String)
        case system(String)
        case file(String)
        /// Pixels made while rendering (ImageRenderer).
        case rendered(RenderedImage)
    }
    package var source: Source
    /// `Image(decorative:)`: hidden from assistive technology.
    var isDecorative = false
    /// `Image(_:label:)`: the accessibility label.
    var accessibilityLabelText: String?
    var isResizable = false
    package var renderingMode: TemplateRenderingMode?
    var symbolMode: SymbolRenderingMode?

    public init(_ name: String, bundle: Bundle? = nil) { source = .named(name) }
    public init(_ name: String, bundle: Bundle? = nil, label: Text) { source = .named(name); accessibilityLabelText = label.plainString }
    public init(decorative name: String, bundle: Bundle? = nil) { source = .named(name); isDecorative = true }
    public init(systemName: String) { source = .system(systemName) }
    public init(systemName: String, variableValue: Double?) { source = .system(systemName) }
    public init(_ name: String, variableValue: Double?, bundle: Bundle? = nil) { source = .named(name) }

    public func resizable(capInsets: EdgeInsets = EdgeInsets(), resizingMode: ResizingMode = .stretch) -> Image {
        var copy = self
        copy.isResizable = true
        return copy
    }
    public func renderingMode(_ renderingMode: TemplateRenderingMode?) -> Image {
        var copy = self
        copy.renderingMode = renderingMode
        return copy
    }
    public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> Image {
        var copy = self
        copy.symbolMode = mode
        return copy
    }
    public func interpolation(_ interpolation: Interpolation) -> Image { self }
    public func antialiased(_ isAntialiased: Bool) -> Image { self }
}

public struct SymbolRenderingMode: Hashable, Sendable {
    let raw: Int
    public static let monochrome = SymbolRenderingMode(raw: 0)
    public static let multicolor = SymbolRenderingMode(raw: 1)
    public static let hierarchical = SymbolRenderingMode(raw: 2)
    public static let palette = SymbolRenderingMode(raw: 3)
}

public struct SymbolVariants: Hashable, Sendable {
    var suffixes: [String] = []
    public static let none = SymbolVariants()
    public static let fill = SymbolVariants(suffixes: ["fill"])
    public static let circle = SymbolVariants(suffixes: ["circle"])
    public static let square = SymbolVariants(suffixes: ["square"])
    public static let rectangle = SymbolVariants(suffixes: ["rectangle"])
    public static let slash = SymbolVariants(suffixes: ["slash"])
    public var fill: SymbolVariants { SymbolVariants(suffixes: suffixes + ["fill"]) }
    public var circle: SymbolVariants { SymbolVariants(suffixes: suffixes + ["circle"]) }
    public var square: SymbolVariants { SymbolVariants(suffixes: suffixes + ["square"]) }
    public var rectangle: SymbolVariants { SymbolVariants(suffixes: suffixes + ["rectangle"]) }
    public var slash: SymbolVariants { SymbolVariants(suffixes: suffixes + ["slash"]) }
    public func contains(_ other: SymbolVariants) -> Bool { other.suffixes.allSatisfy(suffixes.contains) }
}

enum ImageScaleKey: EnvironmentKey { static let defaultValue = Image.Scale.medium }
enum SymbolVariantsKey: EnvironmentKey { static let defaultValue = SymbolVariants.none }
enum SymbolRenderingModeKey: EnvironmentKey { static let defaultValue: SymbolRenderingMode? = nil }

extension EnvironmentValues {
    public var imageScale: Image.Scale {
        get { self[ImageScaleKey.self] }
        set { self[ImageScaleKey.self] = newValue }
    }
    public var symbolVariants: SymbolVariants {
        get { self[SymbolVariantsKey.self] }
        set { self[SymbolVariantsKey.self] = newValue }
    }
    public var symbolRenderingMode: SymbolRenderingMode? {
        get { self[SymbolRenderingModeKey.self] }
        set { self[SymbolRenderingModeKey.self] = newValue }
    }
}

extension View {
    public func imageScale(_ scale: Image.Scale) -> some View { env { $0.imageScale = scale } }
    public func symbolVariant(_ variant: SymbolVariants) -> some View { env { $0.symbolVariants = variant } }
    public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> some View { env { $0.symbolRenderingMode = mode } }
}

/// What an Image draws once its source is looked up.
enum ImageContent {
    case bitmap(Bitmap, template: _Paint?)
    case symbol(SymbolGlyph, paint: _Paint)
    case missing(String)

    var naturalSize: CGSize {
        switch self {
        case .bitmap(let b, _): return b.pointSize
        case .symbol(let s, _): return s.size
        case .missing: return CGSize(width: 24, height: 24)
        }
    }

    @MainActor func draw(_ p: Painter, in rect: CGRect) {
        switch self {
        case .bitmap(let bitmap, let template):
            if p.suppressesDrawing { return }
            var dst = Painter.skRect(rect)
            var sampling = sk_sampling_options_t(fMaxAniso: 0, fUseCubic: false, fCubic: sk_cubic_resampler_t(fB: 0, fC: 0),
                                                 fFilter: LINEAR_SK_FILTER_MODE, fMipmap: LINEAR_SK_MIPMAP_MODE)
            if let template {
                // Template images are drawn as a mask filled with the foreground style.
                p.saveLayer(.init(bounds: rect))
                sk_canvas_draw_image_rect(p.canvas, bitmap.image, nil, &dst, &sampling, nil)
                let paint = p.makePaint(template.kind, bounds: rect)
                sk_paint_set_blendmode(paint, SRCIN_SK_BLENDMODE)
                sk_canvas_draw_rect(p.canvas, &dst, paint)
                sk_paint_delete(paint)
                p.restore()
            } else {
                sk_canvas_draw_image_rect(p.canvas, bitmap.image, nil, &dst, &sampling, nil)
            }
        case .symbol(let symbol, let paint):
            symbol.draw(p, in: rect, paint: paint)
        case .missing:
            // A visible placeholder: dashed box with a cross, so missing assets are obvious.
            let color = _Paint.color(RGBA(0.56, 0.56, 0.58, 1))
            let box = rect.insetBy(dx: 1, dy: 1)
            p.stroke(Path(roundedRect: box, cornerRadius: min(4, box.width / 6), style: .circular), with: color,
                     style: StrokeStyle(lineWidth: 1, dash: [3, 2]), in: rect)
            var cross = Path()
            cross.move(to: CGPoint(x: box.minX, y: box.minY)); cross.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            cross.move(to: CGPoint(x: box.maxX, y: box.minY)); cross.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            p.stroke(cross, with: color, style: StrokeStyle(lineWidth: 0.5), in: rect)
        }
    }
}

extension Image {
    @MainActor
    func content(in env: EnvironmentValues, font: ResolvedFont? = nil, paint: _Paint? = nil) -> ImageContent {
        let foreground = paint ?? ForegroundStyle()._paint(in: env)
        switch source {
        case .system(let name):
            var font = font ?? (env.font ?? .body).resolve(in: env)
            if let weight = env.barSymbolWeight, env.fontWeight == nil, font.weight == Font.Weight.regular.value { font.weight = weight.value }
            if let glyph = SymbolLibrary.shared.glyph(named: name, variants: env.symbolVariants, font: font, scale: env.imageScale,
                                                      imageBounds: env.renderPlatform != .tvOS) {
                return .symbol(glyph, paint: foreground)
            }
            Runtime.current?.warn("SF Symbol \"\(name)\" has no open-source equivalent mapped; rendered as a placeholder")
            let side = font.size * 1.2
            _ = side
            return .missing(name)
        case .file(let path):
            // `name@2x.png` is 2 pixels per point, as for assets.
            let pixelsPerPoint: CGFloat = path.contains("@3x.") ? 3 : path.contains("@2x.") ? 2 : 1
            guard let bitmap = Bitmap(path: path, scale: pixelsPerPoint) else { return .missing(path) }
            return .bitmap(bitmap, template: renderingMode == .template ? foreground : nil)
        case .rendered(let rendered):
            return .bitmap(rendered.bitmap, template: renderingMode == .template ? foreground : nil)
        case .named(let name):
            guard let bitmap = AssetCatalog.shared.bitmap(named: name, scheme: env.colorScheme) else {
                Runtime.current?.warn("Image asset \"\(name)\" not found (pass --assets <dir>); rendered as a placeholder")
                return .missing(name)
            }
            return .bitmap(bitmap, template: renderingMode == .template ? foreground : nil)
        }
    }

    @MainActor
    func inlineAttachment(font: ResolvedFont, paint: _Paint, env: EnvironmentValues) -> InlineAttachment {
        let content = self.content(in: env, font: font, paint: paint)
        var size = content.naturalSize
        if case .bitmap = content {} else if case .missing = content { size = CGSize(width: font.size, height: font.size) }
        // Symbols sit slightly below the baseline, centred on the cap height.
        let descent: CGFloat
        if case .bitmap = content { descent = 0 } else { descent = max(0, (size.height - font.size * 0.7) / 2) }
        return InlineAttachment(size: size, descent: descent) { p, rect in content.draw(p, in: rect) }
    }
}

final class ImageNode: Node {
    let content: ImageContent
    let isResizable: Bool
    /// Where the image came from, for accessibility labels (set by `Image.resolve`).
    var imageSource: Image.Source?
    var isDecorative = false
    var accessibilityLabelText: String?
    init(content: ImageContent, isResizable: Bool) {
        self.content = content
        self.isResizable = isResizable
        super.init()
    }
    override func measure(_ proposal: ProposedViewSize) -> CGSize {
        let natural = content.naturalSize
        guard isResizable else { return natural }
        return CGSize(width: proposal.width ?? natural.width, height: proposal.height ?? natural.height)
    }
    override func drawContent(_ p: Painter) {
        guard frame.width.isFinite, frame.height.isFinite, frame.width > 0, frame.height > 0 else { return }
        content.draw(p, in: CGRect(origin: .zero, size: frame.size))
    }
    /// The part of `rect` (this node's frame) the symbol's outline covers.
    func inkRect(_ rect: CGRect) -> CGRect {
        guard case .symbol(let glyph, _) = content, !isResizable, glyph.size.width > 0, glyph.size.height > 0 else { return rect }
        let kx = rect.width / glyph.size.width, ky = rect.height / glyph.size.height
        let i = glyph.inkInsets
        let w = rect.width - (i.left + i.right) * kx, h = rect.height - (i.top + i.bottom) * ky
        guard w > 0, h > 0 else { return rect }
        return CGRect(x: rect.minX + i.left * kx, y: rect.minY + i.top * ky, width: w, height: h)
    }
}

enum BarSymbolWeightKey: EnvironmentKey { static let defaultValue: Font.Weight? = nil }
extension EnvironmentValues {
    /// The weight of symbols in a glass navigation bar or toolbar whose font does not say one.
    var barSymbolWeight: Font.Weight? {
        get { self[BarSymbolWeightKey.self] }
        set { self[BarSymbolWeightKey.self] = newValue }
    }
}

extension Image: View, PrimitiveView {
    public typealias Body = Never
    func resolve(_ ctx: ResolveContext, into out: inout [Node]) {
        var env = ctx.env
        if let symbolMode { env.symbolRenderingMode = symbolMode }
        let node = ImageNode(content: content(in: env), isResizable: isResizable)
        node.imageSource = source
        node.isDecorative = isDecorative
        node.accessibilityLabelText = accessibilityLabelText
        out.append(node)
    }
}

// MARK: - Symbols

/// A vector icon standing in for an SF Symbol, already sized for a font.
struct SymbolGlyph {
    struct Layer {
        var path: Path
        var stroke: StrokeStyle?
        var evenOdd = false
        /// Removes this shape from the layers before it instead of drawing it.
        var cutsOut = false
    }
    /// Layout size in points.
    var size: CGSize
    /// Paths in a `viewBox`-sized coordinate space.
    var viewBox: CGSize
    var layers: [Layer]
    /// Empty space around the outline within `size` (Apple's symbols are as wide as their advance
    /// and padded vertically); accessibility frames leave it out, as on iOS.
    var inkInsets: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) = (0, 0, 0, 0)

    @MainActor func draw(_ p: Painter, in rect: CGRect, paint: _Paint) {
        guard viewBox.width > 0, viewBox.height > 0 else { return }
        // Fit the artwork into the rect, preserving aspect.
        let s = min(rect.width / viewBox.width, rect.height / viewBox.height)
        let dx = rect.minX + (rect.width - viewBox.width * s) / 2, dy = rect.minY + (rect.height - viewBox.height * s) / 2
        let transform = CGAffineTransform(scaleX: s, y: s).concatenating(CGAffineTransform(translationX: dx, y: dy))
        if layers.contains(where: \.cutsOut) {
            drawWithCutouts(p, in: rect, paint: paint, transform: transform)
            return
        }
        for layer in layers {
            let path = layer.path.applying(transform)
            if var stroke = layer.stroke {
                stroke.lineWidth *= s
                p.stroke(path, with: paint, style: stroke, in: rect)
            } else {
                p.fill(path, with: paint, in: rect, style: FillStyle(eoFill: layer.evenOdd))
            }
        }
    }

    /// Draws the layers as one mask, cut-outs erased from it, then the paint through the mask.
    @MainActor private func drawWithCutouts(_ p: Painter, in rect: CGRect, paint: _Paint, transform: CGAffineTransform) {
        if case .material = paint.kind {
            // A material samples what is behind it, which it would not find inside a layer.
            var shape = Path()
            for layer in layers {
                let path = layer.path.applying(transform)
                shape = layer.cutsOut ? shape.subtracting(path) : shape.union(path)
            }
            p.fill(shape, with: paint, in: rect)
            return
        }
        let area = rect.insetBy(dx: -2, dy: -2), solid = _Paint.color(RGBA(0, 0, 0, 1))
        p.saveLayer(.init(bounds: area))
        for layer in layers {
            if layer.cutsOut { p.saveLayer(.init(bounds: area, rawBlend: DSTOUT_SK_BLENDMODE)) }
            p.fill(layer.path.applying(transform), with: solid, in: rect, style: FillStyle(eoFill: layer.evenOdd))
            if layer.cutsOut { p.restore() }
        }
        p.saveLayer(.init(bounds: area, rawBlend: SRCIN_SK_BLENDMODE))
        p.fill(Path(area), with: paint, in: rect)
        p.restore()
        p.restore()
    }
}

/// Maps SF Symbol names to open-source vector icons. Populated by the symbol set loaded at startup.
@MainActor
final class SymbolLibrary {
    static let shared = SymbolLibrary()
    /// Looks up artwork for a (variant-qualified) SF Symbol name; installed by the icon set.
    var provider: ((String) -> (viewBox: CGSize, layers: [SymbolGlyph.Layer])?)?

    /// `imageBounds`: size Apple's symbols like UIKit's symbol images (advance width, vertical
    /// padding) rather than to their outline (kept for tvOS, which is not calibrated yet).
    func glyph(named name: String, variants: SymbolVariants, font: ResolvedFont, scale: Image.Scale, imageBounds: Bool = true) -> SymbolGlyph? {
        // Without an installed provider, fall back to the bundled Phosphor-based artwork (Symbols/).
        let lookup: (String) -> (viewBox: CGSize, layers: [SymbolGlyph.Layer])? = provider
            ?? { SymbolArtwork.shared.art(named: $0, weight: font.weight) }
        // Environment variants are appended to the name when that variant exists (heart -> heart.fill).
        var candidates = [name]
        if !variants.suffixes.isEmpty {
            let parts = name.split(separator: ".").map(String.init)
            let extra = variants.suffixes.filter { !parts.contains($0) }
            if !extra.isEmpty { candidates.insert((parts + extra).joined(separator: "."), at: 0) }
        }
        let factor: CGFloat = scale == .small ? 0.82 : scale == .large ? 1.28 : 1
        // Apple's own artwork, from the Mac it renders on.
        let target = _currentConfiguration()
        let measured = imageBounds && target.platform == .iOS && target.osVersion >= 26
        if provider == nil, SystemSymbols.shared.isAvailable {
            for candidate in candidates where !(measured && SymbolFrames.missingOnIOS.contains(candidate)) {
                let frame = measured ? SymbolFrames.frame(named: candidate, weight: font.weight, scale: scale, pointSize: font.size) : nil
                if let glyph = SystemSymbols.shared.glyph(named: candidate, weight: font.weight, pointSize: font.size, scale: scale,
                                                          frame: frame, imageBounds: imageBounds) { return glyph }
            }
        }
        // Or from the user's copy of SF Pro with a symbol name map.
        if provider == nil, AppleSymbols.shared.isAvailable {
            for candidate in candidates {
                if let glyph = AppleSymbols.shared.glyph(named: candidate, weight: font.weight, pointSize: font.size * factor, imageBounds: imageBounds) { return glyph }
            }
        }
        // The open artwork on iOS 26+: each symbol takes the frame iOS gives it (SymbolFrames, measured).
        let config = _currentConfiguration()
        if provider == nil, imageBounds, !AppleSymbols.shared.isAvailable, config.platform == .iOS, config.osVersion >= 26 {
            for candidate in candidates where !SymbolFrames.missingOnIOS.contains(candidate) {
                guard let art = lookup(candidate),
                      let frame = SymbolFrames.frame(named: candidate, weight: font.weight, scale: scale, pointSize: font.size)
                else { continue }
                return SymbolGlyph.fitted(art.viewBox, art.layers, frame: frame, pointSize: font.size, scale: scale)
            }
            // iOS has no symbol by this name: `Image(systemName:)` lays out at 0x0 there.
            if SymbolFrames.missingOnIOS.contains(name), !candidates.contains(where: SymbolFrames.contains) {
                Runtime.current?.warn("SF Symbol \"\(name)\" does not exist on iOS; it draws nothing there, so it is not drawn")
                return SymbolGlyph(size: .zero, viewBox: .zero, layers: [])
            }
        }
        for candidate in candidates {
            guard let art = lookup(candidate) else { continue }
            // SF Symbols are drawn roughly 1.2x the point size tall at medium scale.
            let height = font.size * 1.2 * factor
            // Next to real SF Symbols, a hand-drawn (SF-proportioned) stand-in takes the size of its ink, as they
            // do (iOS 26+; iOS 18 keeps its look). Open-icon artwork keeps its square: its ink is not SF-sized.
            if provider == nil, imageBounds, AppleSymbols.shared.isAvailable, _currentConfiguration().osVersion >= 26,
               HandDrawnSymbols.make(candidate, weight: font.weight) != nil,
               let cropped = SymbolGlyph.inkCropped(viewBox: art.viewBox, layers: art.layers, unit: height / max(art.viewBox.height, 1),
                                                    verticalPadding: ((AppleSymbols.verticalPadding * font.size * factor) * 3).rounded() / 3) {
                return cropped
            }
            let width = height * art.viewBox.width / max(art.viewBox.height, 1)
            return SymbolGlyph(size: CGSize(width: width, height: height), viewBox: art.viewBox, layers: art.layers)
        }
        return nil
    }
}
