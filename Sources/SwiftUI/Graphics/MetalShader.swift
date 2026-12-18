import Foundation
internal import CSkia

// The app's Metal shaders. SwiftUI calls stitchable functions from `.metal` files; here the same source is translated
// to Skia's shader language when it is first drawn. The two languages share most of their syntax, types and built-in
// functions. What has no counterpart (textures, buffers, integer arithmetic on bits, ...) fails to translate or to
// compile: then the view is drawn without the shader and a warning names it.

enum MetalShaderError: Error { case message(String) }

/// How SwiftUI calls the function, which decides its leading parameters.
enum MetalShaderUse: String {
    case fill, color, distortion, layer
    var leadingParameters: Int { self == .fill || self == .distortion ? 1 : 2 }
}

struct MetalTranslator {
    struct Parameter { var type: String; var name: String }
    private struct Token { var text: String; var isWord: Bool }
    private struct Declaration { var tokens: [Token]; var name: String; var isFunction: Bool }

    /// The program that calls `function` from `source`, and the types of the arguments the app passes.
    static func translate(_ source: String, function: String, use: MetalShaderUse) throws -> (program: String, arguments: [Parameter]) {
        let (tokens, _) = tokenize(source)
        let declarations = split(tokens)
        guard let entry = declarations.last(where: { $0.isFunction && $0.name == function }) else {
            throw MetalShaderError.message("there is no function \(function)")
        }
        // What the function uses, directly or through others, in the order of the source.
        var needed: Set<String> = [function], queue = [entry]
        while let next = queue.popLast() {
            for word in next.tokens where word.isWord && !needed.contains(word.text) {
                let found = declarations.filter { $0.name == word.text }
                if !found.isEmpty { needed.insert(word.text); queue += found }
            }
        }
        let parameters = try parameters(of: entry)
        guard parameters.count >= use.leadingParameters else { throw MetalShaderError.message("\(function) takes too few parameters") }
        let arguments = Array(parameters.dropFirst(use.leadingParameters))
        for argument in arguments where !allowedTypes.contains(argument.type) {
            throw MetalShaderError.message("\(function) takes a \(argument.type), which is not supported")
        }
        var program = use == .fill ? "" : "uniform shader blitr_content;\n"
        for (i, argument) in arguments.enumerated() { program += "uniform \(argument.type) blitr_argument\(i);\n" }
        program += support
        for declaration in declarations where needed.contains(declaration.name) { program += try rewrite(declaration) + "\n" }
        var call = arguments.indices.map { "blitr_argument\($0)" }
        switch use {
        case .fill, .distortion: call.insert("blitr_position", at: 0)
        case .color: call.insert(contentsOf: ["blitr_position", "blitr_content.eval(blitr_position)"], at: 0)
        case .layer: call.insert("blitr_position", at: 0)  // the layer is the program's only content
        }
        let value = "\(function)(\(call.joined(separator: ", ")))"
        program += "half4 main(float2 blitr_position) { return half4(\(use == .distortion ? "blitr_content.eval(\(value))" : value)); }\n"
        return (program, arguments)
    }

    private static let allowedTypes: Set<String> = ["float", "float2", "float3", "float4", "half", "half2", "half3", "half4", "int"]
    static func components(of type: String) -> Int { type.last?.wholeNumberValue ?? 1 }

    // MARK: Reading the source

    private static func tokenize(_ source: String) -> (tokens: [Token], macros: [String: [Token]]) {
        var lines: [String] = [], macros: [String: [Token]] = [:]
        // Directives: includes are the standard library; `#define NAME value` is replaced; conditions are ignored.
        let uncommented = source
            .replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"//[^\n]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\\n", with: " ")
        for line in uncommented.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            guard trimmed.hasPrefix("#") else { lines.append(String(line)); continue }
            let parts = trimmed.split(maxSplits: 2, whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count == 3, parts[0] == "#define", !parts[1].contains("(") { macros[String(parts[1])] = words(String(parts[2])) }
        }
        var tokens: [Token] = []
        func append(_ list: [Token], depth: Int) {
            for token in list {
                if token.isWord, depth < 8, let value = macros[token.text] { append(value, depth: depth + 1) } else { tokens.append(token) }
            }
        }
        append(words(lines.joined(separator: "\n")), depth: 0)
        return (tokens, macros)
    }

    private static func words(_ text: String) -> [Token] {
        let pattern = #"[A-Za-z_]\w*|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?[fFhHuU]?|\[\[|\]\]|::|<<=|>>=|[-+*/%&|^<>=!]=|&&|\|\||\+\+|--|<<|>>|\S"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            let word = ns.substring(with: $0.range)
            return Token(text: word, isWord: word.first.map { $0.isLetter || $0 == "_" } ?? false)
        }
    }

    /// The declarations at file scope, without attributes and namespaces.
    private static func split(_ input: [Token]) -> [Declaration] {
        var tokens: [Token] = [], i = 0
        while i < input.count {
            let token = input[i]
            if token.text == "[[" {
                while i < input.count, input[i].text != "]]" { i += 1 }
                i += 1
                continue
            }
            if i + 1 < input.count, input[i + 1].text == "::", token.isWord { i += 2; continue }  // metal::, SwiftUI::
            tokens.append(token)
            i += 1
        }
        var result: [Declaration] = [], current: [Token] = [], depth = 0, parens = 0
        func finish() {
            defer { current = [] }
            guard let first = current.first, first.text != "using" else { return }
            let paren = current.firstIndex { $0.text == "(" }, equals = current.firstIndex { $0.text == "=" }, brace = current.firstIndex { $0.text == "{" }
            let isFunction = paren.map { p in p < (equals ?? .max) && p < (brace ?? .max) } ?? false
            let name: String?
            if isFunction, let paren { name = current[..<paren].last(where: \.isWord)?.text }
            else if first.text == "struct" { name = current.dropFirst().first?.text }
            else { name = current[..<(equals ?? current.count)].last(where: \.isWord)?.text }
            // Prototypes are dropped: the definitions keep their order.
            if let name, !(isFunction && brace == nil) { result.append(Declaration(tokens: current, name: name, isFunction: isFunction)) }
        }
        for token in tokens {
            current.append(token)
            switch token.text {
            case "(": parens += 1
            case ")": parens -= 1
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0, !["struct", "constant", "constexpr"].contains(current[0].text) { finish() }
            case ";": if depth == 0, parens == 0 { if current.count > 1 { finish() } else { current = [] } }
            default: break
            }
        }
        return result
    }

    private static func parameters(of function: Declaration) throws -> [Parameter] {
        guard let open = function.tokens.firstIndex(where: { $0.text == "(" }) else { return [] }
        var list: [[Token]] = [[]], depth = 0
        loop: for token in function.tokens[open...] {
            switch token.text {
            case "(": depth += 1; if depth == 1 { continue }
            case ")": depth -= 1; if depth == 0 { break loop }
            case "," where depth == 1: list.append([]); continue
            default: break
            }
            list[list.count - 1].append(token)
        }
        return try list.filter { !$0.isEmpty }.map { tokens in
            let words = tokens.filter { $0.isWord && !["const", "thread", "constant", "device"].contains($0.text) }
            guard words.count == 2 else { throw MetalShaderError.message("\(function.name) has a parameter that is not supported: \(tokens.map(\.text).joined(separator: " "))") }
            return Parameter(type: words[0].text + (tokens.contains { $0.text == "*" } ? " pointer" : ""), name: words[1].text)
        }
    }

    // MARK: Writing Skia's language

    private static let dropped: Set<String> = ["static", "inline", "stitchable", "thread", "constexpr"]
    private static let renamed = [
        "constant": "const", "fabs": "abs", "fmin": "min", "fmax": "max", "powr": "pow", "rsqrt": "inversesqrt", "atan2": "atan",
        "sin": "blitr_sin", "cos": "blitr_cos", "dot": "blitr_dot", "fmod": "blitr_fmod", "round": "blitr_round", "trunc": "blitr_trunc",
        "select": "blitr_select", "fma": "blitr_fma", "length_squared": "blitr_length2", "distance_squared": "blitr_distance2",
        "M_PI_F": "3.14159274", "M_PI_H": "3.14159274", "M_PI_2_F": "1.57079637", "M_PI_4_F": "0.785398185", "M_1_PI_F": "0.318309873", "M_E_F": "2.71828175",
        "bool2": "bool2", "packed_float2": "float2", "packed_float3": "float3", "packed_float4": "float4",
    ]

    /// `a * b % c` is `blitr_mod(a * b, c)`: the operator is reserved in runtime shaders.
    private static func withoutModulo(_ input: [Token]) -> [Token] {
        var tokens = input
        let closing = [")": "(", "]": "["], opening = ["(": ")", "[": "]"]
        while let at = tokens.firstIndex(where: { $0.text == "%" }) {
            func isOperand(_ i: Int) -> Bool { tokens[i].isWord || tokens[i].text.first?.isNumber == true || tokens[i].text.hasPrefix(".") && tokens[i].text.count > 1 }
            // Left: the whole product before it. Right: one value.
            var start = at
            while start > 0 {
                var i = start - 1
                while i >= 0 {  // a value, read backwards: name, call, member, index
                    if let open = closing[tokens[i].text] {
                        var depth = 0
                        repeat { depth += tokens[i].text == open ? -1 : closing[tokens[i].text] == open ? 1 : 0; i -= 1 } while depth > 0 && i >= 0
                        if i >= 0, tokens[i].isWord && tokens[i].text != "return" || i >= 0 && closing[tokens[i].text] != nil { continue }
                    } else if isOperand(i) { i -= 1 } else { break }
                    if i >= 0, tokens[i].text == "." { i -= 1; continue }
                    break
                }
                start = i + 1
                if i > 0, ["*", "/"].contains(tokens[i].text) { start = i } else { break }
            }
            var end = at + 1
            while end < tokens.count, ["-", "+", "~"].contains(tokens[end].text) { end += 1 }
            func skipGroup() {
                guard end < tokens.count, let close = opening[tokens[end].text] else { return }
                let open = tokens[end].text
                var depth = 0
                repeat { depth += tokens[end].text == open ? 1 : tokens[end].text == close ? -1 : 0; end += 1 } while depth > 0 && end < tokens.count
            }
            if end < tokens.count, isOperand(end) { end += 1 } else { skipGroup() }
            while end < tokens.count, opening[tokens[end].text] != nil || tokens[end].text == "." {
                if tokens[end].text == "." { end += 2 } else { skipGroup() }
            }
            func mark(_ text: String) -> Token { Token(text: text, isWord: text.count > 1) }
            tokens.replaceSubrange(start..<min(end, tokens.count),
                                   with: [mark("blitr_mod"), mark("(")] + tokens[start..<at] + [mark(",")] + tokens[(at + 1)..<min(end, tokens.count)] + [mark(")")])
        }
        return tokens
    }

    private static func rewrite(_ declaration: Declaration) throws -> String {
        var tokens = declaration.tokens
        // `SwiftUI::Layer layer`: the content is a shader of the program, not a value that can be passed along.
        if declaration.isFunction, let type = tokens.firstIndex(where: { $0.text == "Layer" }), type + 1 < tokens.count {
            let name = tokens[type + 1].text
            var kept: [Token] = []
            var i = 0
            while i < tokens.count {
                if tokens[i].text == "Layer" { i += 1; continue }
                if tokens[i].text == name, i + 2 < tokens.count, tokens[i + 1].text == "." {
                    guard tokens[i + 2].text == "sample" else { throw MetalShaderError.message("\(declaration.name) reads the layer's \(tokens[i + 2].text)") }
                    kept += [Token(text: "blitr_content", isWord: true), tokens[i + 1], Token(text: "eval", isWord: true)]
                    i += 3
                    continue
                }
                if tokens[i].text == name {  // a parameter or an argument: gone, with one of its commas
                    if kept.last?.text == "," { kept.removeLast() } else if i + 1 < tokens.count, tokens[i + 1].text == "," { i += 1 }
                    i += 1
                    continue
                }
                kept.append(tokens[i])
                i += 1
            }
            tokens = kept
        }
        tokens = withoutModulo(tokens)
        var out = ""
        for (i, token) in tokens.enumerated() {
            var text = token.text
            if token.isWord {
                // A member keeps its name (`v.round`), so does a declaration of the app's own.
                let isMember = i > 0 && tokens[i - 1].text == "."
                if !isMember {
                    if dropped.contains(text) { continue }
                    if text == "texture2d" || text == "sampler" { throw MetalShaderError.message("\(declaration.name) uses a \(text)") }
                    text = renamed[text] ?? text
                }
            } else if text.first?.isNumber == true || (text.count > 1 && text.first == ".") {
                if let last = text.last, "fFhH".contains(last) { text.removeLast(); if !text.contains(".") && !text.lowercased().contains("e") { text += ".0" } }
            } else if text == "&", i > 0, tokens[i - 1].isWord, i + 1 < tokens.count, tokens[i + 1].isWord,
                      tokens[..<i].last(where: { ["thread", ",", "(", "{", ";"].contains($0.text) })?.text == "thread" {
                // `thread float2 &p` is `inout float2 p`.
                let type = tokens[i - 1].text
                if out.hasSuffix(type + " ") { out.removeLast(type.count + 1) }
                out += "inout \(type) "
                continue
            }
            out += text + " "
        }
        return out
    }

    /// Built-in functions Skia lacks, or computes less precisely than the GPU. Shaders scramble numbers with
    /// `fract(sin(dot(...)) * 43758.5)`: the last bits of both functions decide the result, so these follow the
    /// hardware. Its `dot` is a chain of fused multiply-adds, its `sin` is exact to about 1e-7.
    // measured: Apple M4 Pro, Metal on macOS 27.2 (the GPU the iOS simulator draws with).
    private static let support: String = {
        var s = """
        float blitr_fma(float a, float b, float c) {
            float p = a * b;
            float t = a * 4097.0; float ah = t - (t - a); float al = a - ah;
            t = b * 4097.0; float bh = t - (t - b); float bl = b - bh;
            float pe = ((ah * bh - p) + ah * bl + al * bh) + al * bl;
            float r = p + c; float v = r - p;
            return r + (((p - (r - v)) + (c - v)) + pe);
        }
        float blitr_poly(float r) {
            float q = r * r;
            float u = 2.6083159809786593541503e-06;
            u = u * q - 0.0001981069071916863322258;
            u = u * q + 0.00833307858556509017944336;
            u = u * q - 0.166666597127914428710938;
            return q * (u * r) + r;
        }
        float blitr_sin(float x) {
            float k = floor(x * 0.318309886 + 0.5);
            float r = x - k * 3.140625; r = r - k * 0.0009670257568359375; r = r - k * 6.2771141529083251953e-07; r = r - k * 1.2154201256553420762e-10;
            float y = blitr_poly(r);
            return fract(k * 0.5) > 0.25 ? -y : y;
        }
        float blitr_cos(float x) {
            float n = floor(x * 0.318309886);
            float k = 2.0 * n + 1.0;
            float r = x - k * 1.5703125; r = r - k * 0.00048351287841796875; r = r - k * 3.1385570764541625977e-07; r = r - k * 6.0771006282767103810e-11;
            float y = blitr_poly(r);
            return fract(n * 0.5) > 0.25 ? y : -y;
        }
        int blitr_mod(int a, int b) { return a - (a / b) * b; }
        float blitr_dot(float a, float b) { return a * b; }
        float blitr_dot(float2 a, float2 b) { return blitr_fma(a.y, b.y, a.x * b.x); }
        float blitr_dot(float3 a, float3 b) { return blitr_fma(a.z, b.z, blitr_fma(a.y, b.y, a.x * b.x)); }
        float blitr_dot(float4 a, float4 b) { return blitr_fma(a.w, b.w, blitr_fma(a.z, b.z, blitr_fma(a.y, b.y, a.x * b.x))); }

        """
        for (f, fields) in [("float2", "xy"), ("float3", "xyz"), ("float4", "xyzw")] {
            for name in ["sin", "cos"] {
                s += "\(f) blitr_\(name)(\(f) v) { return \(f)(\(fields.map { "blitr_\(name)(v.\($0))" }.joined(separator: ", "))); }\n"
            }
        }
        for f in ["float", "float2", "float3", "float4"] {
            s += "\(f) blitr_trunc(\(f) v) { return sign(v) * floor(abs(v)); }\n"
            s += "\(f) blitr_round(\(f) v) { return sign(v) * floor(abs(v) + 0.5); }\n"
            s += "\(f) blitr_fmod(\(f) a, \(f) b) { return a - b * blitr_trunc(a / b); }\n"
            s += "\(f) blitr_select(\(f) a, \(f) b, bool c) { return c ? b : a; }\n"
            s += "float blitr_length2(\(f) v) { return blitr_dot(v, v); }\n"
            s += "float blitr_distance2(\(f) a, \(f) b) { return blitr_dot(a - b, a - b); }\n"
        }
        return s
    }()
}

// MARK: - Programs

/// The `.metal` files of the app, and the programs made from them.
@MainActor
enum MetalShaderStore {
    private static var files: [String: [(path: String, source: String)]] = [:]
    private static var programs: [String: Result<Program, MetalShaderError>] = [:]

    struct Program { let effect: OpaquePointer; let arguments: [MetalTranslator.Parameter] }

    private static func sources(of library: ShaderLibrary) -> [(path: String, source: String)] {
        let directories: [String]
        switch library.location {
        case .data(let data): return [("", String(decoding: data, as: UTF8.self))]
        case .file(let url): directories = [url.deletingLastPathComponent().path]
        case .bundle(let bundle): directories = [bundle.resourcePath, bundle.bundlePath].compactMap { $0 }
        case .app: directories = [Bundle.main.resourcePath, Bundle.main.bundlePath].compactMap { $0 } + AssetCatalog.shared.directories
        }
        let key = directories.joined(separator: ":")
        if let known = files[key] { return known }
        var found: [String: String] = [:]
        for directory in directories {
            for case let file as String in FileManager.default.enumerator(atPath: directory) ?? .init() where file.hasSuffix(".metal") && !file.hasPrefix(".build") {
                let path = URL(fileURLWithPath: directory + "/" + file).resolvingSymlinksInPath().path
                if let data = FileManager.default.contents(atPath: path) { found[path] = String(decoding: data, as: UTF8.self) }
            }
        }
        let list = found.sorted { $0.key < $1.key }.map { (path: $0.key, source: $0.value) }
        files[key] = list
        return list
    }

    static func program(_ shader: Shader, use: MetalShaderUse) -> Result<Program, MetalShaderError> {
        let name = shader.function.name
        let sources = sources(of: shader.function.library)
        guard let file = sources.first(where: { $0.source.range(of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\s*\\(", options: .regularExpression) != nil }) else {
            return .failure(.message(sources.isEmpty ? "no .metal file was found" : "no .metal file has a function \(name)"))
        }
        let key = [file.path, name, use.rawValue].joined(separator: "|")
        if let known = programs[key] { return known }
        let result: Result<Program, MetalShaderError>
        do {
            let (program, arguments) = try MetalTranslator.translate(file.source, function: name, use: use)
            let text = sk_string_new_with_copy(program, program.utf8.count), error = sk_string_new_empty()
            defer { sk_string_destructor(text); sk_string_destructor(error) }
            if let effect = sk_runtimeeffect_make_for_shader(text, error) {
                result = .success(Program(effect: effect, arguments: arguments))
            } else {
                let message = sk_string_get_c_str(error).map { String(cString: $0) } ?? ""
                result = .failure(.message("it uses something that has no counterpart here (\(message.split(separator: "\n").first ?? ""))"))
            }
        } catch let error as MetalShaderError { result = .failure(error) } catch { result = .failure(.message("\(error)")) }
        programs[key] = result
        return result
    }

    /// A Skia shader for the call; nil, with a warning, when it cannot be made. `content` is not consumed.
    static func make(_ shader: Shader, use: MetalShaderUse, bounds: CGRect, content: OpaquePointer? = nil) -> OpaquePointer? {
        func fail(_ reason: String) -> OpaquePointer? {
            Runtime.current?.warn("the Metal shader \(shader.function.name) cannot be drawn: \(reason); drawn without it")
            return nil
        }
        let program: Program
        switch self.program(shader, use: use) {
        case .success(let made): program = made
        case .failure(.message(let reason)): return fail(reason)
        }
        guard program.arguments.count == shader.arguments.count else {
            return fail("it takes \(program.arguments.count) arguments and got \(shader.arguments.count)")
        }
        var bytes = Data()
        for (parameter, argument) in zip(program.arguments, shader.arguments) {
            guard let values = argument.values(bounds: bounds) else { return fail("\(parameter.name) is an image, an array or data") }
            guard values.count == MetalTranslator.components(of: parameter.type) else { return fail("\(parameter.name) is a \(parameter.type) and got \(values.count) numbers") }
            for value in values {
                if parameter.type == "int" { withUnsafeBytes(of: Int32(value)) { bytes.append(contentsOf: $0) } }
                else { withUnsafeBytes(of: value) { bytes.append(contentsOf: $0) } }
            }
        }
        let data = bytes.withUnsafeBytes { sk_data_new_with_copy($0.baseAddress, $0.count) }
        defer { sk_data_unref(data) }
        var children: [OpaquePointer?] = content.map { [$0] } ?? []
        let count = children.count
        return children.withUnsafeMutableBufferPointer { sk_runtimeeffect_make_shader(program.effect, data, $0.baseAddress, count, nil) }
    }
}
