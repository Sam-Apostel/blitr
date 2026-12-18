// The public surface used by the generated `main.swift` that wraps user code.

import Foundation

/// One renderable entry: a `#Preview`, a `PreviewProvider`, or an explicit view expression.
public struct _PreviewEntry {
    let name: String?
    let make: @MainActor () -> AnyView
    /// Per-preview defaults from `#Preview(traits:)`; explicit command-line options override them.
    let orientation: String?
    let layout: String?
    let width: Double?
    let height: Double?
    public init<V: View>(_ name: String? = nil, orientation: String? = nil, layout: String? = nil, width: Double? = nil,
                         height: Double? = nil, @ViewBuilder _ body: @escaping @MainActor () -> V) {
        self.name = name
        self.orientation = orientation
        self.layout = layout
        self.width = width
        self.height = height
        self.make = { AnyView(body()) }
    }
}

public enum _ScreenshotRunner {
    /// Parses the runner's arguments, renders the selected preview, prints a JSON result line.
    public static func run(_ previews: [_PreviewEntry]) -> Never {
        _RenderDefaults.isolate()
        applyLocale()
        MainActor.assumeIsolated { runOnMain(previews) }
    }

    /// On macOS, Locale.current is the Mac's own region and language, so formats that user code applies itself
    /// would follow whoever runs the render. The runner formats as en_US instead, as the simulator references do
    /// (`BLITR_LOCALE` overrides it). It must run before anything reads Locale.current. `Text`
    /// formats with the environment's locale on every host (`Text.Storage.formatted`).
    static func applyLocale() {
        #if canImport(Darwin)
        let arguments = _RunnerArguments.all
        let flag = arguments.firstIndex(of: "--locale").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        let identifier = flag ?? ProcessInfo.processInfo.environment["BLITR_LOCALE"] ?? "en_US"
        let language = identifier.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map(String.init) ?? "en"
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain["AppleLocale"] = identifier
        domain["AppleLanguages"] = [language]
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        #endif
    }

    /// Makes `identifier` the process's time zone: TimeZone.current, the C library and the formatters.
    static func applyTimeZone(_ identifier: String) {
        setenv("TZ", identifier, 1)
        tzset()
        if let zone = TimeZone(identifier: identifier) { NSTimeZone.default = zone }
    }

    @MainActor
    private static func runOnMain(_ previews: [_PreviewEntry]) -> Never {
        var config = RenderConfiguration()
        var output = "screenshot.png"
        var index = 0
        var previewName: String?
        var listOnly = false
        var listDevices = false
        var deviceWasSet = false
        var orientation: DeviceOrientation?
        var layoutSet = false
        var timeZone = "UTC"
        var args = Array(_RunnerArguments.all.dropFirst())
        // `compare` support: pixel comparison of PNG pairs needs Skia, so the CLI delegates it here.
        if args.first == "--compare", args.count >= 2 { ImageComparison.runJobs(args[1]) }

        func fail(_ message: String) -> Never {
            FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
            exit(2)
        }
        func value(_ flag: String) -> String {
            guard !args.isEmpty else { fail("\(flag) needs a value") }
            return args.removeFirst()
        }
        while !args.isEmpty {
            let flag = args.removeFirst()
            switch flag {
            case "--out": output = value(flag)
            case "--preview":
                let v = value(flag)
                if let i = Int(v) { index = i } else { previewName = v }
            case "--list": listOnly = true
            case "--device":
                let key = value(flag)
                guard let device = DeviceProfile.lookup(key) else {
                    fail("unknown device \"\(key)\". Known: \(DeviceProfile.table.map(\.id).joined(separator: ", "))")
                }
                config.device = device
                deviceWasSet = true
            case "--list-devices": listDevices = true
            case "--platform":
                guard let platform = RenderPlatform(argument: value(flag)) else {
                    fail("--platform must be one of \(RenderPlatform.allCases.map { $0.rawValue.lowercased() }.joined(separator: ", "))")
                }
                config.platform = platform
            case "--orientation":
                switch DeviceProfile.normalize(value(flag)) {
                case "portrait": orientation = .portrait
                case "landscape", "landscapeleft": orientation = .landscapeLeft
                case "landscaperight": orientation = .landscapeRight
                default: fail("--orientation must be portrait, landscape, landscape-left or landscape-right")
                }
            case "--rounded-corners": config.roundedCorners = true
            case "--show-island": config.showsSensorHousing = true
            case "--frame": config.frame = config.frame ?? .procedural
            case "--frame-dir": config.frame = .directory(value(flag))
            case "--layout":
                layoutSet = true
                switch value(flag) {
                case "device": config.layout = .device
                case "fit", "sizeThatFits": config.layout = .sizeThatFits
                case "fixed": config.layout = .fixed
                default: fail("--layout must be device, fit or fixed")
                }
            case "--width": config.width = Double(value(flag)).map { CGFloat($0) }
            case "--height": config.height = Double(value(flag)).map { CGFloat($0) }
            case "--scale": config.scale = Double(value(flag)).map { CGFloat($0) }
            case "--padding": config.padding = CGFloat(Double(value(flag)) ?? 0)
            case "--scheme": config.colorScheme = value(flag) == "dark" ? .dark : .light
            case "--dynamic-type":
                let wanted = value(flag).lowercased()
                guard let size = DynamicTypeSize.allCases.first(where: { "\($0)".lowercased() == wanted }) else {
                    fail("unknown dynamic type size \"\(wanted)\"")
                }
                config.dynamicTypeSize = size
            case "--ios":
                let raw = value(flag).lowercased()
                let latest = RenderedPlatform.supportedVersions.max()!
                guard let major = raw == "latest" ? latest : Int(raw.split(separator: ".").first ?? "") else {
                    fail("--ios takes a version such as 18, 26, 27 or \"latest\"")
                }
                config.osVersion = major
                let parts = raw.split(separator: ".")
                if parts.count > 1 {
                    guard let minor = Int(parts[1]) else { fail("--ios takes a version such as 27 or 27.0") }
                    config.osMinorVersion = minor
                }
            case "--no-chrome": config.showsDeviceChrome = false
            case "--show-tips": config.showsTips = true
            case "--background":
                let hex = value(flag).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                if hex == "clear" || hex == "transparent" { config.background = .clear }
                else if let v = UInt32(hex, radix: 16) { config.background = RGBA(hex: v) }
            case "--task-timeout", "--task-budget": config.taskTimeout = Double(value(flag)) ?? 0.5
            case "--settle-time": config.settleTime = max(0, Double(value(flag)) ?? 2)
            case "--time-zone":
                timeZone = value(flag)
                guard TimeZone(identifier: timeZone) != nil else {
                    fail("unknown time zone \"\(timeZone)\"; --time-zone takes an IANA name such as Europe/Brussels or UTC")
                }
            case "--allow-network": config.allowsNetwork = true
            case "--image-cache": config.imageCacheDirectory = value(flag)
            case "--crop": config.crop = value(flag)
            case "--crop-padding": config.cropPadding = CGFloat(Double(value(flag)) ?? 0)
            case "--locale":
                let identifier = value(flag)
                guard identifier.range(of: #"^[A-Za-z]{2,3}([_-][A-Za-z0-9]{2,8})*(@[a-z]+=[A-Za-z0-9]+(;[a-z]+=[A-Za-z0-9]+)*)?$"#, options: .regularExpression) != nil else {
                    fail("--locale takes a language and region such as en_US, nl_BE or en_US@rg=bezzzz, not \"\(identifier)\"")
                }
                config.locale = identifier
                _RenderedLocale.current = Locale(identifier: identifier)
            case "--location":
                // Read by CoreLocation itself (CLLocationManager), which does not depend on SwiftUI.
                let raw = value(flag)
                guard _DeviceLocation.parse(raw) != nil else {
                    fail("--location takes a latitude and longitude such as 50.85,4.35, not \"\(raw)\"")
                }
            case "--map-tiles": config.mapTileDirectory = value(flag)
            case "--fonts": config.fontDirectories.append(value(flag))
            case "--assets": config.assetDirectories.append(value(flag))
            case "--accessibility-tree": AccessibilityOutputs.request.treePath = value(flag)
            case "--tap-targets": AccessibilityOutputs.request.tapTargetsPath = value(flag)
            case "--accessibility-outline": AccessibilityOutputs.request.wantsOutline = true
            case "--focus-map": FocusOutputs.request.mapPath = value(flag)
            case "--focus-overlay": FocusOutputs.request.overlayPath = value(flag)
            case "--focus": FocusOutputs.request.focusSelector = value(flag)
            case "--press":
                for item in value(flag).split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !item.isEmpty {
                    guard let press = RemotePress(argument: item) else {
                        fail("unknown press \"\(item)\"; use \(RemotePress.allCases.map(\.rawValue).joined(separator: ", "))")
                    }
                    FocusOutputs.request.presses.append(press)
                }
            // Read by the widget previews themselves (_WidgetHostOptions); only validated here.
            case "--widget-family":
                let v = value(flag)
                guard _WidgetFamilyID(_argument: v) != nil else {
                    fail("unknown widget family \"\(v)\". Known: \(_WidgetFamilyID.allCases.map(\.rawValue).joined(separator: ", "))")
                }
            case "--widget-rendering-mode":
                let v = value(flag)
                guard _WidgetRenderingModeID(_argument: v) != nil else { fail("--widget-rendering-mode must be fullColor, accented or vibrant") }
            default:
                // Interaction and animation capture flags (Interaction/InteractionFlags.swift).
                do {
                    guard try InteractionFlags.parse(flag, value: { value(flag) }) else { fail("unknown option \(flag)") }
                } catch { fail("\(error)") }
            }
        }

        // Renders run offline: a request fails at once instead of waiting on the network.
        if !config.allowsNetwork { _RenderNetwork.goOffline() }
        // Registered last, so it is asked first (URLProtocol consults the latest registration first): offline,
        // the cache answers what it has before the offline protocol refuses.
        if let cache = config.imageCacheDirectory { _ImageCache.configure(directory: cache, online: config.allowsNetwork) }
        // The time zone of the rendered device (`--time-zone`, UTC by default whatever the host's), set before
        // any user code reads TimeZone.current.
        Self.applyTimeZone(timeZone)

        if listDevices {
            print(DeviceProfile.listing())
            exit(0)
        }
        // The platform and the device have to agree: a TV platform defaults to an Apple TV, and vice versa.
        if config.platform == .tvOS, !deviceWasSet, let tv = DeviceProfile.lookup("apple-tv-4k") { config.device = tv }
        if config.platform == .watchOS, !deviceWasSet, let watch = DeviceProfile.lookup("apple-watch-series-10-46mm") { config.device = watch }
        if config.device.idiom == .tv { config.platform = .tvOS }
        if config.device.idiom == .watch { config.platform = .watchOS }
        // watchOS has no light appearance: a watch app is dark whatever the scheme asked for, as the
        // simulator draws it (measured: watchOS 26.5 simulator, light and dark captures are identical).
        if config.platform == .watchOS { config.colorScheme = .dark }

        if listOnly {
            for (i, p) in previews.enumerated() { print("\(i)\t\(p.name ?? "")") }
            exit(0)
        }
        guard !previews.isEmpty else { fail("no previews found") }
        if let previewName {
            guard let match = previews.firstIndex(where: { $0.name == previewName }) else {
                fail("no preview named \"\(previewName)\". Available: \(previews.map { $0.name ?? "(unnamed)" }.joined(separator: ", "))")
            }
            index = match
        }
        guard previews.indices.contains(index) else { fail("preview index \(index) out of range (found \(previews.count))") }

        // `#Preview(traits:)` supplies defaults; flags given on the command line win.
        let entry = previews[index]
        if orientation == nil {
            switch entry.orientation {
            case "landscapeLeft"?: orientation = .landscapeLeft
            case "landscapeRight"?: orientation = .landscapeRight
            default: break
            }
        }
        config.device.orientation = orientation ?? .portrait
        if !layoutSet {
            switch entry.layout {
            case "fit"?: config.layout = .sizeThatFits
            case "fixed"?: config.layout = .fixed
            default: break
            }
        }
        if !layoutSet, entry.layout == "fixed" {
            if config.width == nil { config.width = entry.width.map { CGFloat($0) } }
            if config.height == nil { config.height = entry.height.map { CGFloat($0) } }
        }

        do {
            let result = try Renderer.render(previews[index].make(), config: config, to: output)
            var payload: [String: Any] = ["output": output, "width": result.pixelSize.width, "height": result.pixelSize.height,
                                          "warnings": result.warnings]
            payload.merge(AccessibilityOutputs.payload) { current, _ in current }
            payload.merge(FocusOutputs.payload) { current, _ in current }
            payload.merge(InteractionSession.payload) { current, _ in current }
            let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            print(String(decoding: json, as: UTF8.self))
            exit(0)
        } catch {
            fail("\(error)")
        }
    }
}
