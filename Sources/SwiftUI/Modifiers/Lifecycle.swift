// onAppear / task / onChange. A screenshot is one frame, but views commonly set up their
// state in these hooks, so they run once and the tree is resolved again afterwards.

struct LifecycleModifier: ViewModifier, PrimitiveModifier {
    let key: String
    let action: @MainActor (Runtime) -> Void
    func resolve(content: ModifierContent, _ ctx: ResolveContext, into out: inout [Node]) {
        let identity = ctx.path.appending(key)
        if ctx.runtime.performedActions.insert(identity).inserted {
            let runtime = ctx.runtime
            let action = self.action
            runtime.pendingActions.append { action(runtime) }
        }
        // Content resolves under this modifier's key so stacked lifecycle modifiers get distinct identities.
        content.resolve(ctx.child(key), into: &out)
    }
}


extension View {
    public func onAppear(perform action: (() -> Void)? = nil) -> some View {
        modifier(LifecycleModifier(key: "onAppear") { _ in action?() })
    }
    public func onDisappear(perform action: (() -> Void)? = nil) -> some View { self }

    /// Async work is started and given a short time budget (see `RenderConfiguration.taskTimeout`);
    /// whatever state it has produced by then is what gets rendered. `Task.sleep` runs on a virtual
    /// clock meanwhile (`_RenderClock`), so delays within the settle time pass at once.
    public func task(priority: TaskPriority = .userInitiated, _ action: @escaping @isolated(any) @Sendable () async -> Void) -> some View {
        modifier(LifecycleModifier(key: "task") { runtime in runtime.start(action) })
    }
    public func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated, _ action: @escaping @isolated(any) @Sendable () async -> Void) -> some View {
        modifier(LifecycleModifier(key: "task") { runtime in runtime.start(action) })
    }

    public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (V, V) -> Void) -> some View {
        modifier(OnChangeModifier(value: value, initial: initial, action: action))
    }
    public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(OnChangeModifier(value: value, initial: initial) { _, _ in action() })
    }
    @_disfavoredOverload
    public func onChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        modifier(OnChangeModifier(value: value, initial: false, runsInitially: false) { _, new in action(new) })
    }
}

/// `onChange`: the `initial` call runs once like `onAppear`. A value that differs from the previous pass
/// (state set in `onAppear` or `.task`, focus moving, a simulated press) calls the action with old and new.
final class OnChangeBox<V> {
    var value: V
    init(_ value: V) { self.value = value }
}

struct OnChangeModifier<V: Equatable>: ViewModifier, PrimitiveModifier {
    let value: V
    let initial: Bool
    var runsInitially = true
    let action: (V, V) -> Void

    func resolve(content: ModifierContent, _ ctx: ResolveContext, into out: inout [Node]) {
        let identity = ctx.path.appending("onChange")
        let runtime = ctx.runtime
        let value = self.value, action = self.action, initial = self.initial
        if runsInitially, runtime.performedActions.insert(identity).inserted {
            runtime.pendingActions.append { if initial { action(value, value) } }
        }
        if let box = runtime.changeValues[identity] as? OnChangeBox<V> {
            if box.value != value {
                let old = box.value
                box.value = value
                runtime.pendingActions.append { action(old, value) }
            }
        } else {
            runtime.changeValues[identity] = OnChangeBox(value)
        }
        content.resolve(ctx.child("onChange"), into: &out)
    }
}

extension Runtime {
    func start(_ action: @escaping @isolated(any) @Sendable () async -> Void) {
        runningTasks += 1
        startedTasks += 1
        let owner = startedTasks
        Task { @MainActor in
            await _RenderClock.$owner.withValue(owner) { await action() }
            self.runningTasks -= 1
            self.needsAnotherPass = true
        }
    }

    /// Lets started tasks run on the main actor until they finish or the time is spent. When every
    /// remaining task is asleep on the virtual clock, the clock moves on to the next wake-up within the
    /// settle time; a task asleep past it is waiting for later, as on a device, and is not reported.
    /// The clock moves on for every sleeping task, also one started with `Task { }` from `onAppear`, `onChange` or
    /// a button. Whether such a task still has work to do cannot be known, so it gets a few turns after each wake-up.
    func drainTasks() {
        // Work queued on the main queue (Combine's `receive(on: DispatchQueue.main)`, `DispatchQueue.main.async`
        // from onAppear) runs before the next pass decides whether anything changed.
        // A few turns, so work that queues more work (a delegate callback that asks for a location) runs too.
        for _ in 0..<4 { RunLoop.main.run(mode: .default, before: Date()) }
        let clock = _RenderClock.shared
        guard runningTasks > 0 || clock.hasSleeperDue else { return }
        let deadline = Date().addingTimeInterval(config.taskTimeout)
        while runningTasks > 0 || clock.hasSleeperDue, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002))
            guard clock.sleepingOwners >= runningTasks else { continue }
            if clock.advance() {
                needsAnotherPass = true
                // The task that woke runs, and sleeps again if it has more to wait for.
                for _ in 0..<2 { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.002)) }
            } else if runningTasks > 0 {
                break
            }
        }
        if runningTasks > clock.sleepingOwners {
            warn("A .task did not finish within \(AnimationDefaults.format(config.taskTimeout))s (--task-timeout); rendering the state reached so far")
        }
    }
}

// MARK: - Enabled state (shared by every control)

enum IsEnabledKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    public var isEnabled: Bool {
        get { self[IsEnabledKey.self] }
        set { self[IsEnabledKey.self] = newValue }
    }
}

extension View {
    public func disabled(_ disabled: Bool) -> some View { env { if disabled { $0.isEnabled = false } } }
}
