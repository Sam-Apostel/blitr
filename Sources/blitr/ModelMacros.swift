import Foundation

// SwiftData's attached macros, expanded in the source text: Apple's macro plugin is not part of a toolchain on
// Linux, and on macOS what it generates is written against Apple's SwiftData, not this package's.
//
//     @Model final class Trip {                  ->  @Observable final class Trip { nonisolated public let __modelBacking = ...;
//         @Attribute(.unique) var code: String   ->      var code: String
//         @Relationship(deleteRule: .cascade, inverse: \Stop.trip) var stops: [Stop] = []
//                                                ->      var stops: [Stop] = [] { didSet { SwiftData._relationshipDidChange(...) } }
//         @Transient var isOpen = false          ->      var isOpen = false
//         #Unique<Trip>([\.name, \.start])       ->      (removed, and listed in the schema)
//     }                                          ->  }; extension Trip: SwiftData.PersistentModel { static var __modelSchema ... }
//     @ModelActor actor Importer { ... }         ->  actor Importer: SwiftData.ModelActor { ... executor and init(modelContainer:) ... }
//
// The text is edited in place and every newline is kept, so diagnostics keep their line numbers.
enum ModelMacros {
    static func expand(_ sources: [(path: String, contents: String)]) -> [(path: String, contents: String)] {
        guard sources.contains(where: { $0.contents.contains("@Model") }) else { return sources }
        let files = sources.map { source -> (bytes: [UInt8], tokens: [SwiftLexer.Token]) in
            let bytes = Array(source.contents.utf8)
            return (bytes, SwiftLexer.tokens(bytes))
        }
        // A property whose type is another model is a relationship, with or without `@Relationship`.
        var models: Set<String> = []
        for file in files {
            for (k, token) in file.tokens.enumerated() where token.kind == .attribute && token.text == "Model" {
                if let name = className(after: k, in: file.tokens) { models.insert(file.tokens[name].text) }
            }
        }
        return zip(sources, files).map { source, file in
            (source.path, source.contents.contains("@Model") ? expand(file.bytes, file.tokens, models: models) : source.contents)
        }
    }

    private static func className(after k: Int, in tokens: [SwiftLexer.Token], keyword: String = "class") -> Int? {
        var m = k + 1
        while m < tokens.count, tokens[m].text != "{", tokens[m].text != "}" {
            if tokens[m].kind == .keyword, tokens[m].text == keyword, m + 1 < tokens.count, tokens[m + 1].kind == .identifier { return m + 1 }
            m += 1
        }
        return nil
    }

    private struct Property {
        var name: String
        var isUnique = false
        var relationship: String?      // the arguments of @Relationship, "" without any
    }

    private static func expand(_ bytes: [UInt8], _ tokens: [SwiftLexer.Token], models: Set<String>) -> String {
        var edits: [(range: Range<Int>, text: String)] = []
        var extensions = ""
        func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        /// Removes a range, keeping its newlines.
        func blank(_ range: Range<Int>) { edits.append((range, String(repeating: "\n", count: bytes[range].filter { $0 == 10 }.count))) }
        func insert(_ text: String, at offset: Int) { edits.append((offset..<offset, text)) }
        func close(_ open: Int) -> Int {
            let pairs = ["(": ")", "[": "]", "{": "}"]
            guard let end = pairs[tokens[open].text] else { return open }
            var depth = 0, m = open
            while m < tokens.count {
                if tokens[m].kind == .punct {
                    if tokens[m].text == tokens[open].text { depth += 1 }
                    if tokens[m].text == end { depth -= 1; if depth == 0 { return m } }
                }
                m += 1
            }
            return tokens.count - 1
        }
        func newline(before k: Int) -> Bool { k > 0 && bytes[tokens[k - 1].end..<tokens[k].start].contains(10) }

        /// The types around a position, for an extension at file scope (`extension Schema1.Trip`).
        var scopes: [String?] = []
        var pendingScope: String?
        var k = 0
        while k < tokens.count {
            let token = tokens[k]
            if token.kind == .keyword, ["class", "struct", "enum", "actor", "extension"].contains(token.text), k + 1 < tokens.count,
               tokens[k + 1].kind == .identifier {
                var name = tokens[k + 1].text, m = k + 1
                while m + 2 < tokens.count, tokens[m + 1].text == ".", tokens[m + 2].kind == .identifier { name += "." + tokens[m + 2].text; m += 2 }
                pendingScope = name
            }
            if token.kind == .punct, token.text == "{" { scopes.append(pendingScope); pendingScope = nil }
            if token.kind == .punct, token.text == "}", !scopes.isEmpty { scopes.removeLast() }

            if token.kind == .attribute, token.text == "Model", let nameIndex = className(after: k, in: tokens) {
                var open = nameIndex + 1
                while open < tokens.count, tokens[open].text != "{" { open += 1 }
                guard open < tokens.count else { break }
                let end = close(open)
                let path = (scopes.compactMap { $0 } + [tokens[nameIndex].text]).joined(separator: ".")
                // A model that inherits from another model has its backing and conformance already.
                let superclass = tokens[nameIndex + 1].text == ":" ? tokens[nameIndex + 2].text : nil
                let inherits = superclass.map(models.contains) ?? false
                edits.append((token.start..<token.end, "@Observable"))
                var members = ""
                if !inherits { members += " nonisolated public let __modelBacking = SwiftData._ModelBacking();" }

                let (properties, uniques) = scan(open + 1, end)
                let access = " public "
                let keyword = inherits ? "override class" : (tokens[..<nameIndex].suffix(3).contains { $0.text == "final" } ? "static" : "class")
                var schema = "[" + properties.map { property in
                    let keyPath = "\\\(path).\(property.name)"
                    var entry = "SwiftData._ModelProperty(\"\(property.name)\", \(keyPath)"
                    if property.isUnique { entry += ", unique: true" }
                    if let arguments = property.relationship, let rest = relationshipArguments(arguments) { entry += ", " + rest }
                    return entry + ")"
                }.joined(separator: ", ") + "]"
                if inherits { schema = "super.__modelProperties + " + schema }
                let uniqueList = "[" + uniques.map { "[" + $0.map { "\"\($0)\"" }.joined(separator: ", ") + "]" }.joined(separator: ", ") + "]"
                // In the class itself, not in the extension, so a model that inherits can override them.
                members += "\(access)\(keyword) var __modelProperties: [SwiftData._ModelProperty] { \(schema) };"
                members += "\(access)\(keyword) var __modelUniques: [[String]] { \(inherits ? "super.__modelUniques + " : "")\(uniqueList) };"
                insert(members, at: tokens[open].end)
                if !inherits { extensions += " extension \(path): SwiftData.PersistentModel {};" }
                // Go on inside the class: it may hold nested types.
                k += 1
                while k < open { k += 1 }
                scopes.append(tokens[nameIndex].text)
                k += 1
                continue
            }
            if token.kind == .attribute, token.text == "ModelActor", let nameIndex = className(after: k, in: tokens, keyword: "actor") {
                var open = nameIndex + 1
                while open < tokens.count, tokens[open].text != "{" { open += 1 }
                guard open < tokens.count else { break }
                blank(token.start..<token.end)
                insert(tokens[nameIndex + 1].text == ":" ? " SwiftData.ModelActor," : ": SwiftData.ModelActor",
                       at: tokens[nameIndex + 1].text == ":" ? tokens[nameIndex + 1].end : tokens[nameIndex].end)
                let hasInit = tokens[open..<close(open)].contains { $0.text == "modelExecutor" }
                insert(" nonisolated let modelExecutor: any SwiftData.ModelExecutor; nonisolated let modelContainer: SwiftData.ModelContainer;"
                       + (hasInit ? "" : " init(modelContainer: SwiftData.ModelContainer) { self.modelExecutor = SwiftData.DefaultSerialModelExecutor(modelContext: SwiftData.ModelContext(modelContainer)); self.modelContainer = modelContainer };"),
                       at: tokens[open].end)
            }
            k += 1
        }

        /// The stored properties between two tokens of a class body, with the SwiftData attributes taken out.
        func scan(_ start: Int, _ end: Int) -> ([Property], [[String]]) {
            var properties: [Property] = [], uniques: [[String]] = []
            var attributes: [(name: String, range: Range<Int>, arguments: String)] = []
            var modifiers: Set<String> = []
            var m = start
            while m < end {
                let token = tokens[m]
                if token.kind == .pound, ["Unique", "Index"].contains(token.text) {
                    var last = m
                    while last + 1 < end, tokens[last + 1].text != "(" { last += 1 }
                    let stop = close(last + 1)
                    if token.text == "Unique" {
                        // `[\.name, \.start], [\.code]`: a group per array.
                        var q = last + 2
                        while q < stop {
                            if tokens[q].text == "[" {
                                let groupEnd = close(q)
                                uniques.append(tokens[q..<groupEnd].filter { $0.kind == .identifier }.map(\.text))
                                q = groupEnd
                            }
                            q += 1
                        }
                    }
                    blank(token.start..<tokens[stop].end)
                    m = stop + 1
                    continue
                }
                if token.kind == .attribute {
                    var stop = m
                    if m + 1 < end, tokens[m + 1].text == "(", tokens[m + 1].start == token.end { stop = close(m + 1) }
                    attributes.append((token.text, token.start..<tokens[stop].end, stop > m ? text(tokens[m + 1].end..<tokens[stop].start) : ""))
                    m = stop + 1
                    continue
                }
                if token.kind == .keyword, ["var", "let"].contains(token.text), m + 1 < end, tokens[m + 1].kind == .identifier {
                    let name = tokens[m + 1].text
                    let isVariable = token.text == "var"
                    // The declaration: to the end of the line outside brackets, with a `{ ... }` of its own if it has one.
                    var q = m + 2, typeNames: Set<String> = [], sawInitializer = false, accessors: Int?
                    while q < end {
                        if newline(before: q), !["=", "."].contains(tokens[q].text), !["=", ","].contains(tokens[q - 1].text), tokens[q].text != "{" { break }
                        if tokens[q].text == ";" { break }
                        if tokens[q].text == "=" { sawInitializer = true }
                        if tokens[q].text == "{", !sawInitializer || tokens[q + 1].text == "didSet" || tokens[q + 1].text == "willSet" {
                            accessors = q
                            q = close(q) + 1
                            break
                        }
                        if !sawInitializer, tokens[q].kind == .identifier { typeNames.insert(tokens[q].text) }
                        q = ["(", "[", "{"].contains(tokens[q].text) && sawInitializer ? close(q) + 1 : q + 1
                    }
                    let isObserved = accessors.map { ["didSet", "willSet"].contains(tokens[$0 + 1].text) } ?? false
                    let isStored = accessors == nil || isObserved
                    let ownAttributes = attributes.filter { ["Attribute", "Relationship", "Transient"].contains($0.name) }
                    for attribute in ownAttributes { blank(attribute.range) }
                    let isTransient = ownAttributes.contains { $0.name == "Transient" }
                    if isStored, !isTransient, modifiers.isDisjoint(with: ["static", "class"]) {
                        var property = Property(name: name)
                        property.isUnique = ownAttributes.contains { $0.name == "Attribute" && $0.arguments.contains("unique") }
                        property.relationship = ownAttributes.first { $0.name == "Relationship" }?.arguments
                        if property.relationship == nil, !typeNames.isDisjoint(with: models) { property.relationship = "" }
                        if property.relationship != nil, isVariable, !isObserved {
                            insert(" { didSet { SwiftData._relationshipDidChange(self, \"\(name)\", from: oldValue) } }", at: tokens[q - 1].end)
                        }
                        properties.append(property)
                    }
                    attributes = []
                    modifiers = []
                    m = q
                    continue
                }
                if token.kind == .keyword, ["func", "init", "deinit", "subscript", "struct", "enum", "class", "actor", "typealias", "case", "extension"].contains(token.text),
                   !(token.text == "class" && m + 1 < end && ["var", "func"].contains(tokens[m + 1].text)) {
                    attributes = []
                    modifiers = []
                } else if token.kind == .keyword { modifiers.insert(token.text) }
                m = ["{", "(", "["].contains(token.text) && token.kind == .punct ? close(m) + 1 : m + 1
            }
            return (properties, uniques)
        }

        var result = bytes
        for edit in edits.enumerated().sorted(by: { ($0.element.range.lowerBound, $0.offset) > ($1.element.range.lowerBound, $1.offset) }).map(\.element) {
            result.replaceSubrange(edit.range, with: Array(edit.text.utf8))
        }
        return String(decoding: result, as: UTF8.self) + (extensions.isEmpty ? "" : "\n" + extensions + "\n")
    }

    /// `.unique, deleteRule: .cascade, minimumModelCount: 0, inverse: \Stop.trip` without what drawing does not need.
    private static func relationshipArguments(_ text: String) -> String? {
        let tokens = SwiftLexer.tokens(Array(text.utf8))
        let bytes = Array(text.utf8)
        var parts: [String] = [], depth = 0, start: Int?
        func label(_ k: Int) -> Bool { depth == 0 && k + 1 < tokens.count && tokens[k].kind == .identifier && tokens[k + 1].text == ":" }
        for (k, token) in tokens.enumerated() {
            if ["(", "["].contains(token.text) { depth += 1 } else if [")", "]"].contains(token.text) { depth -= 1 }
            if depth == 0, token.text == ",", let from = start {
                parts.append(String(decoding: bytes[from..<token.start], as: UTF8.self)); start = nil
            }
            if label(k), ["deleteRule", "inverse"].contains(token.text) { start = token.start }
        }
        if let from = start { parts.append(String(decoding: bytes[from...], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
