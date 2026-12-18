import Foundation
internal import CSkia

/// `ShaderLibrary.ripple(.float(2))`: the app's Metal functions by name (MetalShader.swift draws them).
@dynamicMemberLookup
public struct ShaderLibrary: Equatable, @unchecked Sendable {
    enum Location: Equatable { case app, bundle(Bundle), file(URL), data(Data) }
    let location: Location
    init(location: Location) { self.location = location }

    public static let `default` = ShaderLibrary(location: .app)
    public static func bundle(_ bundle: Bundle) -> ShaderLibrary { ShaderLibrary(location: bundle == .main ? .app : .bundle(bundle)) }
    public init(url: URL) { location = .file(url) }
    public init(data: Data) { location = .data(data) }

    public static subscript(dynamicMember name: String) -> ShaderFunction { ShaderFunction(library: .default, name: name) }
    public subscript(dynamicMember name: String) -> ShaderFunction { ShaderFunction(library: self, name: name) }
}

@dynamicCallable
public struct ShaderFunction: Equatable, Sendable {
    public var library: ShaderLibrary
    public var name: String
    public init(library: ShaderLibrary, name: String) { self.library = library; self.name = name }
    public func dynamicallyCall(withArguments arguments: [Shader.Argument]) -> Shader { Shader(function: self, arguments: arguments) }
}

public struct Shader: Equatable, Sendable {
    public struct Argument: Equatable, Sendable {
        enum Value: Equatable, Sendable { case numbers([Float]), boundingRect, color(Color), unsupported }
        let value: Value

        public static func float<T: BinaryFloatingPoint>(_ x: T) -> Argument { Argument(value: .numbers([Float(x)])) }
        public static func float2<T: BinaryFloatingPoint>(_ x: T, _ y: T) -> Argument { Argument(value: .numbers([Float(x), Float(y)])) }
        public static func float3<T: BinaryFloatingPoint>(_ x: T, _ y: T, _ z: T) -> Argument { Argument(value: .numbers([Float(x), Float(y), Float(z)])) }
        public static func float4<T: BinaryFloatingPoint>(_ x: T, _ y: T, _ z: T, _ w: T) -> Argument {
            Argument(value: .numbers([Float(x), Float(y), Float(z), Float(w)]))
        }
        public static func float2(_ point: CGPoint) -> Argument { float2(point.x, point.y) }
        public static func float2(_ size: CGSize) -> Argument { float2(size.width, size.height) }
        public static func float2(_ vector: CGVector) -> Argument { float2(vector.dx, vector.dy) }
        public static var boundingRect: Argument { Argument(value: .boundingRect) }
        public static func color(_ color: Color) -> Argument { Argument(value: .color(color)) }
        public static func floatArray(_ array: [Float]) -> Argument { Argument(value: .unsupported) }
        public static func colorArray(_ array: [Color]) -> Argument { Argument(value: .unsupported) }
        public static func image(_ image: Image) -> Argument { Argument(value: .unsupported) }
        public static func data(_ data: Data) -> Argument { Argument(value: .unsupported) }

        /// Colors become their numbers, premultiplied as the content's are.
        func resolved(in env: EnvironmentValues) -> Argument {
            guard case .color(let color) = value else { return self }
            let c = color.rgba(in: env)
            return .float4(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
        }
        /// The numbers the function gets.
        func values(bounds: CGRect) -> [Float]? {
            switch value {
            case .numbers(let numbers): return numbers
            case .boundingRect: return [Float(bounds.minX), Float(bounds.minY), Float(bounds.width), Float(bounds.height)]
            case .color, .unsupported: return nil
            }
        }
    }

    public var function: ShaderFunction
    public var arguments: [Argument]
    public var dithersColor = false
    public init(function: ShaderFunction, arguments: [Argument]) { self.function = function; self.arguments = arguments }
    func resolved(in env: EnvironmentValues) -> Shader {
        Shader(function: function, arguments: arguments.map { $0.resolved(in: env) })
    }
    public func compile(as type: UsageType) async throws {}
    public struct UsageType: Sendable { public static let shapeStyle = Self(), colorEffect = Self(), distortionEffect = Self(), layerEffect = Self() }
}

/// A fill: the function gives every point its color.
extension Shader: ShapeStyle {
    public typealias Resolved = Never
    public func _paint(in environment: EnvironmentValues) -> _Paint { _Paint(.shader(resolved(in: environment))) }
}

// MARK: - Effects on views

struct ShaderEffect: Sendable {
    var shader: Shader
    var use: MetalShaderUse
    var maxSampleOffset: CGSize = .zero
}

extension Painter {
    /// Draws `content` through a shader that decides where each point takes its color from, or changes it. The content is
    /// drawn into an image of its own first; what the shader reads outside the view's bounds is transparent.
    func drawShaded(_ effect: ShaderEffect, size: CGSize, env: EnvironmentValues, content: (Painter) -> Void) {
        let w = Int32((size.width * scale).rounded(.up)), h = Int32((size.height * scale).rounded(.up))
        guard w > 0, h > 0, w <= 16384, h <= 16384 else { return }
        var info = sk_imageinfo_t(colorspace: sk_colorspace_new_srgb(), width: w, height: h, colorType: RGBA_8888_SK_COLORTYPE, alphaType: PREMUL_SK_ALPHATYPE)
        guard let surface = sk_surface_new_raster(&info, 0, nil), let target = sk_surface_get_canvas(surface) else { return content(self) }
        defer { sk_surface_unref(surface) }
        sk_canvas_clear(target, 0)
        let layer = Painter(canvas: target, scale: scale)
        layer.widgetPass = widgetPass
        layer.suppressesDrawing = suppressesDrawing
        layer.scale(scale, scale)
        content(layer)
        guard let image = sk_surface_new_image_snapshot(surface) else { return content(self) }
        defer { sk_image_unref(image) }
        var sampling = sk_sampling_options_t(fMaxAniso: 0, fUseCubic: false, fCubic: sk_cubic_resampler_t(fB: 0, fC: 0),
                                             fFilter: LINEAR_SK_FILTER_MODE, fMipmap: NONE_SK_MIPMAP_MODE)
        var points = sk_matrix_t(scaleX: Float(1 / scale), skewX: 0, transX: 0, skewY: 0, scaleY: Float(1 / scale), transY: 0, persp0: 0, persp1: 0, persp2: 1)
        guard let pixels = sk_image_make_shader(image, DECAL_SK_SHADER_TILEMODE, DECAL_SK_SHADER_TILEMODE, &sampling, &points) else { return content(self) }
        defer { sk_shader_unref(pixels) }
        let bounds = CGRect(origin: .zero, size: size)
        guard let shader = MetalShaderStore.make(effect.shader.resolved(in: env), use: effect.use, bounds: bounds, content: pixels) else { return content(self) }
        defer { sk_shader_unref(shader) }
        let paint = sk_paint_new()
        defer { sk_paint_delete(paint) }
        sk_paint_set_shader(paint, shader)
        // Moved content can come out beyond the bounds, by as much as the app says.
        var rect = Painter.skRect(bounds.insetBy(dx: -effect.maxSampleOffset.width, dy: -effect.maxSampleOffset.height))
        sk_canvas_draw_rect(canvas, &rect, paint)
    }
}

final class ShaderEffectNode: WrapperNode {
    let shaderEffect: ShaderEffect
    let env: EnvironmentValues
    init(child: Node, effect: ShaderEffect, env: EnvironmentValues) {
        shaderEffect = effect
        self.env = env
        super.init(child: child)
    }
    override func drawContent(_ p: Painter) { p.drawShaded(shaderEffect, size: frame.size, env: env) { self.drawChildren($0) } }
}

struct ShaderEffectModifier: ViewModifier, NodeModifier {
    let effect: ShaderEffect?
    func makeNode(child: Node, _ ctx: ResolveContext) -> Node {
        effect.map { ShaderEffectNode(child: child, effect: $0, env: ctx.env) } ?? child
    }
}

extension View {
    public func colorEffect(_ shader: Shader, isEnabled: Bool = true) -> some View {
        modifier(ShaderEffectModifier(effect: isEnabled ? ShaderEffect(shader: shader, use: .color) : nil))
    }
    public func distortionEffect(_ shader: Shader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some View {
        modifier(ShaderEffectModifier(effect: isEnabled ? ShaderEffect(shader: shader, use: .distortion, maxSampleOffset: maxSampleOffset) : nil))
    }
    public func layerEffect(_ shader: Shader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some View {
        modifier(ShaderEffectModifier(effect: isEnabled ? ShaderEffect(shader: shader, use: .layer, maxSampleOffset: maxSampleOffset) : nil))
    }
}
