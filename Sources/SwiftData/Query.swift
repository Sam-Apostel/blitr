import Foundation
import SwiftUI

// MARK: - The context in the environment

private struct ModelContextKey: EnvironmentKey {
    /// A view outside any `modelContainer(_:)` gets an empty store, as Apple's does.
    nonisolated(unsafe) static let defaultValue = ModelContext(try! ModelContainer(for: Schema([]), configurations: []))
}
extension EnvironmentValues {
    public var modelContext: ModelContext {
        get { self[ModelContextKey.self] }
        set { self[ModelContextKey.self] = newValue }
    }
}

/// The containers made by `modelContainer(for:)`. The modifier runs again on every layout pass and has to find the
/// store it made before.
@MainActor private enum MadeContainers {
    static var known: [String: ModelContainer] = [:]

    static func container(for types: [any PersistentModel.Type], inMemory: Bool, onSetup: (Result<ModelContainer, any Error>) -> Void) -> ModelContainer {
        let key = types.map { String(reflecting: $0) }.sorted().joined(separator: ",") + (inMemory ? "+memory" : "")
        if let container = known[key] { return container }
        let container = try! ModelContainer(for: Schema(types), configurations: [ModelConfiguration(isStoredInMemoryOnly: inMemory)])
        known[key] = container
        onSetup(.success(container))
        return container
    }
}

extension View {
    public func modelContainer(_ container: ModelContainer) -> some View { environment(\.modelContext, container.mainContext) }
    public func modelContext(_ modelContext: ModelContext) -> some View { environment(\.modelContext, modelContext) }
    public func modelContainer(for modelType: any PersistentModel.Type, inMemory: Bool = false, isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some View {
        modelContainer(MadeContainers.container(for: [modelType], inMemory: inMemory, onSetup: onSetup))
    }
    public func modelContainer(for modelTypes: [any PersistentModel.Type], inMemory: Bool = false, isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                               onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some View {
        modelContainer(MadeContainers.container(for: modelTypes, inMemory: inMemory, onSetup: onSetup))
    }
}
extension Scene {
    @MainActor public func modelContainer(_ container: ModelContainer) -> some Scene { environment(\.modelContext, container.mainContext) }
    @MainActor public func modelContext(_ modelContext: ModelContext) -> some Scene { environment(\.modelContext, modelContext) }
    @MainActor public func modelContainer(for modelType: any PersistentModel.Type, inMemory: Bool = false, isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                                          onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some Scene {
        modelContainer(MadeContainers.container(for: [modelType], inMemory: inMemory, onSetup: onSetup))
    }
    @MainActor public func modelContainer(for modelTypes: [any PersistentModel.Type], inMemory: Bool = false, isAutosaveEnabled: Bool = true, isUndoEnabled: Bool = false,
                                          onSetup: @escaping (Result<ModelContainer, any Error>) -> Void = { _ in }) -> some Scene {
        modelContainer(MadeContainers.container(for: modelTypes, inMemory: inMemory, onSetup: onSetup))
    }
}

// MARK: - @Query

@MainActor @preconcurrency @propertyWrapper
public struct Query<Element: PersistentModel, Result>: DynamicProperty {
    @Environment(\.modelContext) private var context
    let descriptor: FetchDescriptor<Element>
    let convert: ([Element]) -> Result

    public var wrappedValue: Result { convert((try? context.fetch(descriptor)) ?? []) }
    public var modelContext: ModelContext { context }
    public var fetchError: (any Error)? {
        do { _ = try context.fetch(descriptor); return nil } catch { return error }
    }
}

extension Query where Result == [Element] {
    public init(_ descriptor: FetchDescriptor<Element>, transaction: Transaction? = nil) {
        self.descriptor = descriptor
        convert = { $0 }
    }
    public init(_ descriptor: FetchDescriptor<Element>, animation: Animation) { self.init(descriptor) }

    public init() { self.init(FetchDescriptor<Element>()) }
    public init(animation: Animation) { self.init(FetchDescriptor<Element>()) }
    public init(transaction: Transaction) { self.init(FetchDescriptor<Element>()) }

    public init(filter: Predicate<Element>? = nil, sort descriptors: [SortDescriptor<Element>] = [], transaction: Transaction? = nil) {
        self.init(FetchDescriptor(predicate: filter, sortBy: descriptors))
    }
    public init(filter: Predicate<Element>? = nil, sort descriptors: [SortDescriptor<Element>] = [], animation: Animation) {
        self.init(FetchDescriptor(predicate: filter, sortBy: descriptors))
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value> & Sendable, order: SortOrder = .forward,
                                   transaction: Transaction? = nil) {
        self.init(FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]))
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value> & Sendable, order: SortOrder = .forward,
                                   animation: Animation) {
        self.init(FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]))
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value?> & Sendable, order: SortOrder = .forward,
                                   transaction: Transaction? = nil) {
        self.init(FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]))
    }
    public init<Value: Comparable>(filter: Predicate<Element>? = nil, sort keyPath: KeyPath<Element, Value?> & Sendable, order: SortOrder = .forward,
                                   animation: Animation) {
        self.init(FetchDescriptor(predicate: filter, sortBy: [SortDescriptor(keyPath, order: order)]))
    }
}
