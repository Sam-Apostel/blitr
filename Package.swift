// swift-tools-version:6.0
import PackageDescription

// Native Skia is fetched by scripts/bootstrap.sh into Vendor/ (not committed).
let skiaLib = Context.packageDirectory + "/Vendor/skia/lib"

// The directory of the library being loaded, as its rpaths spell it. macOS support is in progress (issue #19).
#if os(macOS)
let loaderPath = "@loader_path"
#else
let loaderPath = "$ORIGIN"
#endif

// The engine library: the SwiftUI module and every shim module, in one dynamic library whose file name cannot
// be mistaken for Apple's SwiftUI (libBlitrEngine.so / .dylib). The module stays `SwiftUI`.
let engineLibrary = "BlitrEngine"

// Modules that user code imports are built with library evolution so their private
// C dependencies do not leak into the user's compile. Their code is all in the engine library, so none of
// them may autolink it (it would link against itself); importers autolink it through `linkEngine`.
// On macOS they also get a textual interface (.swiftinterface): the Swift runtime is the system's there, so a
// release built with one Xcode can be used with a newer one, which rebuilds the modules from their interfaces.
// Linux has no stable runtime ABI, so a release there is used with the exact toolchain it was built with.
#if os(macOS)
let interfaceFlags = ["-emit-module-interface", "-no-verify-emitted-module-interface"]
#else
let interfaceFlags: [String] = []
#endif
let moduleSettings: [SwiftSetting] = [.swiftLanguageMode(.v5), .unsafeFlags([
    "-enable-library-evolution", "-Xfrontend", "-disable-autolink-library", "-Xfrontend", engineLibrary,
] + interfaceFlags)]
// The modules an importer links the engine for: SwiftUI, and the Foundation shim (imported on its own into
// Foundation-only modules in project mode).
let linkEngine: [SwiftSetting] = [.unsafeFlags(["-module-link-name", engineLibrary])]

// Modules linked into the engine library next to the SwiftUI module itself (Combine is a dependency of SwiftUI).
let shimModules = ["Combine", "UniformTypeIdentifiers", "CoreGraphics", "ImageIO", "CoreImage", "CoreText", "ObjectiveC", "QuartzCore", "UIKit", "CoreLocation", "MapKit", "AppIntents", "ActivityKit", "WidgetKit", "CryptoKit", "Security", "Network", "CoreSpotlight", "UserNotifications", "EventKit", "WatchConnectivity", "Contacts", "PhotosUI", "AuthenticationServices", "PassKit", "PDFKit", "Vision", "VisionKit", "EventKitUI", "ContactsUI", "Translation", "QuickLook", "AppKit", "StoreKit", "AVFoundation", "AVKit", "SafariServices", "MessageUI", "CoreMotion", "CoreHaptics", "TipKit", "SwiftData", "CoreBluetooth", "HealthKit", "Charts", "os", "OSLog", "WatchKit"]

// Modules that are Apple's own on macOS, and whose targets here are left out there:
// - Combine, ObjectiveC and Security: Apple's Foundation imports them, so a module of ours with the same name
//   would be found in place of Apple's while Foundation itself is loaded.
// - os and OSLog: Darwin's C headers already declare the os_unfair_lock API ours provides, and Apple's
//   logging and locks are the real thing.
// Every other shim keeps its name and shadows the SDK's framework, as module search paths come before the
// SDK (issue #19).
#if os(macOS)
let appleProvided: Set<String> = ["Combine", "ObjectiveC", "Security", "os", "OSLog"]
#else
let appleProvided: Set<String> = []
#endif

let package = Package(
    name: "blitr",
    // Ignored on Linux. On macOS, the oldest system the engine is built for (HostPlatform.deploymentTarget).
    platforms: [.macOS(.v15)],
    products: [
        // A Linux reimplementation of the SwiftUI API surface, named `SwiftUI` so unmodified app code
        // (`import SwiftUI`) compiles against it. The shim frameworks (`import UIKit`, `MapKit`, `WidgetKit`, ...)
        // are separate modules, so their names are only visible where they are imported, but their code is
        // linked into this one library: a dynamic library of their own would carry a second copy of SwiftUI
        // (SwiftPM links a target's dependencies into every dynamic product), and two copies in a process
        // break protocol conformance lookups at run time. Importers link `-lBlitrEngine`
        // (docs/ARCHITECTURE.md).
        .library(name: engineLibrary, type: .dynamic, targets: ["SwiftUI"] + shimModules.filter { !appleProvided.contains($0) }),
        // Foundation's localization API (String(localized:), LocalizedStringResource), which Linux Foundation
        // lacks; SwiftUI re-exports it and project mode imports it into Foundation-only packages.
        // The command-line tool: compiles user sources against the modules above and renders them.
        .executable(name: "blitr", targets: ["blitr"]),
    ],
    targets: [
        .target(
            name: "CSkia",
            linkerSettings: [
                .linkedLibrary("SkiaSharp"),
                .unsafeFlags(["-L", skiaLib, "-Xlinker", "-rpath", "-Xlinker", skiaLib,
                              "-Xlinker", "-rpath", "-Xlinker", loaderPath]),
            ]
        ),
        .systemLibrary(name: "CHarfBuzz", pkgConfig: "harfbuzz", providers: [.apt(["libharfbuzz-dev"]), .brew(["harfbuzz"])]),
        .target(name: "Combine", swiftSettings: moduleSettings),
        // No library of its own: its code is in the engine library, so a process has one copy of its types.
        .target(name: "BlitrFoundation", swiftSettings: moduleSettings + linkEngine),
        // Core Graphics sits below SwiftUI (Apple's SwiftUI re-exports it); ImageIO and CoreText build on it.
        .target(name: "CoreGraphics", dependencies: ["CSkia"], swiftSettings: moduleSettings),
        .target(name: "ImageIO", dependencies: ["CoreGraphics", "CSkia"], swiftSettings: moduleSettings),
        .target(name: "CoreText", dependencies: ["CoreGraphics", "CSkia"], swiftSettings: moduleSettings),
        .target(name: "CoreImage", dependencies: ["CoreGraphics", "ImageIO", "CSkia"], swiftSettings: moduleSettings),
        .target(name: "ObjectiveC", swiftSettings: moduleSettings),
        .target(name: "UniformTypeIdentifiers", swiftSettings: moduleSettings),
        .target(name: "QuartzCore", dependencies: ["CoreGraphics", "ObjectiveC"], swiftSettings: moduleSettings),
        .target(name: "SwiftUI", dependencies: ["CSkia", "CHarfBuzz", "Combine", "CoreGraphics", "UniformTypeIdentifiers", "BlitrFoundation"], swiftSettings: moduleSettings + linkEngine),
        // The shim frameworks: each its own module, linked into the engine library (see the products).
        .target(name: "UIKit", dependencies: ["SwiftUI", "QuartzCore", "ImageIO", "CoreImage", "Security", "CSkia"], swiftSettings: moduleSettings),
        .target(name: "AppIntents", dependencies: ["SwiftUI", "UIKit"], swiftSettings: moduleSettings),
        .target(name: "ActivityKit", dependencies: ["BlitrFoundation"], swiftSettings: moduleSettings),
        .target(name: "WidgetKit", dependencies: ["SwiftUI", "AppIntents", "ActivityKit"], swiftSettings: moduleSettings),
        .target(name: "CoreLocation", dependencies: ["BlitrFoundation"], swiftSettings: moduleSettings),
        .target(name: "MapKit", dependencies: ["SwiftUI", "UIKit", "CoreLocation"], swiftSettings: moduleSettings),
        .target(name: "CryptoKit", swiftSettings: moduleSettings),
        .target(name: "Security", dependencies: ["CoreGraphics"], swiftSettings: moduleSettings),
        .target(name: "Network", swiftSettings: moduleSettings),
        .target(name: "CoreSpotlight", dependencies: ["UniformTypeIdentifiers"], swiftSettings: moduleSettings),
        .target(name: "UserNotifications", dependencies: ["CoreLocation"], swiftSettings: moduleSettings),
        .target(name: "EventKit", dependencies: ["CoreGraphics", "CoreLocation"], swiftSettings: moduleSettings),
        .target(name: "WatchConnectivity", swiftSettings: moduleSettings),
        .target(name: "TipKit", dependencies: ["SwiftUI"], swiftSettings: moduleSettings),
        .target(name: "SwiftData", dependencies: ["SwiftUI", "UIKit"], swiftSettings: moduleSettings),
        .target(name: "CoreBluetooth", swiftSettings: moduleSettings),
        .target(name: "HealthKit", swiftSettings: moduleSettings),
        .target(name: "Charts", dependencies: ["SwiftUI"], swiftSettings: moduleSettings),
        .target(name: "os", swiftSettings: moduleSettings),
        .target(name: "WatchKit", dependencies: ["SwiftUI"], swiftSettings: moduleSettings),
        .target(name: "OSLog", dependencies: ["os"], swiftSettings: moduleSettings),
        .target(name: "Contacts", swiftSettings: moduleSettings),
        .target(name: "PhotosUI", dependencies: ["SwiftUI", "UIKit", "UniformTypeIdentifiers"], swiftSettings: moduleSettings),
        .target(name: "AuthenticationServices", dependencies: ["SwiftUI", "UIKit", "Security"], swiftSettings: moduleSettings),
        .target(name: "PassKit", dependencies: ["SwiftUI", "UIKit"], swiftSettings: moduleSettings),
        .target(name: "PDFKit", dependencies: ["UIKit"], swiftSettings: moduleSettings),
        .target(name: "Vision", dependencies: ["CoreImage"], swiftSettings: moduleSettings),
        .target(name: "VisionKit", dependencies: ["UIKit", "Vision"], swiftSettings: moduleSettings),
        .target(name: "EventKitUI", dependencies: ["UIKit", "EventKit"], swiftSettings: moduleSettings),
        .target(name: "ContactsUI", dependencies: ["UIKit", "Contacts"], swiftSettings: moduleSettings),
        .target(name: "Translation", dependencies: ["SwiftUI"], swiftSettings: moduleSettings),
        .target(name: "QuickLook", dependencies: ["SwiftUI", "UIKit"], swiftSettings: moduleSettings),
        .target(name: "AppKit", dependencies: ["SwiftUI", "QuartzCore", "ImageIO"], swiftSettings: moduleSettings),
        .target(name: "StoreKit", dependencies: ["SwiftUI"], swiftSettings: moduleSettings),
        .target(name: "AVFoundation", dependencies: ["CoreGraphics"], swiftSettings: moduleSettings),
        .target(name: "AVKit", dependencies: ["SwiftUI", "AVFoundation"], swiftSettings: moduleSettings),
        .target(name: "SafariServices", dependencies: ["UIKit"], swiftSettings: moduleSettings),
        .target(name: "MessageUI", dependencies: ["UIKit"], swiftSettings: moduleSettings),
        .target(name: "CoreMotion", swiftSettings: moduleSettings),
        .target(name: "CoreHaptics", swiftSettings: moduleSettings),
        .executableTarget(name: "blitr", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)

package.targets.removeAll { appleProvided.contains($0.name) }
for target in package.targets {
    target.dependencies.removeAll {
        if case .byNameItem(let name, _) = $0 { return appleProvided.contains(name) }
        return false
    }
}
