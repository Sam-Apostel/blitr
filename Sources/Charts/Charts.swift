// `import Charts`: the marks, scales and axes compile; a `Chart` is drawn as a placeholder of its size, with a warning.
import Foundation
@_exported import SwiftUI

// MARK: - Plottable values

public protocol Plottable {}
extension Double: Plottable {}
extension Float: Plottable {}
extension CGFloat: Plottable {}
extension Int: Plottable {}
extension String: Plottable {}
extension Date: Plottable {}
extension Decimal: Plottable {}
extension Plottable where Self: RawRepresentable, RawValue: Plottable {}

public struct PlottableValue<Value: Plottable> {
    public static func value(_ label: LocalizedStringKey, _ value: Value) -> PlottableValue { PlottableValue() }
    @_disfavoredOverload public static func value<S: StringProtocol>(_ label: S, _ value: Value) -> PlottableValue { PlottableValue() }
    public static func value(_ label: Text, _ value: Value) -> PlottableValue { PlottableValue() }
    public static func value(_ label: LocalizedStringKey, _ range: Range<Value>) -> PlottableValue where Value: Comparable { PlottableValue() }
}
extension PlottableValue where Value == Date {
    public static func value(_ label: LocalizedStringKey, _ value: Date, unit: Calendar.Component, calendar: Calendar = .current) -> PlottableValue { PlottableValue() }
    @_disfavoredOverload
    public static func value<S: StringProtocol>(_ label: S, _ value: Date, unit: Calendar.Component, calendar: Calendar = .current) -> PlottableValue { PlottableValue() }
}

public struct MarkDimension: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, Sendable {
    public init(integerLiteral value: Int) {}
    public init(floatLiteral value: Double) {}
    init() {}
    public static var automatic: MarkDimension { MarkDimension() }
    public static func fixed(_ value: CGFloat) -> MarkDimension { MarkDimension() }
    public static func ratio(_ value: CGFloat) -> MarkDimension { MarkDimension() }
    public static func inset(_ value: CGFloat) -> MarkDimension { MarkDimension() }
}
public struct MarkStackingMethod: Sendable {
    public static let standard = Self(), normalized = Self(), center = Self(), unstacked = Self()
}
public struct InterpolationMethod: Sendable {
    public static let linear = Self(), monotone = Self(), catmullRom = Self(), cardinal = Self(), stepStart = Self(), stepCenter = Self(), stepEnd = Self()
    public static func catmullRom(alpha: CGFloat) -> Self { Self() }
    public static func cardinal(tension: CGFloat) -> Self { Self() }
}
public struct AnnotationPosition: Sendable {
    public static let automatic = Self(), overlay = Self(), top = Self(), bottom = Self(), leading = Self(), trailing = Self()
    public static let topLeading = Self(), topTrailing = Self(), bottomLeading = Self(), bottomTrailing = Self()
}
public struct AnnotationContext { public let targetSize: CGSize }
public struct BasicChartSymbolShape: Sendable {
    public static let circle = Self(), square = Self(), triangle = Self(), diamond = Self(), pentagon = Self(), plus = Self(), cross = Self(), asterisk = Self()
}

// MARK: - Content

@MainActor @preconcurrency
public protocol ChartContent {
    associatedtype Body: ChartContent
    @ChartContentBuilder var body: Self.Body { get }
}
extension Never: ChartContent {}
extension ChartContent where Body == Never {
    public var body: Never { fatalError("\(Self.self) is a primitive mark and has no body") }
}
/// Content whose parts are not kept: nothing of a chart is drawn.
public struct _ChartParts: ChartContent {
    public typealias Body = Never
    nonisolated init() {}
}
extension ForEach: ChartContent where Content: ChartContent {
    public init(_ data: Data, @ChartContentBuilder content: @escaping (Data.Element) -> Content) where Data.Element: Identifiable, ID == Data.Element.ID {
        self.init(_data: data, id: \.id, content: content)
    }
    public init(_ data: Data, id: KeyPath<Data.Element, ID>, @ChartContentBuilder content: @escaping (Data.Element) -> Content) {
        self.init(_data: data, id: id, content: content)
    }
}
extension Optional: ChartContent where Wrapped: ChartContent {}

@resultBuilder
public struct ChartContentBuilder {
    public static func buildBlock() -> _ChartParts { _ChartParts() }
    public static func buildBlock<Content: ChartContent>(_ content: Content) -> Content { content }
    public static func buildBlock<each Content: ChartContent>(_ content: repeat each Content) -> _ChartParts { _ChartParts() }
    public static func buildIf<Content: ChartContent>(_ content: Content?) -> Content? { content }
    public static func buildEither<Content: ChartContent>(first content: Content) -> _ChartParts { _ChartParts() }
    public static func buildEither<Content: ChartContent>(second content: Content) -> _ChartParts { _ChartParts() }
    public static func buildLimitedAvailability<Content: ChartContent>(_ content: Content) -> _ChartParts { _ChartParts() }
}

public struct BarMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>, width: MarkDimension = .automatic, height: MarkDimension = .automatic, stacking: MarkStackingMethod = .standard) {}
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, yStart: PlottableValue<Y>, yEnd: PlottableValue<Y>, width: MarkDimension = .automatic) {}
    public init<X: Plottable, Y: Plottable>(xStart: PlottableValue<X>, xEnd: PlottableValue<X>, y: PlottableValue<Y>, height: MarkDimension = .automatic) {}
    public init<X: Plottable>(x: PlottableValue<X>, yStart: CGFloat? = nil, yEnd: CGFloat? = nil, width: MarkDimension = .automatic, stacking: MarkStackingMethod = .standard) {}
}
public struct LineMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>) {}
    public init<X: Plottable, Y: Plottable, S: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>, series: PlottableValue<S>) {}
}
public struct PointMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>) {}
}
public struct AreaMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>, stacking: MarkStackingMethod = .standard) {}
    public init<X: Plottable, Y: Plottable, S: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>, series: PlottableValue<S>, stacking: MarkStackingMethod = .standard) {}
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, yStart: PlottableValue<Y>, yEnd: PlottableValue<Y>) {}
}
public struct RuleMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable>(x: PlottableValue<X>, yStart: CGFloat? = nil, yEnd: CGFloat? = nil) {}
    public init<Y: Plottable>(xStart: CGFloat? = nil, xEnd: CGFloat? = nil, y: PlottableValue<Y>) {}
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, yStart: PlottableValue<Y>, yEnd: PlottableValue<Y>) {}
    public init<X: Plottable, Y: Plottable>(xStart: PlottableValue<X>, xEnd: PlottableValue<X>, y: PlottableValue<Y>) {}
}
public struct RectangleMark: ChartContent {
    public typealias Body = Never
    public init<X: Plottable, Y: Plottable>(x: PlottableValue<X>, y: PlottableValue<Y>, width: MarkDimension = .automatic, height: MarkDimension = .automatic) {}
    public init<X: Plottable, Y: Plottable>(xStart: PlottableValue<X>, xEnd: PlottableValue<X>, yStart: PlottableValue<Y>, yEnd: PlottableValue<Y>) {}
}
public struct SectorMark: ChartContent {
    public typealias Body = Never
    public init<V: Plottable>(angle: PlottableValue<V>, innerRadius: MarkDimension = .automatic, outerRadius: MarkDimension = .automatic, angularInset: CGFloat? = nil) {}
}

extension ChartContent {
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> some ChartContent { self }
    public func foregroundStyle<V: Plottable>(by value: PlottableValue<V>) -> some ChartContent { self }
    public func opacity(_ opacity: Double) -> some ChartContent { self }
    public func cornerRadius(_ radius: CGFloat, style: RoundedCornerStyle = .continuous) -> some ChartContent { self }
    public func lineStyle(_ style: StrokeStyle) -> some ChartContent { self }
    public func interpolationMethod(_ method: InterpolationMethod) -> some ChartContent { self }
    public func symbol(_ symbol: BasicChartSymbolShape) -> some ChartContent { self }
    public func symbol<V: Plottable>(by value: PlottableValue<V>) -> some ChartContent { self }
    public func symbol<V: View>(@ViewBuilder symbol: () -> V) -> some ChartContent { self }
    public func symbolSize(_ area: CGFloat) -> some ChartContent { self }
    public func symbolSize(_ size: CGSize) -> some ChartContent { self }
    public func position<V: Plottable>(by value: PlottableValue<V>) -> some ChartContent { self }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some ChartContent { self }
    public func zIndex(_ value: Double) -> some ChartContent { self }
    public func annotation<C: View>(position: AnnotationPosition = .automatic, alignment: Alignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) -> some ChartContent { self }
    public func accessibilityLabel(_ label: Text) -> some ChartContent { self }
    public func accessibilityLabel<S: StringProtocol>(_ label: S) -> some ChartContent { self }
    public func accessibilityValue<S: StringProtocol>(_ value: S) -> some ChartContent { self }
    public func accessibilityHidden(_ hidden: Bool) -> some ChartContent { self }
}

public struct Chart<Content: ChartContent>: View {
    public init(@ChartContentBuilder content: () -> Content) {}
    public init<Data: RandomAccessCollection, C: ChartContent>(_ data: Data, @ChartContentBuilder content: @escaping (Data.Element) -> C)
        where Content == ForEach<Data, Data.Element.ID, C>, Data.Element: Identifiable {}
    public init<Data: RandomAccessCollection, ID: Hashable, C: ChartContent>(_ data: Data, id: KeyPath<Data.Element, ID>, @ChartContentBuilder content: @escaping (Data.Element) -> C)
        where Content == ForEach<Data, ID, C> {}

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.12))
            VStack(spacing: 6) {
                Image(systemName: "chart.bar.fill").font(.title2)
                Text(verbatim: "Chart").font(.footnote)
            }
            .foregroundStyle(.secondary)
        }
        .onAppear { ShimDiagnostics.warn("Chart (Swift Charts) cannot be drawn here; showing a placeholder") }
    }
}

// MARK: - Axes

public struct AxisMarkValues: Sendable {
    public static var automatic: Self { Self() }
    public static func automatic(desiredCount: Int? = nil, roundLowerBound: Bool? = nil, roundUpperBound: Bool? = nil) -> Self { Self() }
    public static func stride(by stepSize: Double) -> Self { Self() }
    public static func stride(by component: Calendar.Component, count: Int = 1, calendar: Calendar? = nil) -> Self { Self() }
}
public struct AxisMarkPosition: Sendable {
    public static let automatic = Self(), leading = Self(), trailing = Self(), top = Self(), bottom = Self()
}
public struct AxisValue {
    public let index: Int
    public let count: Int
    public func `as`<P: Plottable>(_ type: P.Type) -> P? { nil }
}
public protocol AxisMark {}
public protocol AxisContent {}
public struct _AxisParts: AxisMark, AxisContent {}
@resultBuilder public struct AxisMarkBuilder {
    public static func buildBlock<each M: AxisMark>(_ marks: repeat each M) -> _AxisParts { _AxisParts() }
    public static func buildIf<M: AxisMark>(_ mark: M?) -> _AxisParts { _AxisParts() }
    public static func buildEither<M: AxisMark>(first mark: M) -> _AxisParts { _AxisParts() }
    public static func buildEither<M: AxisMark>(second mark: M) -> _AxisParts { _AxisParts() }
}
@resultBuilder public struct AxisContentBuilder {
    public static func buildBlock<each C: AxisContent>(_ content: repeat each C) -> _AxisParts { _AxisParts() }
    public static func buildIf<C: AxisContent>(_ content: C?) -> _AxisParts { _AxisParts() }
    public static func buildEither<C: AxisContent>(first content: C) -> _AxisParts { _AxisParts() }
    public static func buildEither<C: AxisContent>(second content: C) -> _AxisParts { _AxisParts() }
}
public struct AxisGridLine: AxisMark {
    public init(centered: Bool? = nil, stroke: StrokeStyle? = nil) {}
}
public struct AxisTick: AxisMark {
    public init(centered: Bool? = nil, length: CGFloat? = nil, stroke: StrokeStyle? = nil) {}
}
public struct AxisValueLabel: AxisMark {
    public init(centered: Bool? = nil) {}
    public init<F: FormatStyle>(format: F, centered: Bool? = nil) {}
    public init<C: View>(centered: Bool? = nil, @ViewBuilder content: () -> C) {}
    public init<S: StringProtocol>(_ text: S, centered: Bool? = nil) {}
}
extension AxisMark {
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> some AxisMark { self }
    public func font(_ font: Font?) -> some AxisMark { self }
}
public struct AxisMarks: AxisContent {
    public init(preset: AxisMarkPosition = .automatic, position: AxisMarkPosition = .automatic, values: AxisMarkValues = .automatic) {}
    public init<F: FormatStyle>(format: F, position: AxisMarkPosition = .automatic, values: AxisMarkValues = .automatic) {}
    public init<M: AxisMark>(position: AxisMarkPosition = .automatic, values: AxisMarkValues = .automatic, @AxisMarkBuilder content: @escaping (AxisValue) -> M) {}
    public init<M: AxisMark>(position: AxisMarkPosition = .automatic, values: AxisMarkValues = .automatic, @AxisMarkBuilder content: @escaping () -> M) {}
    public init<V: Plottable>(position: AxisMarkPosition = .automatic, values: [V]) {}
    public init<V: Plottable, M: AxisMark>(position: AxisMarkPosition = .automatic, values: [V], @AxisMarkBuilder content: @escaping (AxisValue) -> M) {}
    public init<V: Plottable, M: AxisMark>(position: AxisMarkPosition = .automatic, values: [V], @AxisMarkBuilder content: @escaping () -> M) {}
}

// MARK: - Chart modifiers

public protocol ScaleDomain {}
extension ClosedRange: ScaleDomain where Bound: Plottable {}
extension Array: ScaleDomain where Element: Plottable {}
public struct AutomaticScaleDomain: ScaleDomain {}
extension ScaleDomain where Self == AutomaticScaleDomain {
    public static func automatic(includesZero: Bool? = nil, reversed: Bool? = nil) -> AutomaticScaleDomain { AutomaticScaleDomain() }
}

extension View {
    public func chartXAxis(_ visibility: Visibility) -> some View { self }
    public func chartYAxis(_ visibility: Visibility) -> some View { self }
    public func chartXAxis<C: AxisContent>(@AxisContentBuilder content: () -> C) -> some View { self }
    public func chartYAxis<C: AxisContent>(@AxisContentBuilder content: () -> C) -> some View { self }
    public func chartXAxisLabel<S: StringProtocol>(_ label: S) -> some View { self }
    public func chartYAxisLabel<S: StringProtocol>(_ label: S) -> some View { self }
    public func chartLegend(_ visibility: Visibility) -> some View { self }
    public func chartXScale<D: ScaleDomain>(domain: D) -> some View { self }
    public func chartYScale<D: ScaleDomain>(domain: D) -> some View { self }
    public func chartForegroundStyleScale<V: Plottable, S: ShapeStyle>(_ mapping: KeyValuePairs<V, S>) -> some View { self }
    public func chartForegroundStyleScale<V: Plottable, S: ShapeStyle>(domain: [V], range: [S]) -> some View { self }
    public func chartPlotStyle<C: View>(@ViewBuilder content: @escaping (AnyView) -> C) -> some View { self }
    public func chartScrollableAxes(_ axes: Axis.Set) -> some View { self }
    public func chartXVisibleDomain<P: Plottable>(length: P) -> some View { self }
    public func chartXSelection<P: Plottable>(value: Binding<P?>) -> some View { self }
    public func chartYSelection<P: Plottable>(value: Binding<P?>) -> some View { self }
    public func chartAngleSelection<P: Plottable>(value: Binding<P?>) -> some View { self }
}
