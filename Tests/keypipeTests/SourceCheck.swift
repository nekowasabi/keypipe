import Foundation

/// One token of Swift code. Comments are dropped, a string literal becomes one `"` token, and
/// the code inside its interpolations is kept.
struct Token: Equatable {
    var text: String
    var line: Int
    var isIdentifier: Bool {
        guard let first = text.unicodeScalars.first else { return false }
        return first == "_" || CharacterSet.letters.contains(first)
    }
}

// Why a tokenizer here and not `swiftc -dump-ast`: the dump format changes between compilers,
// and it leaves out the inactive `#if` branch, so Linux-only callers would look absent.
func tokenize(_ source: String) -> [Token] {
    let chars = Array(source.unicodeScalars)
    var tokens: [Token] = []
    var i = 0
    var line = 1
    func at(_ offset: Int = 0) -> Unicode.Scalar {
        i + offset < chars.count ? chars[i + offset] : "\0"
    }
    func advance(_ count: Int = 1) {
        for _ in 0..<count where i < chars.count {
            if chars[i] == "\n" { line += 1 }
            i += 1
        }
    }
    func isWord(_ c: Unicode.Scalar) -> Bool {
        c == "_" || CharacterSet.alphanumerics.contains(c)
    }
    func hashes(from offset: Int, count: Int) -> Bool {
        (0..<count).allSatisfy { at(offset + $0) == "#" }
    }

    func string(hashes count: Int) {
        tokens.append(Token(text: "\"", line: line))
        advance(count)
        let quotes = at(1) == "\"" && at(2) == "\"" ? 3 : 1
        advance(quotes)
        while i < chars.count {
            if at() == "\\" && hashes(from: 1, count: count) {
                advance(1 + count)
                if at() == "(" {
                    advance()
                    code(untilClose: true)
                } else {
                    advance()
                }
            } else if (0..<quotes).allSatisfy({ at($0) == "\"" })
                && hashes(from: quotes, count: count)
            {
                advance(quotes + count)
                return
            } else {
                advance()
            }
        }
    }

    func code(untilClose: Bool) {
        var depth = 0
        while i < chars.count {
            let c = at()
            if c == "/" && at(1) == "/" {
                while i < chars.count && at() != "\n" { advance() }
            } else if c == "/" && at(1) == "*" {
                var nesting = 0
                repeat {
                    if at() == "/" && at(1) == "*" {
                        nesting += 1
                        advance(2)
                    } else if at() == "*" && at(1) == "/" {
                        nesting -= 1
                        advance(2)
                    } else {
                        advance()
                    }
                } while nesting > 0 && i < chars.count
            } else if c == "\"" {
                string(hashes: 0)
            } else if c == "#" {
                var count = 0
                while at(count) == "#" { count += 1 }
                if at(count) == "\"" {
                    string(hashes: count)
                } else {
                    tokens.append(Token(text: "#", line: line))
                    advance()
                }
            } else if isWord(c) || c == "$" {
                let start = i
                advance()
                while isWord(at()) { advance() }
                var text = String.UnicodeScalarView()
                text.append(contentsOf: chars[start..<i])
                tokens.append(Token(text: String(text), line: line))
            } else {
                if c == "(" { depth += 1 }
                if c == ")" {
                    if untilClose && depth == 0 {
                        advance()
                        return
                    }
                    depth -= 1
                }
                if !CharacterSet.whitespacesAndNewlines.contains(c) && c != "`" {
                    tokens.append(Token(text: String(c), line: line))
                }
                advance()
            }
        }
    }
    code(untilClose: false)
    return tokens
}

struct Declaration {
    var name: String
    var file: String
    var line: Int
    /// Index of the declaring name in the file's tokens.
    var at: Int
    /// Tokens that belong to this declaration. References from here count only once it is live.
    var extent: Range<Int>
    var checked: Bool
    var isMember: Bool
}

private let typeKeywords: Set = ["struct", "enum", "class", "protocol", "actor", "extension"]
private let modifiers: Set = [
    "private", "fileprivate", "internal", "public", "open", "static", "final", "mutating",
    "nonmutating", "override", "lazy", "weak", "unowned", "indirect", "nonisolated", "required",
    "convenience", "dynamic", "optional", "prefix", "postfix", "infix",
]
/// Members the standard library and Foundation call on our behalf.
private let witnesses: Set = [
    "description", "debugDescription", "hash", "encode", "CodingKeys",
]

func declarations(in tokens: [Token], file: String) -> [Declaration] {
    var found: [Declaration] = []
    struct Scope {
        var holdsDeclarations: Bool
        var isEnum = false
        var casesAreData = false
    }
    var scopes = [Scope(holdsDeclarations: true)]
    var pendingType: Scope?

    func text(_ k: Int) -> String { k >= 0 && k < tokens.count ? tokens[k].text : "" }

    /// End of the declaration that starts at `start`: the first line break outside brackets that
    /// begins another declaration or closes the scope.
    func end(from start: Int, needsBody: Bool) -> Int {
        var depth = 0
        var sawBody = false
        var k = start
        while k < tokens.count {
            let t = tokens[k].text
            if depth == 0 && k > start && tokens[k].line > tokens[k - 1].line {
                let previous = text(k - 1)
                let continues =
                    ["=", ",", ":", "(", ">", "&", "|", "+", "-", "?"].contains(previous)
                    || [".", "{", "where", "?", ":", "&", "|", "+", "-", "="].contains(t)
                if !continues && (!needsBody || sawBody || startsDeclaration(k)) { return k }
            }
            switch t {
            case "{":
                if depth == 0 { sawBody = true }
                depth += 1
            case "(", "[": depth += 1
            case ")", "]": depth -= 1
            case "}":
                if depth == 0 { return k }
                depth -= 1
            case ";": if depth == 0 { return k }
            default: break
            }
            k += 1
        }
        return k
    }
    func startsDeclaration(_ k: Int) -> Bool {
        let t = text(k)
        return modifiers.contains(t) || typeKeywords.contains(t)
            || ["func", "var", "let", "case", "init", "typealias", "@", "#", "subscript"]
                .contains(t)
    }
    func isOverride(_ k: Int) -> Bool {
        var j = k - 1
        while j >= 0 && (modifiers.contains(text(j)) || ["(", ")", "set"].contains(text(j))) {
            if text(j) == "override" { return true }
            j -= 1
        }
        return false
    }
    func add(_ k: Int, _ extent: Range<Int>, checked: Bool = true) {
        found.append(
            Declaration(
                name: text(k), file: file, line: tokens[k].line, at: k, extent: extent,
                checked: checked && !witnesses.contains(text(k)), isMember: scopes.count > 1))
    }

    var k = 0
    while k < tokens.count {
        let t = text(k)
        let scope = scopes[scopes.count - 1]
        if t == "{" {
            var inner = pendingType ?? Scope(holdsDeclarations: false)
            pendingType = nil
            inner.holdsDeclarations = inner.holdsDeclarations && scope.holdsDeclarations
            scopes.append(inner)
            k += 1
            continue
        }
        if t == "}" {
            if scopes.count > 1 { scopes.removeLast() }
            k += 1
            continue
        }
        guard scope.holdsDeclarations, text(k - 1) != "." else {
            k += 1
            continue
        }
        if typeKeywords.contains(t) {
            if t == "class" && ["func", "var", "let"].contains(text(k + 1)) {
                k += 1
                continue
            }
            var header: [String] = []
            var j = k + 1
            while j < tokens.count && text(j) != "{" {
                header.append(text(j))
                j += 1
            }
            var inner = Scope(holdsDeclarations: true, isEnum: t == "enum")
            // A case of such an enum is reached through `allCases` or `init(rawValue:)`.
            inner.casesAreData =
                t == "enum"
                && header.contains { ["String", "CaseIterable", "Codable"].contains($0) }
            if t != "extension" { add(k + 1, k..<end(from: k, needsBody: true)) }
            pendingType = inner
            k += 2
            continue
        }
        switch t {
        case "func":
            if tokens[k + 1].isIdentifier {
                add(
                    k + 1, k..<end(from: k, needsBody: true), checked: !isOverride(k))
            }
        case "var", "let":
            let binding = ["if", "guard", "while", ",", "case", "for"].contains(text(k - 1))
            if tokens[k + 1].isIdentifier && !binding {
                add(k + 1, k..<end(from: k, needsBody: false), checked: !isOverride(k))
            }
        case "typealias":
            add(k + 1, k..<end(from: k, needsBody: false))
        case "case" where scope.isEnum:
            var j = k + 1
            var depth = 0
            var expectName = true
            while j < tokens.count {
                let c = text(j)
                if depth == 0 {
                    if expectName && tokens[j].isIdentifier {
                        add(j, j..<(j + 1), checked: !scope.casesAreData)
                        expectName = false
                    } else if c == "," {
                        expectName = true
                    } else if c == "}" || c == ";"
                        || (tokens[j].line > tokens[j - 1].line && !expectName)
                    {
                        break
                    }
                }
                if c == "(" { depth += 1 }
                if c == ")" { depth -= 1 }
                j += 1
            }
            k = j
            continue
        default: break
        }
        k += 1
    }
    return found
}

/// Declarations in `sources` that no live product code refers to. Top-level statements and
/// unchecked members are the roots.
func unusedDeclarations(_ sources: [(file: String, text: String)]) -> [Declaration] {
    var all: [Declaration] = []
    var references: [(name: String, qualified: Bool, owner: Int?)] = []
    for source in sources {
        let tokens = tokenize(source.text)
        let base = all.count
        let found = declarations(in: tokens, file: source.file)
        var owner = [Int?](repeating: nil, count: tokens.count)
        for (index, declaration) in found.enumerated() {
            for k in declaration.extent { owner[k] = base + index }
        }
        let declared = Set(found.map(\.at))
        for (k, token) in tokens.enumerated() where token.isIdentifier && !declared.contains(k) {
            let before = k > 0 ? tokens[k - 1].text : ""
            let after = k + 1 < tokens.count ? tokens[k + 1].text : ""
            // `name:` after `(` or `,` is an argument label or a parameter, not a use.
            if after == ":" && (before == "(" || before == ",") { continue }
            references.append((token.text, before == ".", owner[k]))
        }
        all += found
    }
    var byName: [String: [Int]] = [:]
    for (index, declaration) in all.enumerated() {
        byName[declaration.name, default: []].append(index)
    }
    var outgoing: [Int: [(String, Bool)]] = [:]
    var live = Set<Int>()
    var queue: [(String, Bool)] = []
    for reference in references {
        if let owner = reference.owner {
            outgoing[owner, default: []].append((reference.name, reference.qualified))
        } else {
            queue.append((reference.name, reference.qualified))
        }
    }
    func mark(_ index: Int) {
        guard live.insert(index).inserted else { return }
        queue += outgoing[index] ?? []
    }
    for (index, declaration) in all.enumerated() where !declaration.checked { mark(index) }
    while let (name, qualified) = queue.popLast() {
        for index in byName[name] ?? [] where all[index].isMember || !qualified { mark(index) }
    }
    return all.indices.filter { !live.contains($0) }.map { all[$0] }
}

private let scriptRules: [(regex: NSRegularExpression, fix: String)] = [
    (
        #"(command -v|which|type)\s+swift-format|swift[- ]format\s+(lint\s+)?--|swift format\s+lint"#,
        "looks up the formatter itself. Call `make -s -C \"$REPO\" lint` instead."
    ),
    (
        #"\b(grep|rg)\b('[^']*'|"[^"]*"|[^|;&'"])*?\s["']?(\$\{?REPO\}?/)?(Sources|Tests|src|tests)(/|["'\s;]|$)"#,
        "greps source code. Run the binary or `swift test` instead, or add a check to Tests/keypipeTests/SourceCheckTests.swift."
    ),
].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

/// Problems in one verify script under .claude/skills.
func scriptProblems(_ script: String, file: String) -> [String] {
    var problems: [String] = []
    for (index, line) in script.components(separatedBy: "\n").enumerated() {
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
        let range = NSRange(line.startIndex..., in: line)
        for rule in scriptRules where rule.regex.firstMatch(in: line, range: range) != nil {
            problems.append("\(file):\(index + 1): \(rule.fix)")
        }
    }
    return problems
}
