// `import HealthKit`: a device with Health and no permission given yet. Authorization is not determined, queries
// find nothing, characteristics are not set, and saving fails as it does without permission. Units convert for real.
@_exported import Foundation

public struct HKError: Error, Equatable, Sendable {
    public enum Code: Int, Sendable {
        case noError = 0, errorHealthDataUnavailable, errorHealthDataRestricted, errorInvalidArgument, errorAuthorizationDenied
        case errorAuthorizationNotDetermined, errorDatabaseInaccessible, errorUserCanceled, errorAnotherWorkoutSessionStarted
        case errorUserExitedWorkoutSession, errorRequiredAuthorizationDenied, errorNoData
    }
    public let code: Code
    public init(_ code: Code) { self.code = code }
}
public enum HKAuthorizationStatus: Int, Sendable { case notDetermined = 0, sharingDenied, sharingAuthorized }
public enum HKAuthorizationRequestStatus: Int, Sendable { case unknown = 0, shouldRequest, unnecessary }
public enum HKBiologicalSex: Int, Sendable { case notSet = 0, female, male, other }
public enum HKBloodType: Int, Sendable { case notSet = 0, aPositive, aNegative, bPositive, bNegative, abPositive, abNegative, oPositive, oNegative }
public enum HKUpdateFrequency: Int, Sendable { case immediate = 1, hourly, daily, weekly }
public let HKObjectQueryNoLimit = 0
public let HKSampleSortIdentifierStartDate = "startDate"
public let HKSampleSortIdentifierEndDate = "endDate"
public let HKMetadataKeySyncIdentifier = "HKMetadataKeySyncIdentifier"
public let HKMetadataKeySyncVersion = "HKMetadataKeySyncVersion"
public let HKMetadataKeyWasUserEntered = "HKWasUserEntered"
public let HKMetadataKeyExternalUUID = "HKExternalUUID"
public let HKMetadataKeyTimeZone = "HKTimeZone"

// MARK: - Identifiers and types

public struct HKQuantityTypeIdentifier: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    private init(_ name: String) { rawValue = "HKQuantityTypeIdentifier" + name }
    public static let bodyMass = Self("BodyMass"), bodyMassIndex = Self("BodyMassIndex"), bodyFatPercentage = Self("BodyFatPercentage")
    public static let leanBodyMass = Self("LeanBodyMass"), height = Self("Height"), waistCircumference = Self("WaistCircumference")
    public static let stepCount = Self("StepCount"), distanceWalkingRunning = Self("DistanceWalkingRunning"), distanceCycling = Self("DistanceCycling")
    public static let distanceSwimming = Self("DistanceSwimming"), flightsClimbed = Self("FlightsClimbed")
    public static let activeEnergyBurned = Self("ActiveEnergyBurned"), basalEnergyBurned = Self("BasalEnergyBurned")
    public static let appleExerciseTime = Self("AppleExerciseTime"), appleStandTime = Self("AppleStandTime"), vo2Max = Self("VO2Max")
    public static let heartRate = Self("HeartRate"), restingHeartRate = Self("RestingHeartRate"), heartRateVariabilitySDNN = Self("HeartRateVariabilitySDNN")
    public static let walkingHeartRateAverage = Self("WalkingHeartRateAverage"), oxygenSaturation = Self("OxygenSaturation")
    public static let respiratoryRate = Self("RespiratoryRate"), bodyTemperature = Self("BodyTemperature"), bloodGlucose = Self("BloodGlucose")
    public static let bloodPressureSystolic = Self("BloodPressureSystolic"), bloodPressureDiastolic = Self("BloodPressureDiastolic")
    public static let dietaryWater = Self("DietaryWater"), dietaryCaffeine = Self("DietaryCaffeine"), dietaryEnergyConsumed = Self("DietaryEnergyConsumed")
    public static let dietaryProtein = Self("DietaryProtein"), dietaryCarbohydrates = Self("DietaryCarbohydrates"), dietaryFatTotal = Self("DietaryFatTotal")
    public static let dietarySugar = Self("DietarySugar"), dietaryFiber = Self("DietaryFiber"), dietarySodium = Self("DietarySodium")
}
public struct HKCategoryTypeIdentifier: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    private init(_ name: String) { rawValue = "HKCategoryTypeIdentifier" + name }
    public static let sleepAnalysis = Self("SleepAnalysis"), mindfulSession = Self("MindfulSession"), appleStandHour = Self("AppleStandHour")
    public static let menstrualFlow = Self("MenstrualFlow")
}
public struct HKCharacteristicTypeIdentifier: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    private init(_ name: String) { rawValue = "HKCharacteristicTypeIdentifier" + name }
    public static let biologicalSex = Self("BiologicalSex"), bloodType = Self("BloodType"), dateOfBirth = Self("DateOfBirth")
    public static let wheelchairUse = Self("WheelchairUse")
}

// The Darwin process may have Apple's HealthKit loaded by another framework: the classes have Objective-C names of their own.
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKObjectType)
#endif
open class HKObjectType: NSObject, @unchecked Sendable {
    public let identifier: String
    init(identifier: String) { self.identifier = identifier }
    open override func isEqual(_ object: Any?) -> Bool { (object as? HKObjectType)?.identifier == identifier }
    open override var hash: Int { identifier.hashValue }
    open override var description: String { identifier }
    open class func quantityType(forIdentifier identifier: HKQuantityTypeIdentifier) -> HKQuantityType? { HKQuantityType(identifier) }
    open class func categoryType(forIdentifier identifier: HKCategoryTypeIdentifier) -> HKCategoryType? { HKCategoryType(identifier) }
    open class func characteristicType(forIdentifier identifier: HKCharacteristicTypeIdentifier) -> HKCharacteristicType? { HKCharacteristicType(identifier) }
    open class func workoutType() -> HKWorkoutType { HKWorkoutType(identifier: "HKWorkoutTypeIdentifier") }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKSampleType)
#endif
open class HKSampleType: HKObjectType, @unchecked Sendable {}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKQuantityType)
#endif
open class HKQuantityType: HKSampleType, @unchecked Sendable {
    public convenience init(_ identifier: HKQuantityTypeIdentifier) { self.init(identifier: identifier.rawValue) }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKCategoryType)
#endif
open class HKCategoryType: HKSampleType, @unchecked Sendable {
    public convenience init(_ identifier: HKCategoryTypeIdentifier) { self.init(identifier: identifier.rawValue) }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKWorkoutType)
#endif
open class HKWorkoutType: HKSampleType, @unchecked Sendable {}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKCharacteristicType)
#endif
open class HKCharacteristicType: HKObjectType, @unchecked Sendable {
    public convenience init(_ identifier: HKCharacteristicTypeIdentifier) { self.init(identifier: identifier.rawValue) }
}

// MARK: - Units and quantities

public enum HKMetricPrefix: Int, Sendable {
    case none = 0, femto, pico, nano, micro, milli, centi, deci, deca, hecto, kilo, mega, giga, tera
    var factor: Double {
        switch self {
        case .none: 1
        case .femto: 1e-15
        case .pico: 1e-12
        case .nano: 1e-9
        case .micro: 1e-6
        case .milli: 1e-3
        case .centi: 1e-2
        case .deci: 1e-1
        case .deca: 1e1
        case .hecto: 1e2
        case .kilo: 1e3
        case .mega: 1e6
        case .giga: 1e9
        case .tera: 1e12
        }
    }
    var symbol: String { ["", "f", "p", "n", "mc", "m", "c", "d", "da", "h", "k", "M", "G", "T"][rawValue] }
}

#if canImport(Darwin)
@_objcRuntimeName(BlitrHKUnit)
#endif
open class HKUnit: NSObject, @unchecked Sendable {
    /// The size in base units (gram, meter, liter, second, joule, kelvin, pascal, count) and the powers of those.
    let factor: Double
    let offset: Double
    let dimensions: [String: Int]
    public let unitString: String
    init(_ string: String, _ factor: Double, _ dimensions: [String: Int], offset: Double = 0) {
        unitString = string
        self.factor = factor
        self.dimensions = dimensions.filter { $0.value != 0 }
        self.offset = offset
    }
    open override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HKUnit else { return false }
        return other.factor == factor && other.offset == offset && other.dimensions == dimensions
    }
    open override var hash: Int { factor.hashValue }
    open override var description: String { unitString }
    open func isNull() -> Bool { dimensions.isEmpty && factor == 1 }

    open class func gramUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "g", prefix.factor, ["g": 1]) }
    open class func gram() -> HKUnit { gramUnit(with: .none) }
    open class func ounce() -> HKUnit { HKUnit("oz", 28.349523125, ["g": 1]) }
    open class func pound() -> HKUnit { HKUnit("lb", 453.59237, ["g": 1]) }
    open class func stone() -> HKUnit { HKUnit("st", 6350.29318, ["g": 1]) }
    open class func meterUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "m", prefix.factor, ["m": 1]) }
    open class func meter() -> HKUnit { meterUnit(with: .none) }
    open class func inch() -> HKUnit { HKUnit("in", 0.0254, ["m": 1]) }
    open class func foot() -> HKUnit { HKUnit("ft", 0.3048, ["m": 1]) }
    open class func yard() -> HKUnit { HKUnit("yd", 0.9144, ["m": 1]) }
    open class func mile() -> HKUnit { HKUnit("mi", 1609.344, ["m": 1]) }
    open class func literUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "L", prefix.factor, ["L": 1]) }
    open class func liter() -> HKUnit { literUnit(with: .none) }
    open class func fluidOunceUS() -> HKUnit { HKUnit("fl_oz_us", 0.0295735295625, ["L": 1]) }
    open class func cupUS() -> HKUnit { HKUnit("cup_us", 0.2365882365, ["L": 1]) }
    open class func secondUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "s", prefix.factor, ["s": 1]) }
    open class func second() -> HKUnit { secondUnit(with: .none) }
    open class func minute() -> HKUnit { HKUnit("min", 60, ["s": 1]) }
    open class func hour() -> HKUnit { HKUnit("hr", 3600, ["s": 1]) }
    open class func day() -> HKUnit { HKUnit("d", 86400, ["s": 1]) }
    open class func jouleUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "J", prefix.factor, ["J": 1]) }
    open class func joule() -> HKUnit { jouleUnit(with: .none) }
    open class func kilocalorie() -> HKUnit { HKUnit("kcal", 4184, ["J": 1]) }
    open class func largeCalorie() -> HKUnit { HKUnit("Cal", 4184, ["J": 1]) }
    open class func smallCalorie() -> HKUnit { HKUnit("cal", 4.184, ["J": 1]) }
    open class func kelvin() -> HKUnit { HKUnit("K", 1, ["K": 1]) }
    open class func degreeCelsius() -> HKUnit { HKUnit("degC", 1, ["K": 1], offset: 273.15) }
    open class func degreeFahrenheit() -> HKUnit { HKUnit("degF", 5.0 / 9, ["K": 1], offset: 459.67 * 5 / 9) }
    open class func pascalUnit(with prefix: HKMetricPrefix) -> HKUnit { HKUnit(prefix.symbol + "Pa", prefix.factor, ["Pa": 1]) }
    open class func pascal() -> HKUnit { pascalUnit(with: .none) }
    open class func millimeterOfMercury() -> HKUnit { HKUnit("mmHg", 133.322387415, ["Pa": 1]) }
    open class func count() -> HKUnit { HKUnit("count", 1, [:]) }
    open class func percent() -> HKUnit { HKUnit("%", 1, [:]) }

    open func unitMultiplied(by unit: HKUnit) -> HKUnit {
        HKUnit("\(unitString)·\(unit.unitString)", factor * unit.factor, dimensions.merging(unit.dimensions, uniquingKeysWith: +))
    }
    open func unitDivided(by unit: HKUnit) -> HKUnit {
        HKUnit("\(unitString)/\(unit.unitString)", factor / unit.factor, dimensions.merging(unit.dimensions.mapValues { -$0 }, uniquingKeysWith: +))
    }
    open func unitRaised(toPower power: Int) -> HKUnit {
        HKUnit("\(unitString)^\(power)", pow(factor, Double(power)), dimensions.mapValues { $0 * power })
    }
    open func reciprocal() -> HKUnit { unitRaised(toPower: -1) }
}

#if canImport(Darwin)
@_objcRuntimeName(BlitrHKQuantity)
#endif
open class HKQuantity: NSObject, @unchecked Sendable {
    private let unit: HKUnit
    private let value: Double
    public init(unit: HKUnit, doubleValue value: Double) { self.unit = unit; self.value = value }
    open func `is`(compatibleWith unit: HKUnit) -> Bool { self.unit.dimensions == unit.dimensions }
    open func doubleValue(for unit: HKUnit) -> Double {
        precondition(`is`(compatibleWith: unit), "Attempt to convert incompatible units: \(self.unit), \(unit)")
        if unit == self.unit { return value }
        return (value * self.unit.factor + self.unit.offset - unit.offset) / unit.factor
    }
    open func compare(_ quantity: HKQuantity) -> ComparisonResult {
        let other = quantity.doubleValue(for: unit)
        return value < other ? .orderedAscending : value > other ? .orderedDescending : .orderedSame
    }
    open override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HKQuantity, other.is(compatibleWith: unit) else { return false }
        return other.doubleValue(for: unit) == value
    }
    open override var hash: Int { (value * unit.factor + unit.offset).hashValue }
    open override var description: String { "\(value) \(unit)" }
}

// MARK: - Samples

#if canImport(Darwin)
@_objcRuntimeName(BlitrHKObject)
#endif
open class HKObject: NSObject, @unchecked Sendable {
    public let uuid = UUID()
    public let metadata: [String: Any]?
    init(metadata: [String: Any]?) { self.metadata = metadata }
}
// `startDate` and `endDate` are visible to Objective-C on Darwin: an NSSortDescriptor reads them by name.
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKSample)
@objcMembers
#endif
open class HKSample: HKObject, @unchecked Sendable {
    @nonobjc public let sampleType: HKSampleType
    public let startDate: Date
    public let endDate: Date
    init(sampleType: HKSampleType, start: Date, end: Date, metadata: [String: Any]?) {
        self.sampleType = sampleType
        startDate = start
        endDate = end
        super.init(metadata: metadata)
    }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKQuantitySample)
#endif
open class HKQuantitySample: HKSample, @unchecked Sendable {
    @nonobjc public let quantity: HKQuantity
    @nonobjc public var quantityType: HKQuantityType { sampleType as! HKQuantityType }
    @nonobjc public var count: Int { 1 }
    @nonobjc public init(type: HKQuantityType, quantity: HKQuantity, start: Date, end: Date, metadata: [String: Any]? = nil) {
        self.quantity = quantity
        super.init(sampleType: type, start: start, end: end, metadata: metadata)
    }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKCategorySample)
#endif
open class HKCategorySample: HKSample, @unchecked Sendable {
    @nonobjc public let value: Int
    @nonobjc public var categoryType: HKCategoryType { sampleType as! HKCategoryType }
    @nonobjc public init(type: HKCategoryType, value: Int, start: Date, end: Date, metadata: [String: Any]? = nil) {
        self.value = value
        super.init(sampleType: type, start: start, end: end, metadata: metadata)
    }
}
public final class HKBiologicalSexObject: Sendable { public let biologicalSex = HKBiologicalSex.notSet }
public final class HKBloodTypeObject: Sendable { public let bloodType = HKBloodType.notSet }

// MARK: - Queries

public struct HKQueryOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let strictStartDate = HKQueryOptions(rawValue: 1), strictEndDate = HKQueryOptions(rawValue: 2)
}
public struct HKStatisticsOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let separateBySource = Self(rawValue: 1), discreteAverage = Self(rawValue: 2), discreteMin = Self(rawValue: 4)
    public static let discreteMax = Self(rawValue: 8), cumulativeSum = Self(rawValue: 16), mostRecent = Self(rawValue: 32), duration = Self(rawValue: 64)
}

#if canImport(Darwin)
@_objcRuntimeName(BlitrHKQuery)
#endif
open class HKQuery: NSObject, @unchecked Sendable {
    /// Called when the store runs the query: nothing is found.
    let finish: @Sendable (HKQuery) -> Void
    init(finish: @escaping @Sendable (HKQuery) -> Void) { self.finish = finish }
    // There are no samples for a predicate to choose from.
    open class func predicateForSamples(withStart startDate: Date?, end endDate: Date?, options: HKQueryOptions = []) -> NSPredicate { NSPredicate(value: false) }
    open class func predicateForObjects(withMetadataKey key: String) -> NSPredicate { NSPredicate(value: false) }
    open class func predicateForObjects(withMetadataKey key: String, allowedValues: [Any]) -> NSPredicate { NSPredicate(value: false) }
    open class func predicateForObject(with uuid: UUID) -> NSPredicate { NSPredicate(value: false) }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKSampleQuery)
#endif
open class HKSampleQuery: HKQuery, @unchecked Sendable {
    public init(sampleType: HKSampleType, predicate: NSPredicate?, limit: Int, sortDescriptors: [NSSortDescriptor]?,
                resultsHandler: @escaping @Sendable (HKSampleQuery, [HKSample]?, (any Error)?) -> Void) {
        super.init { resultsHandler($0 as! HKSampleQuery, [], nil) }
    }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKObserverQuery)
#endif
open class HKObserverQuery: HKQuery, @unchecked Sendable {
    public init(sampleType: HKSampleType, predicate: NSPredicate?, updateHandler: @escaping @Sendable (HKObserverQuery, @escaping () -> Void, (any Error)?) -> Void) {
        super.init { updateHandler($0 as! HKObserverQuery, {}, nil) }
    }
}
public final class HKStatistics: @unchecked Sendable {
    public let quantityType: HKQuantityType
    public let startDate: Date, endDate: Date
    init(type: HKQuantityType, start: Date, end: Date) { quantityType = type; startDate = start; endDate = end }
    public func sumQuantity() -> HKQuantity? { nil }
    public func averageQuantity() -> HKQuantity? { nil }
    public func minimumQuantity() -> HKQuantity? { nil }
    public func maximumQuantity() -> HKQuantity? { nil }
    public func mostRecentQuantity() -> HKQuantity? { nil }
}
#if canImport(Darwin)
@_objcRuntimeName(BlitrHKStatisticsQuery)
#endif
open class HKStatisticsQuery: HKQuery, @unchecked Sendable {
    public init(quantityType: HKQuantityType, quantitySamplePredicate: NSPredicate?, options: HKStatisticsOptions = [],
                completionHandler handler: @escaping @Sendable (HKStatisticsQuery, HKStatistics?, (any Error)?) -> Void) {
        super.init { handler($0 as! HKStatisticsQuery, nil, HKError(.errorNoData)) }
    }
}

public struct HKSamplePredicate<Sample: HKSample>: @unchecked Sendable {
    let nsPredicate: NSPredicate?
    public static func quantitySample(type: HKQuantityType, predicate: NSPredicate? = nil) -> HKSamplePredicate<HKQuantitySample> { .init(nsPredicate: predicate) }
    public static func categorySample(type: HKCategoryType, predicate: NSPredicate? = nil) -> HKSamplePredicate<HKCategorySample> { .init(nsPredicate: predicate) }
    public static func sample(type: HKSampleType, predicate: NSPredicate? = nil) -> HKSamplePredicate<HKSample> { .init(nsPredicate: predicate) }
}
public struct HKSampleQueryDescriptor<Sample: HKSample> {
    public let predicates: [HKSamplePredicate<Sample>]
    public let sortDescriptors: [SortDescriptor<Sample>]
    public let limit: Int?
    public init(predicates: [HKSamplePredicate<Sample>], sortDescriptors: [SortDescriptor<Sample>], limit: Int? = nil) {
        self.predicates = predicates
        self.sortDescriptors = sortDescriptors
        self.limit = limit
    }
    public func result(for healthStore: HKHealthStore) async throws -> [Sample] { [] }
}
public struct HKStatisticsQueryDescriptor {
    public init(predicate: HKSamplePredicate<HKQuantitySample>, options: HKStatisticsOptions) {}
    public func result(for healthStore: HKHealthStore) async throws -> HKStatistics? { nil }
}

// MARK: - Store

#if canImport(Darwin)
@_objcRuntimeName(BlitrHKHealthStore)
#endif
open class HKHealthStore: NSObject, @unchecked Sendable {
    private static var denied: HKError { HKError(.errorAuthorizationNotDetermined) }

    open class func isHealthDataAvailable() -> Bool { true }
    open func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus { .notDetermined }
    /// Success means that the sheet was shown, not that anything was allowed.
    open func requestAuthorization(toShare typesToShare: Set<HKSampleType>?, read typesToRead: Set<HKObjectType>?,
                                   completion: @escaping @Sendable (Bool, (any Error)?) -> Void) { completion(true, nil) }
    open func requestAuthorization(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws {}
    open func statusForAuthorizationRequest(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws -> HKAuthorizationRequestStatus { .shouldRequest }

    open func biologicalSex() throws -> HKBiologicalSexObject { throw Self.denied }
    open func bloodType() throws -> HKBloodTypeObject { throw Self.denied }
    open func dateOfBirthComponents() throws -> DateComponents { throw Self.denied }

    open func save(_ object: HKObject, withCompletion completion: @escaping @Sendable (Bool, (any Error)?) -> Void) { completion(false, Self.denied) }
    open func save(_ objects: [HKObject], withCompletion completion: @escaping @Sendable (Bool, (any Error)?) -> Void) { completion(false, Self.denied) }
    open func save(_ object: HKObject) async throws { throw Self.denied }
    open func save(_ objects: [HKObject]) async throws { throw Self.denied }
    open func delete(_ objects: [HKObject], withCompletion completion: @escaping @Sendable (Bool, (any Error)?) -> Void) { completion(false, Self.denied) }
    open func delete(_ objects: [HKObject]) async throws { throw Self.denied }
    open func deleteObjects(of objectType: HKObjectType, predicate: NSPredicate, withCompletion completion: @escaping @Sendable (Bool, Int, (any Error)?) -> Void) {
        completion(false, 0, Self.denied)
    }
    open func execute(_ query: HKQuery) { query.finish(query) }
    open func stop(_ query: HKQuery) {}
    open func enableBackgroundDelivery(for type: HKObjectType, frequency: HKUpdateFrequency, withCompletion completion: @escaping @Sendable (Bool, (any Error)?) -> Void) {
        completion(false, Self.denied)
    }
}
