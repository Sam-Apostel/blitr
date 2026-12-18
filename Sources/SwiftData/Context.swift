import Foundation
import SwiftUI
#if !canImport(Darwin)
import UIKit // Linux Foundation has no UndoManager; UIKit carries the stand-in.
#endif

public struct ModelConfiguration: Identifiable, Hashable, Sendable {
    public struct GroupContainer: Hashable, Sendable {
        let name: String?
        public static let automatic = GroupContainer(name: nil), none = GroupContainer(name: nil)
        public static func identifier(_ name: String) -> GroupContainer { GroupContainer(name: name) }
    }
    public struct CloudKitDatabase: Hashable, Sendable {
        let name: String?
        public static let automatic = CloudKitDatabase(name: nil), none = CloudKitDatabase(name: nil)
        public static func `private`(_ name: String) -> CloudKitDatabase { CloudKitDatabase(name: name) }
    }
    public let name: String
    public let isStoredInMemoryOnly: Bool
    public let allowsSave: Bool
    public let url: URL
    public let cloudKitDatabase: CloudKitDatabase
    public let groupContainer: GroupContainer
    public var id: String { url.path }

    public init(_ name: String? = nil, schema: Schema? = nil, isStoredInMemoryOnly: Bool = false, allowsSave: Bool = true,
                groupContainer: GroupContainer = .automatic, cloudKitDatabase: CloudKitDatabase = .automatic) {
        self.name = name ?? "default"
        self.isStoredInMemoryOnly = isStoredInMemoryOnly
        self.allowsSave = allowsSave
        self.groupContainer = groupContainer
        self.cloudKitDatabase = cloudKitDatabase
        url = isStoredInMemoryOnly ? URL(fileURLWithPath: "/dev/null") : Self.applicationSupport.appendingPathComponent(self.name + ".store")
    }
    public init(_ name: String? = nil, schema: Schema? = nil, url: URL, allowsSave: Bool = true, cloudKitDatabase: CloudKitDatabase = .automatic) {
        self.name = name ?? "default"
        self.url = url
        self.allowsSave = allowsSave
        self.cloudKitDatabase = cloudKitDatabase
        isStoredInMemoryOnly = false
        groupContainer = .automatic
    }
    /// `URL.applicationSupportDirectory` is missing from Linux's Foundation.
    private static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }
    @_disfavoredOverload public init(for types: any PersistentModel.Type..., isStoredInMemoryOnly: Bool = false) {
        self.init(nil, schema: nil, isStoredInMemoryOnly: isStoredInMemoryOnly)
    }
}

// Apple's SwiftData may be in the process too (other system frameworks load it on macOS), and two classes of one
// Objective-C runtime name would be taken for each other.
/// Every context of a container works on the same objects, so what one inserts another sees before a save.
#if canImport(Darwin)
@_objcRuntimeName(BlitrModelContainer)
#endif
public final class ModelContainer: @unchecked Sendable, Equatable {
    public let schema: Schema
    public let configurations: Set<ModelConfiguration>
    public let migrationPlan: (any SchemaMigrationPlan.Type)?
    let lock = NSRecursiveLock()
    var rows: [any PersistentModel] = []
    private var main: ModelContext?

    public init(for schema: Schema, migrationPlan: (any SchemaMigrationPlan.Type)? = nil, configurations: [ModelConfiguration]) throws {
        self.schema = schema
        self.migrationPlan = migrationPlan
        self.configurations = Set(configurations.isEmpty ? [ModelConfiguration()] : configurations)
    }
    public convenience init(for schema: Schema, migrationPlan: (any SchemaMigrationPlan.Type)? = nil, configurations: ModelConfiguration...) throws {
        try self.init(for: schema, migrationPlan: migrationPlan, configurations: configurations)
    }
    public convenience init(for types: any PersistentModel.Type..., migrationPlan: (any SchemaMigrationPlan.Type)? = nil, configurations: ModelConfiguration...) throws {
        try self.init(for: Schema(types), migrationPlan: migrationPlan, configurations: configurations)
    }

    @MainActor public var mainContext: ModelContext { sharedContext }
    var sharedContext: ModelContext {
        lock.withLock {
            if let main { return main }
            let context = ModelContext(self)
            main = context
            return context
        }
    }
    public func deleteAllData() { erase() }
    public func erase() {
        lock.withLock {
            for row in rows { row.__modelBacking.isDeleted = true; row.__modelBacking.context = nil }
            rows = []
        }
        _stateDidChange()
    }
    public static func == (lhs: ModelContainer, rhs: ModelContainer) -> Bool { lhs === rhs }
}

public struct FetchDescriptor<T: PersistentModel> {
    public var predicate: Predicate<T>?
    public var sortBy: [SortDescriptor<T>]
    public var fetchLimit: Int?
    public var fetchOffset: Int?
    public var includePendingChanges = true
    public var propertiesToFetch: [PartialKeyPath<T>] = []
    public var relationshipKeyPathsForPrefetching: [PartialKeyPath<T>] = []
    public init(predicate: Predicate<T>? = nil, sortBy: [SortDescriptor<T>] = []) {
        self.predicate = predicate
        self.sortBy = sortBy
    }
}

#if canImport(Darwin)
@_objcRuntimeName(BlitrModelContext)
#endif
public final class ModelContext: Equatable, CustomDebugStringConvertible {
    public static let willSave = Notification.Name("ModelContextWillSave")
    public static let didSave = Notification.Name("ModelContextDidSave")
    public enum NotificationKey: String { case queryGeneration, invalidatedAllIdentifiers, insertedIdentifiers, updatedIdentifiers, deletedIdentifiers }

    public let container: ModelContainer
    public var autosaveEnabled = true
    public var undoManager: UndoManager?
    private var inserted: [any PersistentModel] = []
    private var deleted: [(index: Int, model: any PersistentModel)] = []

    public init(_ container: ModelContainer) { self.container = container }
    public static func == (lhs: ModelContext, rhs: ModelContext) -> Bool { lhs === rhs }
    public var debugDescription: String { "ModelContext(\(container.rows.count) models)" }

    public var hasChanges: Bool { !inserted.isEmpty || !deleted.isEmpty }
    public var insertedModelsArray: [any PersistentModel] { inserted }
    public var deletedModelsArray: [any PersistentModel] { deleted.map(\.model) }
    public var changedModelsArray: [any PersistentModel] { [] }
    func isPending(_ model: any PersistentModel) -> Bool { inserted.contains { $0 === model } }

    public func insert<T: PersistentModel>(_ model: T) { insertAny(model) }

    func insertAny(_ model: any PersistentModel) {
        container.lock.withLock {
            guard !container.rows.contains(where: { $0 === model }) else { return }
            let backing = model.__modelBacking
            backing.context = self
            backing.isDeleted = false
            container.rows.append(model)
            inserted.append(model)
            mergeUnique(model)
            // Set in the initializer, before anything could follow.
            for property in ModelTypes.properties(of: type(of: model)) where property.destination != nil { connect(model, property, from: []) }
        }
        _stateDidChange()
    }

    /// Inserting a model with the unique value of another one updates that one: the new one takes its place.
    private func mergeUnique(_ model: any PersistentModel) {
        let type = type(of: model)
        let properties = ModelTypes.properties(of: type)
        let groups = properties.filter(\.isUnique).map { [$0] } + type.__modelUniques.map { names in properties.filter { names.contains($0.name) } }
        for group in groups where !group.isEmpty {
            func key(_ m: any PersistentModel) -> [AnyHashable?] { group.map { $0.get(m) as? AnyHashable } }
            let own = key(model)
            guard let index = container.rows.firstIndex(where: { $0 !== model && Swift.type(of: $0) == type && key($0) == own }) else { continue }
            let replaced = container.rows[index]
            container.rows.removeAll { $0 === model }
            container.rows[index] = model
            inserted.removeAll { $0 === replaced }
            replaced.__modelBacking.context = nil
            replaced.__modelBacking.isDeleted = true
        }
    }

    public func delete<T: PersistentModel>(_ model: T) { deleteAny(model) }

    private func deleteAny(_ model: any PersistentModel) {
        container.lock.withLock {
            guard let index = container.rows.firstIndex(where: { $0 === model }) else { return }
            container.rows.remove(at: index)
            if inserted.contains(where: { $0 === model }) { inserted.removeAll { $0 === model } } else { deleted.append((index, model)) }
            model.__modelBacking.isDeleted = true
            for property in ModelTypes.properties(of: type(of: model)) where property.destination != nil {
                let related = property.models(of: model)
                if property.deleteRule == .cascade { related.forEach(deleteAny) }
                if property.deleteRule == .nullify, let inverse = ModelTypes.inverse(of: property, in: type(of: model)) {
                    for other in related { inverse.setModels(other, inverse.models(of: other).filter { $0 !== model }) }
                }
            }
        }
        _stateDidChange()
    }

    public func delete<T: PersistentModel>(model: T.Type, where predicate: Predicate<T>? = nil, includeSubclasses: Bool = true) throws {
        for row in try fetch(FetchDescriptor(predicate: predicate)) { deleteAny(row) }
    }

    public func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        var rows = container.lock.withLock { container.rows }.compactMap { $0 as? T }
        if let predicate = descriptor.predicate { rows = try rows.filter { try predicate.evaluate($0) } }
        if !descriptor.sortBy.isEmpty { rows.sort(using: descriptor.sortBy) }
        if let offset = descriptor.fetchOffset { rows.removeFirst(min(offset, rows.count)) }
        // Zero means no limit, as in Core Data.
        if let limit = descriptor.fetchLimit, limit > 0 { rows = Array(rows.prefix(limit)) }
        return rows
    }
    public func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, batchSize: Int) throws -> [T] { try fetch(descriptor) }
    public func fetchCount<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> Int { try fetch(descriptor).count }
    public func fetchIdentifiers<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [PersistentIdentifier] {
        try fetch(descriptor).map(\.persistentModelID)
    }
    public func enumerate<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, batchSize: Int = 5000, allowEscapingMutations: Bool = false,
                                              block: (T) throws -> Void) throws {
        for row in try fetch(descriptor) { try block(row) }
    }
    public func registeredModel<T: PersistentModel>(for id: PersistentIdentifier) -> T? {
        container.lock.withLock { container.rows }.first { $0.persistentModelID == id } as? T
    }
    public func model(for id: PersistentIdentifier) -> any PersistentModel {
        guard let row = container.lock.withLock({ container.rows }).first(where: { $0.persistentModelID == id }) else {
            fatalError("No model with \(id) in this ModelContext")
        }
        return row
    }

    public func save() throws {
        guard hasChanges else { return }
        NotificationCenter.default.post(name: Self.willSave, object: self)
        // A unique value may have been set after the insertion.
        container.lock.withLock { for model in inserted { mergeUnique(model) } }
        inserted = []
        deleted = []
        NotificationCenter.default.post(name: Self.didSave, object: self)
        _stateDidChange()
    }
    public func rollback() {
        container.lock.withLock {
            for model in inserted { container.rows.removeAll { $0 === model }; model.__modelBacking.context = nil }
            for (index, model) in deleted.reversed() {
                container.rows.insert(model, at: min(index, container.rows.count))
                model.__modelBacking.isDeleted = false
            }
            inserted = []
            deleted = []
        }
        _stateDidChange()
    }
    public func transaction(block: () throws -> Void) throws { try block(); try save() }
    public func processPendingChanges() {}
}

// MARK: - Actors

public protocol ModelExecutor: Executor {
    var modelContext: ModelContext { get }
}
public protocol SerialModelExecutor: ModelExecutor, SerialExecutor {}

#if canImport(Darwin)
@_objcRuntimeName(BlitrDefaultSerialModelExecutor)
#endif
public final class DefaultSerialModelExecutor: SerialModelExecutor, @unchecked Sendable {
    public let modelContext: ModelContext
    private let queue = DispatchQueue(label: "blitr.model-actor")
    public init(modelContext: ModelContext) { self.modelContext = modelContext }
    public func enqueue(_ job: UnownedJob) {
        let executor = asUnownedSerialExecutor()
        queue.async { job.runSynchronously(on: executor) }
    }
    public func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
}

/// An actor marked `@ModelActor`.
public protocol ModelActor: Actor {
    nonisolated var modelContainer: ModelContainer { get }
    nonisolated var modelExecutor: any ModelExecutor { get }
}
extension ModelActor {
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        guard let executor = modelExecutor as? any SerialModelExecutor else { fatalError("A model actor needs a serial executor") }
        return executor.asUnownedSerialExecutor()
    }
    public var modelContext: ModelContext { modelExecutor.modelContext }
    public subscript<T: PersistentModel>(id: PersistentIdentifier, as type: T.Type) -> T? { modelContext.registeredModel(for: id) }
}
