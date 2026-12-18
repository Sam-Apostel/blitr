import Foundation

// UserDefaults for code that runs while a frame is rendered.
//
// A render is an app's first launch: its defaults are empty apart from its launch arguments and whatever it
// registers, and nothing it writes outlives the frame. Foundation's defaults would instead belong to the program
// doing the rendering, one preferences file shared by every app rendered on the machine, so one render would see
// what another left behind.

public enum _RenderDefaults {
    /// Gives the process defaults of its own, kept in memory. Called before any app code runs.
    public static func isolate() {
        #if canImport(Darwin)
        MemoryDefaults.install()
        #else
        // Foundation on Linux keeps preferences in files under the configuration directory, read on first use.
        let directory = NSTemporaryDirectory() + "/blitr-defaults-\(ProcessInfo.processInfo.processIdentifier)"
        setenv("XDG_CONFIG_HOME", directory, 1)
        #endif
    }
}

#if canImport(Darwin)
import ObjectiveC

/// Replaces the methods of NSUserDefaults that reach the preferences system; its other accessors
/// (`string(forKey:)`, `set(_: Int, forKey:)`, ...) are written in terms of these. Values are kept per suite: the standard defaults and
/// each `UserDefaults(suiteName:)` (an app group) have their own.
private enum MemoryDefaults {
    nonisolated(unsafe) static var installed = false
    nonisolated(unsafe) static var suites: [String: [String: Any]] = [:]
    static let lock = NSRecursiveLock()
    nonisolated(unsafe) static var suiteKey: UInt8 = 0

    static func suite(of defaults: UserDefaults) -> String {
        objc_getAssociatedObject(defaults, &suiteKey) as? String ?? ""
    }

    /// In Foundation's order: the launch arguments, what was set, what was registered. The system's own settings
    /// (AppleLanguages and the like) come last, from the host.
    static func value(_ key: String, in defaults: UserDefaults, system: (String) -> Any?) -> Any? {
        if let argument = defaults.volatileDomain(forName: UserDefaults.argumentDomain)[key] { return argument }
        if let set = lock.withLock({ suites[suite(of: defaults)]?[key] }) { return set }
        if let registered = defaults.volatileDomain(forName: UserDefaults.registrationDomain)[key] { return registered }
        return key.hasPrefix("Apple") || key.hasPrefix("NS") ? system(key) : nil
    }

    static func change(_ key: String, to value: Any?, in defaults: UserDefaults) {
        defaults.willChangeValue(forKey: key)
        lock.withLock { suites[suite(of: defaults), default: [:]][key] = value }
        defaults.didChangeValue(forKey: key)
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
    }

    static func replace<Block>(_ name: String, _ make: (IMP, Selector) -> Block) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(UserDefaults.self, selector) else { return }
        method_setImplementation(method, imp_implementationWithBlock(make(method_getImplementation(method), selector)))
    }

    static func install() {
        guard !installed else { return }
        installed = true
        replace("objectForKey:") { original, selector in
            typealias Original = @convention(c) (UserDefaults, Selector, NSString) -> AnyObject?
            let host = unsafeBitCast(original, to: Original.self)
            let block: @convention(block) (UserDefaults, NSString) -> AnyObject? = { defaults, key in
                value(key as String, in: defaults) { host(defaults, selector, $0 as NSString) } as AnyObject?
            }
            return block
        }
        // The number accessors read the preferences directly, without asking for the object. Text is converted as
        // Foundation does: "YES", "true" and "1" for a Bool, the leading number for the others.
        replace("boolForKey:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Bool = { ($0.object(forKey: $1 as String) as? NSNumber)?.boolValue
                ?? ($0.object(forKey: $1 as String) as? NSString)?.boolValue ?? false }
            return block
        }
        replace("integerForKey:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Int = { ($0.object(forKey: $1 as String) as? NSNumber)?.intValue
                ?? ($0.object(forKey: $1 as String) as? NSString)?.integerValue ?? 0 }
            return block
        }
        replace("floatForKey:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Float = { ($0.object(forKey: $1 as String) as? NSNumber)?.floatValue
                ?? ($0.object(forKey: $1 as String) as? NSString)?.floatValue ?? 0 }
            return block
        }
        replace("doubleForKey:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Double = { ($0.object(forKey: $1 as String) as? NSNumber)?.doubleValue
                ?? ($0.object(forKey: $1 as String) as? NSString)?.doubleValue ?? 0 }
            return block
        }
        replace("setObject:forKey:") { _, _ in
            let block: @convention(block) (UserDefaults, AnyObject?, NSString) -> Void = { defaults, value, key in
                // Foundation stores a copy, so a mutable array changed afterwards does not change the stored one.
                change(key as String, to: (value as? NSCopying)?.copy(with: nil) ?? value, in: defaults)
            }
            return block
        }
        replace("removeObjectForKey:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Void = { change($1 as String, to: nil, in: $0) }
            return block
        }
        replace("dictionaryRepresentation") { _, _ in
            let block: @convention(block) (UserDefaults) -> NSDictionary = { defaults in
                var all = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
                all.merge(lock.withLock { suites[suite(of: defaults)] ?? [:] }) { $1 }
                all.merge(defaults.volatileDomain(forName: UserDefaults.argumentDomain)) { $1 }
                return all as NSDictionary
            }
            return block
        }
        replace("synchronize") { _, _ in
            let block: @convention(block) (UserDefaults) -> Bool = { _ in true }
            return block
        }
        // `removePersistentDomain(forName: Bundle.main.bundleIdentifier!)` is how an app clears its defaults. Any name
        // that is not an opened suite means the app's own domain.
        func domain(_ name: NSString) -> String { lock.withLock { suites[name as String] != nil } ? name as String : "" }
        replace("persistentDomainForName:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> NSDictionary? = { _, name in
                lock.withLock { suites[domain(name)] }.map { $0 as NSDictionary }
            }
            return block
        }
        replace("setPersistentDomain:forName:") { _, _ in
            let block: @convention(block) (UserDefaults, NSDictionary, NSString) -> Void = { defaults, values, name in
                lock.withLock { suites[domain(name)] = values as? [String: Any] ?? [:] }
                NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
            }
            return block
        }
        replace("removePersistentDomainForName:") { _, _ in
            let block: @convention(block) (UserDefaults, NSString) -> Void = { defaults, name in
                lock.withLock { suites[domain(name)] = [:] }
                NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: defaults)
            }
            return block
        }
        replace("initWithSuiteName:") { original, selector in
            // An initializer takes over the object it is sent to and returns one it owns, so neither is retained here.
            typealias Original = @convention(c) (Unmanaged<AnyObject>, Selector, NSString?) -> Unmanaged<AnyObject>?
            let host = unsafeBitCast(original, to: Original.self)
            let block: @convention(block) (Unmanaged<AnyObject>, NSString?) -> Unmanaged<AnyObject>? = { receiver, name in
                let result = host(receiver, selector, name)
                if let name, let defaults = result?.takeUnretainedValue() {
                    objc_setAssociatedObject(defaults, &suiteKey, name as String, .OBJC_ASSOCIATION_COPY_NONATOMIC)
                    lock.withLock { if suites[name as String] == nil { suites[name as String] = [:] } }
                }
                return result
            }
            return block
        }
    }
}
#endif
