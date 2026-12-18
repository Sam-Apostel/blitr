// @AppStorage reads and writes UserDefaults, which a render keeps to itself and starts empty (BlitrFoundation's
// RenderDefaults.swift). @SceneStorage values live in an in-memory table keyed by the storage key.

/// How a value is kept in UserDefaults: the property list types as they are, an enum as its raw value, a URL the
/// way `UserDefaults.set(_: URL?, forKey:)` archives it.
struct StorageCoding<Value> {
    var read: (UserDefaults, String) -> Value?
    var write: (UserDefaults, String, Value) -> Void

    static func plain(_ fallback: Value) -> StorageCoding {
        StorageCoding(read: { defaults, key in defaults.object(forKey: key).map { storedValue($0, fallback) } },
                      write: { defaults, key, value in defaults.set(value, forKey: key) })
    }
    /// Optional values: nil removes the key.
    static func optional<Wrapped>(_ wrapped: StorageCoding<Wrapped>) -> StorageCoding where Value == Wrapped? {
        StorageCoding(read: { .some(wrapped.read($0, $1)) },
                      write: { if let value = $2 { wrapped.write($0, $1, value) } else { $0.removeObject(forKey: $1) } })
    }
    static func raw<Raw>(_ fallback: Raw) -> StorageCoding where Value: RawRepresentable, Value.RawValue == Raw {
        StorageCoding(read: { defaults, key in
            defaults.object(forKey: key).flatMap { Value(rawValue: storedValue($0, fallback)) }
        }, write: { $0.set($2.rawValue, forKey: $1) })
    }
    static func url() -> StorageCoding where Value == URL {
        StorageCoding(read: { defaults, key in
            // A launch argument is text, which `url(forKey:)` would read as a file path.
            if let text = defaults.string(forKey: key), let url = URL(string: text), url.scheme != nil { return url }
            return defaults.url(forKey: key)
        }, write: { defaults, key, url in
            #if canImport(Darwin)
            defaults.set(url, forKey: key)
            #else
            // Foundation on Linux keeps only a URL's path (https://www.example.com/start reads back as file:///start).
            defaults.set(url.isFileURL ? url.path : url.absoluteString, forKey: key)
            #endif
        })
    }
}

@propertyWrapper
public struct AppStorage<Value>: DynamicProperty, InstallableProperty {
    let key: String
    let defaultValue: Value
    let store: UserDefaults?
    let coding: StorageCoding<Value>
    /// The store of the environment (`defaultAppStorage(_:)`), known once the view is installed.
    final class Box { var store: UserDefaults? }
    let box = Box()

    init(key: String, defaultValue: Value, store: UserDefaults? = nil, coding: StorageCoding<Value>? = nil) {
        self.key = key
        self.defaultValue = defaultValue
        self.store = store
        self.coding = coding ?? .plain(defaultValue)
    }

    @MainActor func install(_ ic: inout InstallContext) {
        box.store = ic.ctx.env.defaultAppStorageStore
        CompatStore.shared.observeDefaults()
    }

    private var defaults: UserDefaults { store ?? box.store ?? .standard }

    public var wrappedValue: Value {
        get { coding.read(defaults, key) ?? defaultValue }
        nonmutating set {
            coding.write(defaults, key, newValue)
            CompatStore.markChanged()
        }
    }
    public var projectedValue: Binding<Value> {
        let key = self.key, fallback = defaultValue, coding = self.coding, defaults = self.defaults
        return Binding(get: { coding.read(defaults, key) ?? fallback },
                       set: { coding.write(defaults, key, $0); CompatStore.markChanged() })
    }
}

/// A stored value as `Value`. Values from the launch arguments are strings, read as UserDefaults reads them:
/// "YES"/"true"/"1" for a Bool, numbers for Int and Double, a URL string for URL.
func storedValue<Value>(_ raw: Any?, _ fallback: Value) -> Value {
    if let value = raw as? Value { return value }
    guard let text = raw as? String else { return fallback }
    let converted: Any?
    switch fallback {
    case is Bool, is Bool?: converted = ["yes", "true", "1"].contains(text.lowercased())
    case is Int, is Int?: converted = Int(text)
    case is Double, is Double?: converted = Double(text)
    case is URL, is URL?: converted = URL(string: text)
    default: converted = nil
    }
    return (converted as? Value) ?? fallback
}

extension AppStorage {
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Bool { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Int { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Double { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == String { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == URL { self.init(key: key, defaultValue: wrappedValue, store: store, coding: .url()) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Data { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value == Date { self.init(key: key, defaultValue: wrappedValue, store: store) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == Int { self.init(key: key, defaultValue: wrappedValue, store: store, coding: .raw(0)) }
    public init(wrappedValue: Value, _ key: String, store: UserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == String { self.init(key: key, defaultValue: wrappedValue, store: store, coding: .raw("")) }

    public init(_ key: String, store: UserDefaults? = nil) where Value == Bool? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(false))) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == Int? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(0))) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == Double? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(0))) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == String? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(""))) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == URL? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.url())) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == Data? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(Data()))) }
    public init(_ key: String, store: UserDefaults? = nil) where Value == Date? { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.plain(Date.distantPast))) }
    public init<R: RawRepresentable>(_ key: String, store: UserDefaults? = nil) where Value == R?, R.RawValue == Int { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.raw(0))) }
    public init<R: RawRepresentable>(_ key: String, store: UserDefaults? = nil) where Value == R?, R.RawValue == String { self.init(key: key, defaultValue: nil, store: store, coding: .optional(.raw(""))) }
}

@propertyWrapper
public struct SceneStorage<Value>: DynamicProperty {
    let key: String
    let defaultValue: Value

    init(key: String, defaultValue: Value) {
        self.key = "scene:" + key
        self.defaultValue = defaultValue
    }

    public var wrappedValue: Value {
        get { (CompatStore.shared.defaults[key] as? Value) ?? defaultValue }
        nonmutating set {
            CompatStore.shared.defaults[key] = newValue
            CompatStore.markChanged()
        }
    }
    public var projectedValue: Binding<Value> {
        let key = self.key, fallback = defaultValue
        return Binding(get: { (CompatStore.shared.defaults[key] as? Value) ?? fallback },
                       set: { CompatStore.shared.defaults[key] = $0; CompatStore.markChanged() })
    }
}

extension SceneStorage {
    public init(wrappedValue: Value, _ key: String) where Value == Bool { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value == Int { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value == Double { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value == String { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value == URL { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value == Data { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue == Int { self.init(key: key, defaultValue: wrappedValue) }
    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue == String { self.init(key: key, defaultValue: wrappedValue) }

    public init(_ key: String) where Value == Bool? { self.init(key: key, defaultValue: nil) }
    public init(_ key: String) where Value == Int? { self.init(key: key, defaultValue: nil) }
    public init(_ key: String) where Value == Double? { self.init(key: key, defaultValue: nil) }
    public init(_ key: String) where Value == String? { self.init(key: key, defaultValue: nil) }
    public init(_ key: String) where Value == URL? { self.init(key: key, defaultValue: nil) }
    public init(_ key: String) where Value == Data? { self.init(key: key, defaultValue: nil) }
}
