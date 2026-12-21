import Foundation

/// Sprachen mit Hervorhebung. Der Rohwert steht in Seitendateien und hinter ``` in Markdown.
public enum CodeLanguage: String, Sendable, CaseIterable {
    case c, cpp, csharp, css, go, html, java, javascript, json, kotlin, php, python, ruby, rust, shell, sql, swift, typescript, yaml

    public var name: String {
        switch self {
        case .c: "C"
        case .cpp: "C++"
        case .csharp: "C#"
        case .css: "CSS"
        case .go: "Go"
        case .html: "HTML / XML"
        case .java: "Java"
        case .javascript: "JavaScript"
        case .json: "JSON"
        case .kotlin: "Kotlin"
        case .php: "PHP"
        case .python: "Python"
        case .ruby: "Ruby"
        case .rust: "Rust"
        case .shell: "Shell"
        case .sql: "SQL"
        case .swift: "Swift"
        case .typescript: "TypeScript"
        case .yaml: "YAML"
        }
    }

    /// Versteht auch gängige Kurzformen wie "js" oder "py".
    public init?(tag: String) {
        let tag = tag.lowercased()
        let aliases: [String: CodeLanguage] = [
            "h": .c, "c++": .cpp, "cc": .cpp, "hpp": .cpp, "c#": .csharp, "cs": .csharp, "golang": .go,
            "xml": .html, "svg": .html, "js": .javascript, "jsx": .javascript, "kt": .kotlin, "py": .python,
            "rb": .ruby, "rs": .rust, "sh": .shell, "bash": .shell, "zsh": .shell, "ts": .typescript,
            "tsx": .typescript, "yml": .yaml,
        ]
        guard let language = CodeLanguage(rawValue: tag) ?? aliases[tag] else { return nil }
        self = language
    }
}

public struct SyntaxToken: Hashable, Sendable {
    public enum Kind: Sendable { case comment, string, number, keyword, type, function, property }
    /// In UTF-16-Einheiten.
    public let range: Range<Int>
    public let kind: Kind
}

/// Zerlegt Code mit einfachen Regeln je Sprache. Kein Parser: Im Zweifel bleibt eine Stelle ungefärbt.
public enum SyntaxHighlighter {
    public static func tokens(in text: String, language: CodeLanguage) -> [SyntaxToken] {
        var scanner = Scanner(text: Array(text.utf16), language: language)
        if language == .html { scanner.scanMarkup() } else { scanner.scanCode() }
        return scanner.tokens
    }

    private struct Scanner {
        let text: [UInt16]
        let language: CodeLanguage
        let rules: Rules
        var tokens: [SyntaxToken] = []
        var position = 0

        init(text: [UInt16], language: CodeLanguage) {
            self.text = text
            self.language = language
            rules = Rules(language)
        }

        // MARK: Hilfen

        func at(_ index: Int) -> UInt16? { text.indices.contains(index) ? text[index] : nil }

        func matches(_ marker: String, at index: Int) -> Bool {
            var index = index
            for unit in marker.utf16 {
                guard at(index) == unit else { return false }
                index += 1
            }
            return true
        }

        func end(of marker: String, from start: Int) -> Int {
            var index = start
            while index < text.count {
                if matches(marker, at: index) { return index + marker.utf16.count }
                index += 1
            }
            return text.count
        }

        func isSpace(_ unit: UInt16?) -> Bool { unit == nil || unit == 32 || unit == 9 || unit == 10 || unit == 13 }
        func isDigit(_ unit: UInt16?) -> Bool { unit.map { (48...57).contains($0) } ?? false }

        func isWord(_ unit: UInt16?) -> Bool {
            guard let unit else { return false }
            return (65...90).contains(unit) || (97...122).contains(unit) || (48...57).contains(unit) || unit == 95 || unit > 127
                || (unit == 36 && rules.dollarInNames) || (unit == 45 && rules.dashInNames)
        }

        func skipSpaces(from index: Int) -> Int {
            var index = index
            while at(index) == 32 || at(index) == 9 { index += 1 }
            return index
        }

        mutating func add(_ kind: SyntaxToken.Kind, to end: Int) {
            if end > position { tokens.append(SyntaxToken(range: position..<end, kind: kind)) }
            position = end
        }

        // MARK: Programmiersprachen

        mutating func scanCode() {
            while position < text.count {
                if scanComment() || scanString() || scanNumber() || scanWord() { continue }
                position += 1
            }
        }

        mutating func scanComment() -> Bool {
            for marker in rules.lineComments where matches(marker, at: position) {
                // In Shell und YAML ist # nur nach einem Leerraum ein Kommentar.
                if marker == "#", rules.hashNeedsSpace, !isSpace(at(position - 1)) { continue }
                var end = position
                while end < text.count, text[end] != 10 { end += 1 }
                add(.comment, to: end)
                return true
            }
            guard rules.blockComments, matches("/*", at: position) else { return false }
            var depth = 1, index = position + 2
            while index < text.count, depth > 0 {
                if matches("*/", at: index) {
                    depth -= 1
                    index += 2
                } else if rules.nestedComments, matches("/*", at: index) {
                    depth += 1
                    index += 2
                } else {
                    index += 1
                }
            }
            add(.comment, to: index)
            return true
        }

        mutating func scanString() -> Bool {
            guard let quote = rules.quotes.first(where: { matches($0.marker, at: position) }) else { return false }
            if quote.marker == "'" {
                // Rust-Lebensdauern wie 'a und Apostrophe in YAML-Texten sind keine Zeichenketten.
                if language == .rust, at(position + 1) != 92, at(position + 2) != 39 { return false }
                if language == .yaml, isWord(at(position - 1)) { return false }
            }
            var index = position + quote.marker.utf16.count
            while index < text.count {
                if quote.escapes, text[index] == 92 { index += 2; continue }
                if matches(quote.marker, at: index) { index += quote.marker.utf16.count; break }
                if text[index] == 10, !quote.multiline { break }
                index += 1
            }
            let end = min(index, text.count)
            let isKey = (language == .json || language == .yaml) && at(skipSpaces(from: end)) == 58
            add(isKey ? .property : .string, to: end)
            return true
        }

        mutating func scanNumber() -> Bool {
            if language == .css, at(position) == 35 {
                var end = position + 1
                while isWord(at(end)) { end += 1 }
                let digits = text[(position + 1)..<end]
                let isHex = digits.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
                guard isHex, [3, 4, 6, 8].contains(digits.count) else { return false }
                add(.number, to: end)
                return true
            }
            guard isDigit(at(position)), !isWord(at(position - 1)) else { return false }
            var end = position + 1
            while (isWord(at(end)) && at(end) != 45) || (at(end) == 46 && isDigit(at(end + 1))) { end += 1 }
            add(.number, to: end)
            return true
        }

        mutating func scanWord() -> Bool {
            let isMarked = rules.markers.contains(text[position]) && isWord(at(position + 1))
            guard isMarked || isWord(text[position]) else { return false }
            var end = position + 1
            while isWord(at(end)) { end += 1 }
            let word = String(decoding: text[position..<end], as: UTF16.self)
            let next = skipSpaces(from: end)
            if isMarked || rules.keywords.contains(rules.ignoresCase ? word.lowercased() : word) {
                add(.keyword, to: end)
            } else if rules.hasKeys, at(next) == 58, isSpace(at(next + 1)) || language == .css && at(position - 1) != 46 && isDigit(at(next + 1)) {
                add(.property, to: end)
            } else if at(end) == 40 {
                add(.function, to: end)
            } else if rules.capitalizedTypes, let first = word.unicodeScalars.first, first.properties.isUppercase {
                add(.type, to: end)
            } else {
                position = end
            }
            return true
        }

        // MARK: HTML und XML

        mutating func scanMarkup() {
            while position < text.count {
                if matches("<!--", at: position) {
                    add(.comment, to: end(of: "-->", from: position + 4))
                } else if text[position] == 60, isWord(at(position + 1)) || [33, 47, 63].contains(at(position + 1)) {
                    scanTag()
                } else {
                    position += 1
                }
            }
        }

        mutating func scanTag() {
            var end = position + 2
            while isWord(at(end)) || at(end) == 58 { end += 1 }
            add(.keyword, to: end)
            while position < text.count, text[position] != 62 {
                let unit = text[position]
                if unit == 34 || unit == 39 {
                    add(.string, to: self.end(of: unit == 34 ? "\"" : "'", from: position + 1))
                } else if isWord(unit) {
                    var end = position
                    while isWord(at(end)) || at(end) == 58 { end += 1 }
                    add(.property, to: end)
                } else {
                    position += 1
                }
            }
            if position < text.count { add(.keyword, to: position + 1) }
        }
    }

    private struct Quote {
        let marker: String
        var multiline = false
        var escapes = true
    }

    private struct Rules {
        var lineComments = ["//"]
        var blockComments = true
        var nestedComments = false
        var hashNeedsSpace = false
        var quotes = [Quote(marker: "\""), Quote(marker: "'")]
        var keywords: Set<String> = []
        var ignoresCase = false
        var capitalizedTypes = true
        var dollarInNames = false
        var dashInNames = false
        /// Namen vor einem Doppelpunkt sind Schlüssel.
        var hasKeys = false
        /// Zeichen wie @ oder #, die zusammen mit dem folgenden Namen ein Schlüsselwort bilden.
        var markers: [UInt16] = []

        init(_ language: CodeLanguage) {
            func words(_ list: String) -> Set<String> { Set(list.split(separator: " ").map(String.init)) }
            let at: UInt16 = 64, hash: UInt16 = 35
            let cWords = "auto break case char const continue default do double else enum extern float for goto if inline int long register return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false NULL"
            let scriptWords = "async await break case catch class const continue debugger default delete do else export extends false finally for from function get if import in instanceof let new null of return set static super switch this throw true try typeof undefined var void while yield"
            switch language {
            case .c:
                keywords = words(cWords)
                markers = [hash]
                capitalizedTypes = false
            case .cpp:
                keywords = words(cWords + " alignas alignof catch class concept constexpr const_cast decltype delete dynamic_cast explicit final friend mutable namespace new noexcept nullptr operator override private protected public reinterpret_cast requires static_cast template this throw try typeid typename using virtual co_await co_return co_yield")
                markers = [hash]
            case .csharp:
                keywords = words("abstract as async await base bool break byte case catch char class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach get goto if implicit in init int interface internal is lock long namespace new null object operator out override params private protected public readonly record ref return sbyte sealed set short sizeof static string struct switch this throw true try typeof uint ulong unsafe ushort using var virtual void volatile when where while yield")
                markers = [hash]
            case .css:
                lineComments = []
                capitalizedTypes = false
                dashInNames = true
                hasKeys = true
                markers = [at]
            case .go:
                keywords = words("any bool break byte case chan const continue default defer else error fallthrough false float32 float64 for func go goto if import int int32 int64 interface iota map nil package range return rune select string struct switch true type uint var")
                quotes.append(Quote(marker: "`", multiline: true, escapes: false))
            case .html:
                dashInNames = true
            case .java:
                keywords = words("abstract assert boolean break byte case catch char class const continue default do double else enum extends false final finally float for if implements import instanceof int interface long native new null package private protected public record return sealed short static strictfp super switch synchronized this throw throws transient true try var void volatile while yield")
                quotes.insert(Quote(marker: "\"\"\"", multiline: true), at: 0)
                markers = [at]
            case .javascript, .typescript:
                keywords = words(scriptWords)
                if language == .typescript {
                    keywords.formUnion(words("abstract any as asserts bigint boolean declare enum implements infer interface is keyof module namespace never number object private protected public readonly satisfies string symbol type unique unknown"))
                }
                quotes.append(Quote(marker: "`", multiline: true))
                dollarInNames = true
                markers = [at]
            case .json:
                lineComments = []
                blockComments = false
                quotes = [Quote(marker: "\"")]
                keywords = words("true false null")
                capitalizedTypes = false
            case .kotlin:
                keywords = words("abstract actual annotation as break by catch class companion const constructor continue crossinline data do else enum expect external false final finally for fun if import in infix init inline inner interface internal is it lateinit lazy null object open operator out override package private protected public return sealed super suspend tailrec this throw true try typealias val var vararg when where while")
                quotes.insert(Quote(marker: "\"\"\"", multiline: true, escapes: false), at: 0)
                nestedComments = true
                markers = [at]
            case .php:
                lineComments = ["//", "#"]
                keywords = words("abstract and array as bool break callable case catch class clone const continue declare default do echo else elseif empty enum extends false final finally float fn for foreach function global if implements include include_once instanceof int interface isset list match mixed namespace new null or php print private protected public readonly require require_once return self static string switch this throw trait true try unset use var void while yield")
                quotes = [Quote(marker: "\"", multiline: true), Quote(marker: "'", multiline: true)]
                dollarInNames = true
            case .python:
                lineComments = ["#"]
                blockComments = false
                keywords = words("and as assert async await break case class continue def del elif else except False finally for from global if import in is lambda match None nonlocal not or pass raise return self True try while with yield")
                quotes = [Quote(marker: "\"\"\"", multiline: true), Quote(marker: "'''", multiline: true)] + quotes
                markers = [at]
            case .ruby:
                lineComments = ["#"]
                blockComments = false
                keywords = words("alias and begin break case class def defined? do else elsif end ensure extend false for if in include module next nil not or private protected public raise redo require require_relative rescue retry return self super then true undef unless until when while yield attr_accessor attr_reader attr_writer")
                quotes = [Quote(marker: "\"", multiline: true), Quote(marker: "'", multiline: true)]
                markers = [at]
            case .rust:
                keywords = words("as async await bool break char const continue crate dyn else enum extern f32 f64 false fn for i8 i16 i32 i64 i128 if impl in isize let loop match mod move mut pub ref return self Self static str struct super trait true type u8 u16 u32 u64 u128 union unsafe use usize where while")
                quotes = [Quote(marker: "\"", multiline: true), Quote(marker: "'")]
                nestedComments = true
            case .shell:
                lineComments = ["#"]
                blockComments = false
                hashNeedsSpace = true
                keywords = words("alias break case cd continue do done echo elif else esac eval exec exit export false fi for function if in local printf read readonly return set shift source then trap true unset until while")
                quotes = [Quote(marker: "\"", multiline: true), Quote(marker: "'", multiline: true, escapes: false)]
                capitalizedTypes = false
                dollarInNames = true
                dashInNames = true
            case .sql:
                lineComments = ["--"]
                keywords = words("add all alter and as asc begin between bigint boolean by case cast char check column commit constraint create cross database date decimal default delete desc distinct drop else end exists false foreign from full group having if in index inner insert int integer into is join key left like limit not null numeric offset on or order outer primary references returning right rollback select set table text then timestamp transaction true union unique update using values varchar view when where with")
                ignoresCase = true
                quotes = [Quote(marker: "'", multiline: true, escapes: false), Quote(marker: "\"", escapes: false)]
                capitalizedTypes = false
            case .swift:
                keywords = words("Any Self actor any as associatedtype async await break case catch class consuming continue convenience default defer deinit didSet do else enum extension fallthrough false fileprivate final for func get guard if import in indirect infix init inout internal is isolated lazy let mutating nil nonisolated open operator optional override package postfix precedencegroup prefix private protocol public repeat required rethrows return self sending set some static struct subscript super switch throw throws true try typealias unowned var weak where while willSet")
                quotes = [Quote(marker: "\"\"\"", multiline: true), Quote(marker: "\"")]
                nestedComments = true
                markers = [at, hash]
            case .yaml:
                lineComments = ["#"]
                blockComments = false
                hashNeedsSpace = true
                keywords = words("true false null yes no on off")
                capitalizedTypes = false
                dashInNames = true
                hasKeys = true
            }
        }
    }
}
