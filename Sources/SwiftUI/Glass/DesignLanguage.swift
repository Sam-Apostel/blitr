// Which iOS release's look is being rendered.

/// The visual language of system components.
package enum DesignLanguage: Equatable {
    /// iOS 18 and earlier: opaque bars and cards, materials.
    case flat
    /// iOS 26: Liquid Glass.
    case liquidGlass26
    /// iOS 27: Liquid Glass, refined (defined edges, hard scroll-edge effect, darker selection).
    case liquidGlass27

    init(osVersion: Int) {
        self = osVersion >= 27 ? .liquidGlass27 : osVersion >= 26 ? .liquidGlass26 : .flat
    }
    package var isGlass: Bool { self != .flat }
}

enum PlatformVersionKey: EnvironmentKey { static let defaultValue = RenderedPlatform.defaultVersion }

extension EnvironmentValues {
    /// Major iOS version being rendered (18, 26, 27, ...).
    var platformVersion: Int {
        get { self[PlatformVersionKey.self] }
        set { self[PlatformVersionKey.self] = newValue }
    }
    package var designLanguage: DesignLanguage { DesignLanguage(osVersion: platformVersion) }
}

/// The Apple platform whose look and conventions are rendered. Chosen before compilation,
/// because `#if os(...)` in user code is resolved by the compiler.
package enum RenderPlatform: String, CaseIterable, Sendable {
    case iOS, tvOS, watchOS, macOS, visionOS

    init?(argument: String) {
        guard let match = RenderPlatform.allCases.first(where: { $0.rawValue.lowercased() == argument.lowercased() }) else { return nil }
        self = match
    }
}

enum RenderPlatformKey: EnvironmentKey { static let defaultValue = RenderPlatform.iOS }

extension EnvironmentValues {
    package var renderPlatform: RenderPlatform {
        get { self[RenderPlatformKey.self] }
        set { self[RenderPlatformKey.self] = newValue }
    }
}

/// Runtime answer to `#available(iOS N, *)`, which the preprocessor rewrites to a call here:
/// on Linux the compiler would otherwise treat every availability check as true.
public enum RenderedPlatform {
    /// iOS versions with a distinct look that the renderer knows how to draw.
    static let supportedVersions = [18, 26, 27]
    static let defaultVersion = 27
    nonisolated(unsafe) static var current = defaultVersion
    /// The minor version asked for (`--ios 27.0`); `.max`, the newest one measured, when only the major was given.
    nonisolated(unsafe) static var currentMinor = Int.max
    nonisolated(unsafe) static var platform = RenderPlatform.iOS
    /// watchOS defaults to the Extra Large text size on the bigger watches (46mm, 49mm), Large on the others.
    nonisolated(unsafe) static var watchTextIsExtraLarge = true

    public static func isAtLeast(iOS major: Int, _ minor: Int = 0) -> Bool {
        current > major || current == major && currentMinor >= minor
    }
}
