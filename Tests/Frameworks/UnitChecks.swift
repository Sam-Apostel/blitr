import CoreGraphics
import CryptoKit
import HealthKit
import Network
import Security
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WatchConnectivity

// Known-answer checks for the framework shims that compute something. Rendered as a list of
// PASS/FAIL rows; Tests/Frameworks/run.sh fails if any row says FAIL.

func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 { bytes.map { String(format: "%02x", $0) }.joined() }

@Model final class Shelf {
    @Attribute(.unique) var name: String
    @Relationship(deleteRule: .cascade, inverse: \Book.shelf) var books: [Book] = []
    init(name: String) { self.name = name }
}
@Model final class Book {
    var title: String
    var pages: Int
    var shelf: Shelf?
    init(title: String, pages: Int, shelf: Shelf? = nil) { self.title = title; self.pages = pages; self.shelf = shelf }
}
@MainActor func storeChecks(_ check: (String, Bool) -> Void) throws {
    let container = try ModelContainer(for: Shelf.self, Book.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let context = container.mainContext
    let shelf = Shelf(name: "Travel")
    context.insert(shelf)
    for (title, pages) in [("Harbours", 320), ("Alps", 180), ("Islands", 240)] { context.insert(Book(title: title, pages: pages, shelf: shelf)) }
    check("SwiftData inverse of a to-one relationship", Set(shelf.books.map(\.title)) == ["Harbours", "Alps", "Islands"])
    try context.save()
    check("SwiftData save clears the changes", !context.hasChanges)
    var long = FetchDescriptor<Book>(predicate: #Predicate { $0.pages > 200 }, sortBy: [SortDescriptor(\.pages, order: .reverse)])
    check("SwiftData fetch filters and sorts", try context.fetch(long).map(\.title) == ["Harbours", "Islands"])
    long.fetchOffset = 1
    long.fetchLimit = 1
    check("SwiftData fetch offset and limit", try context.fetch(long).map(\.title) == ["Islands"])
    let book = try context.fetch(FetchDescriptor<Book>(predicate: #Predicate { $0.title == "Alps" }))[0]
    check("SwiftData model by identifier", (context.model(for: book.persistentModelID) as? Book) === book)
    context.insert(Book(title: "Draft", pages: 1))
    context.rollback()
    check("SwiftData rollback drops what was not saved", try context.fetchCount(FetchDescriptor<Book>()) == 3)
    for shelf in try context.fetch(FetchDescriptor<Shelf>()) { context.delete(shelf) }
    try context.save()
    check("SwiftData cascade deletes", try context.fetchCount(FetchDescriptor<Book>()) == 0)
    for _ in 1...2 { context.insert(Shelf(name: "Garden")) }
    try context.save()
    check("SwiftData unique attribute keeps one", try context.fetchCount(FetchDescriptor<Shelf>()) == 1)
}

@MainActor func checks() -> [(String, Bool)] {
    var result: [(String, Bool)] = []
    func check(_ name: String, _ ok: Bool) { result.append((name, ok)) }
    let abc = Data("abc".utf8)
    let million = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
    check("SHA256 abc", hex(SHA256.hash(data: abc)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    check("SHA256 empty", hex(SHA256.hash(data: Data())) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    check("SHA256 million a", hex(SHA256.hash(data: million)) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    check("SHA384 abc", hex(SHA384.hash(data: abc)) == "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7")
    check("SHA512 abc", hex(SHA512.hash(data: abc)) == "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
    check("SHA1 abc", hex(Insecure.SHA1.hash(data: abc)) == "a9993e364706816aba3e25717850c26c9cd0d89d")
    check("MD5 abc", hex(Insecure.MD5.hash(data: abc)) == "900150983cd24fb0d6963f7d28e17f72")
    check("MD5 empty", hex(Insecure.MD5.hash(data: Data())) == "d41d8cd98f00b204e9800998ecf8427e")
    var incremental = SHA256()
    incremental.update(data: Data("ab".utf8)); incremental.update(data: Data("c".utf8))
    check("SHA256 incremental", hex(incremental.finalize()) == hex(SHA256.hash(data: abc)))
    let key = SymmetricKey(data: Data("key".utf8))
    check("HMAC-SHA256", hex(HMAC<SHA256>.authenticationCode(for: Data("The quick brown fox jumps over the lazy dog".utf8), using: key))
        == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
    check("HMAC-SHA1", hex(HMAC<Insecure.SHA1>.authenticationCode(for: Data("The quick brown fox jumps over the lazy dog".utf8), using: key))
        == "de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9")

    // RFC 5869, test cases 1 and 3.
    let material = SymmetricKey(data: Data(repeating: 0x0b, count: 22))
    let derived = HKDF<SHA256>.deriveKey(inputKeyMaterial: material, salt: Data(0...0x0c), info: Data(0xf0...0xf9), outputByteCount: 42)
    check("HKDF-SHA256", derived.withUnsafeBytes { hex($0) } == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
    let unsalted = HKDF<SHA256>.deriveKey(inputKeyMaterial: material, outputByteCount: 42)
    check("HKDF-SHA256 without salt and info", unsalted.withUnsafeBytes { hex($0) } == "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8")

    do { try storeChecks(check) } catch { check("SwiftData: \(error)", false) }

    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
    check("HealthKit mass", near(HKQuantity(unit: .pound(), doubleValue: 150).doubleValue(for: .gramUnit(with: .kilo)), 68.0388555))
    check("HealthKit temperature", near(HKQuantity(unit: .degreeFahrenheit(), doubleValue: 98.6).doubleValue(for: .degreeCelsius()), 37))
    let rate = HKUnit.count().unitDivided(by: .minute())
    check("HealthKit rate", near(HKQuantity(unit: rate, doubleValue: 90).doubleValue(for: HKUnit.count().unitDivided(by: .second())), 1.5))
    check("HealthKit incompatible units", !HKQuantity(unit: .meter(), doubleValue: 1).is(compatibleWith: .gram()))

    struct Reading { var value: Int; var label: String }
    let readings = [Reading(value: 3, label: "low"), Reading(value: 8, label: "high"), Reading(value: 9, label: "high")]
    let high = #Predicate<Reading> { $0.value > 5 && $0.label == "high" }
    check("#Predicate evaluates", (try? readings.filter { try high.evaluate($0) }.map(\.value)) == [8, 9])

    check("UTType png conforms to image", UTType.png.conforms(to: .image))
    check("UTType png conforms to data", UTType.png.conforms(to: .data))
    check("UTType png not text", !UTType.png.conforms(to: .text))
    check("UTType json is text", UTType.json.conforms(to: .text))
    check("UTType from extension", UTType(filenameExtension: "JPG") == .jpeg)
    check("UTType from MIME", UTType(mimeType: "application/pdf") == .pdf)
    check("UTType extension", UTType.mpeg4Movie.preferredFilenameExtension == "mp4")
    check("UTType by identifier", UTType("public.heic")?.conforms(to: .image) == true)
    check("UTType unknown identifier", UTType("com.example.nothing") == nil)
    check("UTType exported", UTType(exportedAs: "com.example.doc", conformingTo: .json).conforms(to: .text))

    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "svc", kSecAttrAccount: "me"]
    check("Keychain empty", SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound)
    var add = query
    add[kSecValueData] = Data("secret".utf8)
    check("Keychain add", SecItemAdd(add as CFDictionary, nil) == errSecSuccess)
    check("Keychain duplicate", SecItemAdd(add as CFDictionary, nil) == errSecDuplicateItem)
    var read = query
    read[kSecReturnData] = true
    read[kSecMatchLimit] = kSecMatchLimitOne
    var out: CFTypeRef?
    let status = SecItemCopyMatching(read as CFDictionary, &out)
    check("Keychain read", status == errSecSuccess && (out as? Data) == Data("secret".utf8))
    check("Keychain delete", SecItemDelete(query as CFDictionary) == errSecSuccess && SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound)
    var random = [UInt8](repeating: 0, count: 32)
    check("SecRandomCopyBytes", SecRandomCopyBytes(kSecRandomDefault, 32, &random) == errSecSuccess && random.contains { $0 != 0 })

    let teal = UIColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    teal.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    check("UIColor HSB", abs(h - 0.41667) < 0.001 && abs(s - 0.66667) < 0.001 && abs(b - 0.6) < 0.001)
    let round = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
    var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
    round.getRed(&r, green: &g, blue: &bl, alpha: nil)
    check("UIColor HSB round trip", abs(r - 0.2) < 0.001 && abs(g - 0.6) < 0.001 && abs(bl - 0.4) < 0.001)
    let cg = teal.cgColor
    check("CGColor components", cg.components?.count == 4 && abs((cg.components?[1] ?? 0) - 0.6) < 0.0001)
    let gray = cg.converted(to: CGColorSpaceCreateDeviceGray(), intent: .defaultIntent, options: nil)
    check("CGColor to gray", gray?.numberOfComponents == 2 && abs((gray?.components?[0] ?? 0) - 0.5005) < 0.001)
    check("Color(cgColor:) resolves", Color(cgColor: cg).resolve(in: EnvironmentValues()).green == 0.6)
    let dynamic = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    var w: CGFloat = 0
    dynamic.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getWhite(&w, alpha: nil)
    check("UIColor dynamic provider", w == 1)

    check("NWPathMonitor satisfied", NWPathMonitor().currentPath.status == .satisfied)
    check("WCSession not paired", !WCSession.default.isPaired && !WCSession.default.isReachable)
    check("Relative date", RelativeDateTimeFormatter().localizedString(fromTimeInterval: -3 * 3600) == "3 hours ago")
    let named = RelativeDateTimeFormatter()
    named.dateTimeStyle = .named
    check("Relative date named", named.localizedString(fromTimeInterval: 86_400) == "tomorrow")
    let markdown = (try? AttributedString(markdown: "**Bold** and [link](https://example.com) `code`",
                                          options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))).map { String($0.characters) }
    check("Markdown markers removed", markdown == "Bold and link code")
    let intents = (try? AttributedString(markdown: "**a** _b_ `c` ~~d~~ [e](https://example.com)"))
        .map { a in a.runs.map { "\($0.inlinePresentationIntent?.rawValue ?? 0)\($0.link == nil ? "" : "L")" }.joined(separator: ",") }
    let monthFormatter = DateFormatter()
    monthFormatter.locale = Locale(identifier: "en_US")
    // Implicitly unwrapped on Apple platforms; the tool drops the `?` / `!` for Linux Foundation.
    check("DateFormatter symbols as on Apple", monthFormatter.shortStandaloneMonthSymbols?[0] == "Jan" && monthFormatter.amSymbol! == "AM")
    check("Markdown inline presentation intents", intents == "2,0,1,0,4,0,32,0,0L")

    // UIKit layout of a representable's view tree.
    let first = UIView(), second = UIView(), third = UIView()
    let equal = UIStackView(arrangedSubviews: [first, second, third])
    equal.distribution = .fillEqually
    equal.spacing = 10
    equal.frame = CGRect(x: 0, y: 0, width: 320, height: 40)
    equal.layoutIfNeeded()
    check("UIStackView fillEqually", second.frame == CGRect(x: 110, y: 0, width: 100, height: 40))
    let fixed = UIView()
    fixed.translatesAutoresizingMaskIntoConstraints = false
    fixed.widthAnchor.constraint(equalToConstant: 30).isActive = true
    let stretch = UIView()
    let row = UIStackView(arrangedSubviews: [fixed, stretch])
    row.spacing = 8
    row.frame = CGRect(x: 0, y: 0, width: 200, height: 20)
    row.layoutIfNeeded()
    check("UIStackView fill gives the rest to the view without a size", stretch.frame == CGRect(x: 38, y: 0, width: 162, height: 20))
    let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
    let pinned = UIView(), centred = UIView()
    for view in [pinned, centred] { view.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(view) }
    NSLayoutConstraint.activate([
        pinned.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
        container.trailingAnchor.constraint(equalTo: pinned.trailingAnchor, constant: 16),
        pinned.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
        pinned.heightAnchor.constraint(equalToConstant: 20),
        centred.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        centred.topAnchor.constraint(equalTo: pinned.bottomAnchor, constant: 4),
        centred.widthAnchor.constraint(equalTo: pinned.widthAnchor, multiplier: 0.5),
        centred.bottomAnchor.constraint(equalTo: container.layoutMarginsGuide.bottomAnchor),
    ])
    container.layoutIfNeeded()
    check("Auto Layout edges and constants", pinned.frame == CGRect(x: 16, y: 8, width: 268, height: 20))
    check("Auto Layout siblings, multipliers and margins", centred.frame == CGRect(x: 83, y: 32, width: 134, height: 60))
    let resized = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
    let flexible = UIView(frame: CGRect(x: 10, y: 10, width: 80, height: 80))
    flexible.autoresizingMask = [.flexibleWidth, .flexibleBottomMargin]
    resized.addSubview(flexible)
    resized.frame.size = CGSize(width: 200, height: 150)
    check("Autoresizing mask", flexible.frame == CGRect(x: 10, y: 10, width: 180, height: 80))
    let wrapping = UILabel()
    wrapping.text = "A label long enough to wrap onto more than one line"
    wrapping.numberOfLines = 0
    let oneLine = wrapping.sizeThatFits(CGSize(width: 0, height: 0)), wrapped = wrapping.sizeThatFits(CGSize(width: 120, height: 0))
    check("UILabel sizeThatFits wraps at the width", wrapped.width <= 120 && wrapped.height > oneLine.height * 2)
    return result
}

struct UnitChecks: View {
    var body: some View {
        let rows = checks()
        VStack(alignment: .leading, spacing: 2) {
            ForEach(rows.indices, id: \.self) { i in
                Text("\(rows[i].1 ? "PASS" : "FAIL") \(rows[i].0)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(rows[i].1 ? Color.green : Color.red)
            }
        }
        .padding()
        .onAppear {
            // The runner's output is not shown by the tool; run.sh reads the results from this file.
            let text = rows.map { "\($0.1 ? "PASS" : "FAIL") \($0.0)" }.joined(separator: "\n") + "\n"
            let path = ProcessInfo.processInfo.environment["FRAMEWORK_CHECKS_OUT"] ?? NSTemporaryDirectory() + "/framework-checks.txt"
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}

#Preview { UnitChecks() }
