// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

import Foundation

public enum ExpressionError: Error, LocalizedError {
    case syntaxError(String)
    case undefinedVariable(String)
    case invalidOperation(String)

    public var errorDescription: String? {
        switch self {
        case .syntaxError(let m): return "Expression syntax error: \(m)"
        case .undefinedVariable(let v): return "Variable '\(v)' is not defined"
        case .invalidOperation(let m): return "Invalid expression operation: \(m)"
        }
    }
}

public final class VariableScope: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: PADValue] = [:]
    private var canonicalByLower: [String: String] = [:]

    public var values: [String: PADValue] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public init(initial: [String: PADValue] = [:]) {
        for (k, v) in initial {
            set(k, value: v)
        }
    }

    public func normalizedKey(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("%") && trimmed.hasSuffix("%") && trimmed.count >= 2 {
            return String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public func get(_ name: String) -> PADValue? {
        let key = normalizedKey(name)
        guard !key.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let exact = storage[key] { return exact }
        if let canonical = canonicalByLower[key.lowercased()] {
            return storage[canonical]
        }
        return nil
    }

    public func set(_ name: String, value: PADValue) {
        let key = normalizedKey(name)
        guard !key.isEmpty else { return }
        let lower = key.lowercased()
        lock.lock()
        defer { lock.unlock() }
        if let existing = canonicalByLower[lower] {
            storage[existing] = value
        } else {
            canonicalByLower[lower] = key
            storage[key] = value
        }
    }

    public func remove(_ name: String) {
        let key = normalizedKey(name)
        guard !key.isEmpty else { return }
        let lower = key.lowercased()
        lock.lock()
        defer { lock.unlock() }
        if let existing = canonicalByLower.removeValue(forKey: lower) {
            storage.removeValue(forKey: existing)
        }
    }

    public var sortedPairs: [(key: String, value: PADValue)] {
        lock.lock()
        let copy = storage
        lock.unlock()
        return copy.sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }
}

public enum ExpressionEvaluator {
    /// Evaluates a parameter value:
    /// - If the whole string is a single `%expr%` token, returns the exact typed `PADValue`.
    /// - If the string contains mixed text and `%expr%` interpolations, returns `.text(interpolated)`.
    /// - If the string has `%%`, unescapes to `%`.
    public static func evaluateParameter(_ raw: String, scope: VariableScope) throws -> PADValue {
        let segments = parseTemplateSegments(raw)
        if segments.count == 1, case .expression(let inner) = segments[0] {
            return try evaluateExpression(inner, scope: scope)
        }
        var out = ""
        for seg in segments {
            switch seg {
            case .literal(let s):
                out += s
            case .expression(let inner):
                let val = try evaluateExpression(inner, scope: scope)
                out += val.asString
            }
        }
        return .text(out)
    }

    public static func evaluateString(_ raw: String, scope: VariableScope) throws -> String {
        try evaluateParameter(raw, scope: scope).asString
    }

    public static func evaluateBool(_ raw: String, scope: VariableScope) throws -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("%") && trimmed.hasSuffix("%") && trimmed.count >= 2 {
            return try evaluateParameter(trimmed, scope: scope).asBool
        }
        return try evaluateParameter(raw, scope: scope).asBool
    }

    public static func evaluateDouble(_ raw: String, scope: VariableScope) throws -> Double {
        let val = try evaluateParameter(raw, scope: scope)
        if let d = val.asDouble, d.isFinite { return d }
        throw ExpressionError.invalidOperation("Expected finite numeric value, got '\(val.asString)'")
    }

    public static func evaluateInt(_ raw: String, scope: VariableScope) throws -> Int {
        let d = try evaluateDouble(raw, scope: scope)
        guard d >= Double(Int.min), d < Double(Int.max) else {
            throw ExpressionError.invalidOperation("Numeric value \(d) is out of integer range")
        }
        return Int(d)
    }

    public static func evaluateCondition(
        lhsRaw: String,
        op: String,
        rhsRaw: String,
        scope: VariableScope,
        ignoreCase: Bool = false
    ) throws -> Bool {
        let lhs = try evaluateParameter(lhsRaw, scope: scope)
        let normalizedOp = op.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if normalizedOp == "is empty" {
            return isEmptyValue(lhs)
        }
        if normalizedOp == "is not empty" {
            return !isEmptyValue(lhs)
        }

        let rhs = try evaluateParameter(rhsRaw, scope: scope)
        return try evaluateConditionValues(lhs: lhs, op: normalizedOp, rhs: rhs, ignoreCase: ignoreCase)
    }

    public static func evaluateConditionValues(
        lhs: PADValue,
        op rawOp: String,
        rhs: PADValue,
        ignoreCase: Bool = false
    ) throws -> Bool {
        let normalizedOp = rawOp.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalizedOp {
        case "is empty":
            return isEmptyValue(lhs)
        case "is not empty":
            return !isEmptyValue(lhs)
        case "=", "==", "equal to", "equal to (=)", "equals":
            return areEqual(lhs, rhs, ignoreCase: ignoreCase)
        case "<>", "!=", "not equal to", "not equal to (<>)", "not equals":
            return !areEqual(lhs, rhs, ignoreCase: ignoreCase)
        case ">", "greater than", "greater than (>)":
            return compareValues(lhs, rhs, ignoreCase: ignoreCase) == .orderedDescending
        case ">=", "greater than or equal to", "greater than or equal to (>=)":
            guard let c = compareValues(lhs, rhs, ignoreCase: ignoreCase) else { return false }
            return c == .orderedDescending || c == .orderedSame
        case "<", "less than", "less than (<)":
            return compareValues(lhs, rhs, ignoreCase: ignoreCase) == .orderedAscending
        case "<=", "less than or equal to", "less than or equal to (<=)":
            guard let c = compareValues(lhs, rhs, ignoreCase: ignoreCase) else { return false }
            return c == .orderedAscending || c == .orderedSame
        case "contains":
            if case .list(let items) = lhs {
                return items.contains { areEqual($0, rhs, ignoreCase: ignoreCase) }
            }
            return lhs.asString.localizedCaseInsensitiveContains(rhs.asString)
        case "does not contain", "not contains":
            if case .list(let items) = lhs {
                return !items.contains { areEqual($0, rhs, ignoreCase: ignoreCase) }
            }
            return !lhs.asString.localizedCaseInsensitiveContains(rhs.asString)
        case "starts with", "startswith":
            return ignoreCase
                ? lhs.asString.lowercased().hasPrefix(rhs.asString.lowercased())
                : lhs.asString.hasPrefix(rhs.asString)
        case "does not start with":
            return ignoreCase
                ? !lhs.asString.lowercased().hasPrefix(rhs.asString.lowercased())
                : !lhs.asString.hasPrefix(rhs.asString)
        case "ends with", "endswith":
            return ignoreCase
                ? lhs.asString.lowercased().hasSuffix(rhs.asString.lowercased())
                : lhs.asString.hasSuffix(rhs.asString)
        case "does not end with":
            return ignoreCase
                ? !lhs.asString.lowercased().hasSuffix(rhs.asString.lowercased())
                : !lhs.asString.hasSuffix(rhs.asString)
        case "regex match", "matches regex":
            let opts: NSRegularExpression.Options = ignoreCase ? [.caseInsensitive] : []
            let regex = try NSRegularExpression(pattern: rhs.asString, options: opts)
            let s = lhs.asString
            return regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
        default:
            throw ExpressionError.invalidOperation("Unknown condition operator '\(rawOp)'")
        }
    }

    private static func isEmptyValue(_ val: PADValue) -> Bool {
        switch val {
        case .empty: return true
        case .text(let s): return s.isEmpty
        case .list(let l): return l.isEmpty
        case .object(let o): return o.isEmpty
        case .dataTable(let t): return t.rows.isEmpty
        case .dataRow(let r): return r.values.isEmpty
        default: return false
        }
    }

    public static func areEqual(_ a: PADValue, _ b: PADValue, ignoreCase: Bool = false) -> Bool {
        switch (a, b) {
        case (.empty, .empty):
            return true
        case (.number(let x), .number(let y)):
            return x == y
        case (.boolean(let x), .boolean(let y)):
            return x == y
        case (.date(let d1), .date(let d2)):
            return d1 == d2
        case (.object(let o1), .object(let o2)):
            return o1 == o2
        case (.dataRow(let r1), .dataRow(let r2)):
            return r1 == r2
        case (.dataTable(let t1), .dataTable(let t2)):
            return t1 == t2
        case (.number(let x), .text(let s)), (.text(let s), .number(let x)):
            if let y = Double(s.trimmingCharacters(in: .whitespaces)), y.isFinite {
                return x == y
            }
            return ignoreCase
                ? a.asString.caseInsensitiveCompare(b.asString) == .orderedSame
                : a.asString == b.asString
        case (.boolean(let x), .text(let s)), (.text(let s), .boolean(let x)):
            let lower = s.trimmingCharacters(in: .whitespaces).lowercased()
            if lower == "true" { return x == true }
            if lower == "false" { return x == false }
            return false
        case (.list(let l1), .list(let l2)):
            return l1 == l2
        default:
            return ignoreCase
                ? a.asString.caseInsensitiveCompare(b.asString) == .orderedSame
                : a.asString == b.asString
        }
    }

    private static func numericOperand(_ v: PADValue) -> Double? {
        switch v {
        case .number(let d): return d
        case .text(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let d = Double(trimmed) else { return nil }
            return d
        default: return nil
        }
    }

    private static func compareValues(_ a: PADValue, _ b: PADValue, ignoreCase: Bool = false) -> ComparisonResult? {
        if let da = numericOperand(a), let db = numericOperand(b) {
            if da.isNaN || db.isNaN { return nil }
            if da < db { return .orderedAscending }
            if da > db { return .orderedDescending }
            return .orderedSame
        }
        if let d1 = a.asDate, let d2 = b.asDate {
            return d1.compare(d2)
        }
        return ignoreCase
            ? a.asString.caseInsensitiveCompare(b.asString)
            : a.asString.compare(b.asString)
    }

    // MARK: - Template Parser

    private enum TemplateSegment {
        case literal(String)
        case expression(String)
    }

    private static func parseTemplateSegments(_ input: String) -> [TemplateSegment] {
        var segments: [TemplateSegment] = []
        var currentLiteral = ""
        var i = input.startIndex

        while i < input.endIndex {
            let ch = input[i]
            if ch == "%" {
                let nextIdx = input.index(after: i)
                if nextIdx < input.endIndex && input[nextIdx] == "%" {
                    currentLiteral.append("%")
                    i = input.index(after: nextIdx)
                    continue
                }

                // Treat trailing percentage signs after numbers (e.g. "50%, 60%" or "50% off") as literals.
                let prevChar: Character? = i > input.startIndex ? input[input.index(before: i)] : nil
                let nextChar: Character? = nextIdx < input.endIndex ? input[nextIdx] : nil
                if let p = prevChar, p.isNumber,
                   nextChar == nil || nextChar!.isWhitespace || nextChar == "," || nextChar == "." || nextChar == ";" || nextChar == ")" || nextChar == "]" {
                    currentLiteral.append("%")
                    i = nextIdx
                    continue
                }

                if nextIdx >= input.endIndex || input[nextIdx].isNewline {
                    currentLiteral.append("%")
                    i = nextIdx
                    continue
                }

                // Allow leading space inside `% x + 1 %` only if a closing `%` exists and it is not prose after a percent sign.
                if let n = nextChar, (n == "," || n == ";" || n == ")" || n == "]" || n == "}") {
                    currentLiteral.append("%")
                    i = nextIdx
                    continue
                }
                if let n = nextChar, n.isWhitespace, prevChar != nil && !(prevChar!.isWhitespace || prevChar == ":" || prevChar == "=") {
                    currentLiteral.append("%")
                    i = nextIdx
                    continue
                }

                // Scan until matching closing `%` outside quotes on the same line.
                // A `%` surrounded by spaces (` % `) is treated as a modulo operator if another `%` closes the expression on the same line.
                var scan = nextIdx
                var quoteChar: Character? = nil
                var foundClose: String.Index? = nil
                var bracketDepth = 0
                var braceDepth = 0
                var parenDepth = 0

                while scan < input.endIndex {
                    let c = input[scan]
                    if c.isNewline && quoteChar == nil {
                        break
                    }
                    if let q = quoteChar {
                        if c == "\\" {
                            let afterEsc = input.index(after: scan)
                            if afterEsc < input.endIndex {
                                scan = input.index(after: afterEsc)
                                continue
                            }
                        } else if c == q {
                            // PAD doubled single-quote escape '' inside single-quoted strings.
                            let afterQuote = input.index(after: scan)
                            if q == "'", afterQuote < input.endIndex, input[afterQuote] == "'" {
                                scan = input.index(after: afterQuote)
                                continue
                            }
                            quoteChar = nil
                        }
                    } else {
                        if c == "'" || c == "\"" {
                            quoteChar = c
                        } else if c == "[" {
                            bracketDepth += 1
                        } else if c == "]" && bracketDepth > 0 {
                            bracketDepth -= 1
                        } else if c == "{" {
                            braceDepth += 1
                        } else if c == "}" && braceDepth > 0 {
                            braceDepth -= 1
                        } else if c == "(" {
                            parenDepth += 1
                        } else if c == ")" && parenDepth > 0 {
                            parenDepth -= 1
                        } else if c == "%" && bracketDepth == 0 && braceDepth == 0 && parenDepth == 0 {
                            let beforeC = scan > nextIdx ? input[input.index(before: scan)] : nil
                            let afterIdx = input.index(after: scan)
                            let afterC = afterIdx < input.endIndex ? input[afterIdx] : nil
                            let isModuloOp = (beforeC?.isWhitespace == true)
                                && (afterC?.isWhitespace == true)
                                && hasClosingPercentLaterOnLine(input, from: afterIdx)
                            if !isModuloOp {
                                foundClose = scan
                                break
                            }
                        }
                    }
                    scan = input.index(after: scan)
                }

                if let close = foundClose {
                    if !currentLiteral.isEmpty {
                        segments.append(.literal(currentLiteral))
                        currentLiteral = ""
                    }
                    let expr = String(input[nextIdx..<close])
                    segments.append(.expression(expr))
                    i = input.index(after: close)
                } else {
                    currentLiteral.append(ch)
                    i = nextIdx
                }
            } else {
                currentLiteral.append(ch)
                i = input.index(after: i)
            }
        }
        if !currentLiteral.isEmpty || segments.isEmpty {
            segments.append(.literal(currentLiteral))
        }
        return segments
    }

    private static func hasClosingPercentLaterOnLine(_ input: String, from start: String.Index) -> Bool {
        var idx = start
        var quoteChar: Character? = nil
        while idx < input.endIndex {
            let c = input[idx]
            if c.isNewline && quoteChar == nil { return false }
            if let q = quoteChar {
                if c == q { quoteChar = nil }
            } else if c == "'" || c == "\"" {
                quoteChar = c
            } else if c == "%" {
                return true
            }
            idx = input.index(after: idx)
        }
        return false
    }

    // MARK: - Expression Lexer & Recursive Descent Parser

    private enum Token: Equatable {
        case number(Double)
        case string(String)
        case identifier(String)
        case bool(Bool)
        case emptyLiteral
        case plus, minus, star, slash, percent
        case eq, neq, lt, lte, gt, gte
        case andOp, orOp, notOp
        case lparen, rparen, lbracket, rbracket, lbrace, rbrace, dot, comma, colon, caret
        case eof

        var propertyName: String? {
            switch self {
            case .identifier(let s): return s
            case .bool(true): return "true"
            case .bool(false): return "false"
            case .emptyLiteral: return "empty"
            case .andOp: return "and"
            case .orOp: return "or"
            case .notOp: return "not"
            default: return nil
            }
        }
    }

    public static func evaluateExpression(_ expr: String, scope: VariableScope) throws -> PADValue {
        let trimmed = expr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .text("") }
        let tokens = try tokenize(trimmed)
        var parser = ExprParser(tokens: tokens, scope: scope)
        let result = try parser.parseOr(evaluate: true)
        if parser.peek() != .eof {
            throw ExpressionError.syntaxError("Unexpected token near '\(trimmed)'")
        }
        return result
    }

    private static func tokenize(_ src: String) throws -> [Token] {
        var tokens: [Token] = []
        var idx = src.startIndex

        while idx < src.endIndex {
            let ch = src[idx]
            if ch.isWhitespace {
                idx = src.index(after: idx)
                continue
            }
            if ch == "'" || ch == "\"" {
                let quote = ch
                idx = src.index(after: idx)
                var str = ""
                var closed = false
                while idx < src.endIndex {
                    let c = src[idx]
                    if c == "\\" {
                        let next = src.index(after: idx)
                        if next < src.endIndex {
                            let esc = src[next]
                            switch esc {
                            case "n": str.append("\n")
                            case "t": str.append("\t")
                            case "r": str.append("\r")
                            default: str.append(esc)
                            }
                            idx = src.index(after: next)
                            continue
                        }
                    }
                    if c == quote {
                        let next = src.index(after: idx)
                        // PAD doubled single-quote escaping: 'it''s' -> it's
                        if quote == "'", next < src.endIndex, src[next] == "'" {
                            str.append("'")
                            idx = src.index(after: next)
                            continue
                        }
                        closed = true
                        idx = next
                        break
                    }
                    str.append(c)
                    idx = src.index(after: idx)
                }
                if !closed {
                    throw ExpressionError.syntaxError("Unterminated string literal")
                }
                tokens.append(.string(str))
                continue
            }

            let isLeadingDotNumber: Bool = {
                guard ch == "." else { return false }
                let next = src.index(after: idx)
                return next < src.endIndex && src[next].isNumber
            }()

            if ch.isNumber || isLeadingDotNumber {
                var end = idx
                var seenDot = (ch == ".")
                if seenDot { end = src.index(after: end) }
                while end < src.endIndex {
                    let c = src[end]
                    if c.isNumber {
                        end = src.index(after: end)
                    } else if c == "." && !seenDot {
                        let afterDot = src.index(after: end)
                        if afterDot < src.endIndex && src[afterDot].isNumber {
                            seenDot = true
                            end = afterDot
                        } else {
                            break
                        }
                    } else {
                        break
                    }
                }
                // Optional scientific notation exponent (e.g., 1e5, 2.5e-3)
                if end < src.endIndex && (src[end] == "e" || src[end] == "E") {
                    var expScan = src.index(after: end)
                    if expScan < src.endIndex && (src[expScan] == "+" || src[expScan] == "-") {
                        expScan = src.index(after: expScan)
                    }
                    if expScan < src.endIndex && src[expScan].isNumber {
                        while expScan < src.endIndex && src[expScan].isNumber {
                            expScan = src.index(after: expScan)
                        }
                        end = expScan
                    }
                }
                let numStr = String(src[idx..<end])
                guard let val = Double(numStr), val.isFinite else {
                    throw ExpressionError.syntaxError("Invalid number '\(numStr)'")
                }
                tokens.append(.number(val))
                idx = end
                continue
            }

            if ch.isLetter || ch == "_" {
                var end = idx
                while end < src.endIndex && (src[end].isLetter || src[end].isNumber || src[end] == "_") {
                    end = src.index(after: end)
                }
                let ident = String(src[idx..<end])
                switch ident.lowercased() {
                case "true": tokens.append(.bool(true))
                case "false": tokens.append(.bool(false))
                case "empty", "null", "nil": tokens.append(.emptyLiteral)
                case "and": tokens.append(.andOp)
                case "or": tokens.append(.orOp)
                case "not": tokens.append(.notOp)
                case "mod": tokens.append(.percent)
                default: tokens.append(.identifier(ident))
                }
                idx = end
                continue
            }

            let next = src.index(after: idx)
            let twoChar = next < src.endIndex ? String(src[idx...next]) : ""
            switch twoChar {
            case "==": tokens.append(.eq); idx = src.index(after: next); continue
            case "<>", "!=": tokens.append(.neq); idx = src.index(after: next); continue
            case "<=": tokens.append(.lte); idx = src.index(after: next); continue
            case ">=": tokens.append(.gte); idx = src.index(after: next); continue
            case "&&": tokens.append(.andOp); idx = src.index(after: next); continue
            case "||": tokens.append(.orOp); idx = src.index(after: next); continue
            default: break
            }

            switch ch {
            case "+": tokens.append(.plus)
            case "-": tokens.append(.minus)
            case "*": tokens.append(.star)
            case "/": tokens.append(.slash)
            case "%": tokens.append(.percent)
            case "=": tokens.append(.eq)
            case "<": tokens.append(.lt)
            case ">": tokens.append(.gt)
            case "!": tokens.append(.notOp)
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            case "[": tokens.append(.lbracket)
            case "]": tokens.append(.rbracket)
            case "{": tokens.append(.lbrace)
            case "}": tokens.append(.rbrace)
            case ".": tokens.append(.dot)
            case ",": tokens.append(.comma)
            case ":": tokens.append(.colon)
            case "^": tokens.append(.caret)
            default:
                throw ExpressionError.syntaxError("Unexpected character '\(ch)'")
            }
            idx = next
        }

        tokens.append(.eof)
        return tokens
    }

    private struct ExprParser {
        let tokens: [Token]
        let scope: VariableScope
        var pos: Int = 0

        func peek(_ offset: Int = 0) -> Token {
            let i = pos + offset
            return i < tokens.count ? tokens[i] : .eof
        }

        mutating func advance() -> Token {
            let t = peek()
            if pos < tokens.count - 1 { pos += 1 }
            return t
        }

        mutating func parseOr(evaluate: Bool) throws -> PADValue {
            var left = try parseAnd(evaluate: evaluate)
            while peek() == .orOp {
                _ = advance()
                let shouldEvalRight = evaluate && !left.asBool
                let right = try parseAnd(evaluate: shouldEvalRight)
                if evaluate {
                    left = .boolean(left.asBool || right.asBool)
                }
            }
            return left
        }

        mutating func parseAnd(evaluate: Bool) throws -> PADValue {
            var left = try parseComparison(evaluate: evaluate)
            while peek() == .andOp {
                _ = advance()
                let shouldEvalRight = evaluate && left.asBool
                let right = try parseComparison(evaluate: shouldEvalRight)
                if evaluate {
                    left = .boolean(left.asBool && right.asBool)
                }
            }
            return left
        }

        mutating func parseComparison(evaluate: Bool) throws -> PADValue {
            var left = try parseAdditive(evaluate: evaluate)
            while true {
                switch peek() {
                case .eq:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate { left = .boolean(ExpressionEvaluator.areEqual(left, right)) }
                case .neq:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate { left = .boolean(!ExpressionEvaluator.areEqual(left, right)) }
                case .lt:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate { left = .boolean(ExpressionEvaluator.compareValues(left, right) == .orderedAscending) }
                case .lte:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate {
                        if let c = ExpressionEvaluator.compareValues(left, right) {
                            left = .boolean(c == .orderedAscending || c == .orderedSame)
                        } else {
                            left = .boolean(false)
                        }
                    }
                case .gt:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate { left = .boolean(ExpressionEvaluator.compareValues(left, right) == .orderedDescending) }
                case .gte:
                    _ = advance()
                    let right = try parseAdditive(evaluate: evaluate)
                    if evaluate {
                        if let c = ExpressionEvaluator.compareValues(left, right) {
                            left = .boolean(c == .orderedDescending || c == .orderedSame)
                        } else {
                            left = .boolean(false)
                        }
                    }
                default:
                    return left
                }
            }
        }

        mutating func parseAdditive(evaluate: Bool) throws -> PADValue {
            var left = try parseMultiplicative(evaluate: evaluate)
            while true {
                switch peek() {
                case .plus:
                    _ = advance()
                    let right = try parseMultiplicative(evaluate: evaluate)
                    guard evaluate else { continue }
                    if case .list(let l1) = left, case .list(let l2) = right {
                        left = .list(l1 + l2)
                    } else if case .text = left {
                        left = .text(left.asString + right.asString)
                    } else if case .text = right {
                        left = .text(left.asString + right.asString)
                    } else if let a = left.asDouble, let b = right.asDouble {
                        left = .number(a + b)
                    } else {
                        left = .text(left.asString + right.asString)
                    }
                case .minus:
                    _ = advance()
                    let right = try parseMultiplicative(evaluate: evaluate)
                    guard evaluate else { continue }
                    guard let a = left.asDouble, let b = right.asDouble else {
                        throw ExpressionError.invalidOperation("Cannot subtract non-numeric values")
                    }
                    left = .number(a - b)
                default:
                    return left
                }
            }
        }

        mutating func parseMultiplicative(evaluate: Bool) throws -> PADValue {
            var left = try parseUnary(evaluate: evaluate)
            while true {
                switch peek() {
                case .star:
                    _ = advance()
                    let right = try parseUnary(evaluate: evaluate)
                    guard evaluate else { continue }
                    guard let a = left.asDouble, let b = right.asDouble else {
                        throw ExpressionError.invalidOperation("Cannot multiply non-numeric values")
                    }
                    left = .number(a * b)
                case .slash:
                    _ = advance()
                    let right = try parseUnary(evaluate: evaluate)
                    guard evaluate else { continue }
                    guard let a = left.asDouble, let b = right.asDouble else {
                        throw ExpressionError.invalidOperation("Cannot divide non-numeric values")
                    }
                    guard b != 0 else {
                        throw ExpressionError.invalidOperation("Division by zero")
                    }
                    left = .number(a / b)
                case .percent:
                    _ = advance()
                    let right = try parseUnary(evaluate: evaluate)
                    guard evaluate else { continue }
                    guard let a = left.asDouble, let b = right.asDouble, b != 0 else {
                        throw ExpressionError.invalidOperation("Invalid modulo operands")
                    }
                    left = .number(a.truncatingRemainder(dividingBy: b))
                default:
                    return left
                }
            }
        }

        mutating func parseUnary(evaluate: Bool) throws -> PADValue {
            switch peek() {
            case .plus:
                _ = advance()
                let val = try parseUnary(evaluate: evaluate)
                guard evaluate else { return .empty }
                guard let d = val.asDouble else {
                    throw ExpressionError.invalidOperation("Unary '+' requires numeric value")
                }
                return .number(d)
            case .minus:
                _ = advance()
                let val = try parseUnary(evaluate: evaluate)
                guard evaluate else { return .empty }
                guard let d = val.asDouble else {
                    throw ExpressionError.invalidOperation("Unary '-' requires numeric value")
                }
                return .number(-d)
            case .notOp:
                _ = advance()
                let val = try parseUnary(evaluate: evaluate)
                return evaluate ? .boolean(!val.asBool) : .empty
            default:
                return try parsePostfix(evaluate: evaluate)
            }
        }

        mutating func parsePostfix(evaluate: Bool) throws -> PADValue {
            var value = try parsePrimary(evaluate: evaluate)
            while true {
                switch peek() {
                case .dot:
                    _ = advance()
                    guard let prop = advance().propertyName else {
                        throw ExpressionError.syntaxError("Expected property name after '.'")
                    }
                    if evaluate {
                        value = value.property(named: prop) ?? .empty
                    }
                case .lbracket:
                    _ = advance()
                    // Support both single index (`[idx]` / `['key']`) and PAD slicing (`[start:end]`, `[:end]`, `[start:]`).
                    if peek() == .colon {
                        _ = advance()
                        let endVal: PADValue? = (peek() == .rbracket) ? nil : try parseOr(evaluate: evaluate)
                        guard advance() == .rbracket else {
                            throw ExpressionError.syntaxError("Expected ']'")
                        }
                        if evaluate {
                            value = value.slice(start: nil, end: endVal?.asInt) ?? .empty
                        }
                    } else {
                        let firstExpr = try parseOr(evaluate: evaluate)
                        if peek() == .colon {
                            _ = advance()
                            let endVal: PADValue? = (peek() == .rbracket) ? nil : try parseOr(evaluate: evaluate)
                            guard advance() == .rbracket else {
                                throw ExpressionError.syntaxError("Expected ']'")
                            }
                            if evaluate {
                                value = value.slice(start: firstExpr.asInt, end: endVal?.asInt) ?? .empty
                            }
                        } else {
                            guard advance() == .rbracket else {
                                throw ExpressionError.syntaxError("Expected ']'")
                            }
                            if evaluate {
                                value = value.subscriptValue(firstExpr) ?? .empty
                            }
                        }
                    }
                default:
                    return value
                }
            }
        }

        mutating func parsePrimary(evaluate: Bool) throws -> PADValue {
            switch advance() {
            case .number(let d):
                return .number(d)
            case .string(let s):
                return .text(s)
            case .bool(let b):
                return .boolean(b)
            case .emptyLiteral:
                return .empty
            case .lparen:
                let inner = try parseOr(evaluate: evaluate)
                guard advance() == .rparen else {
                    throw ExpressionError.syntaxError("Expected ')'")
                }
                return inner
            case .lbracket:
                return try parseListLiteral(evaluate: evaluate)
            case .lbrace:
                return try parseBraceLiteral(evaluate: evaluate)
            case .identifier(let name):
                if peek() == .lparen {
                    return try parseFunctionCall(name: name, evaluate: evaluate)
                }
                guard evaluate else { return .empty }
                if let val = scope.get(name) {
                    return val
                }
                switch name.lowercased() {
                case "currentdatetime": return .date(Date())
                case "newline": return .text("\n")
                case "tab": return .text("\t")
                case "userhome": return .text(NSHomeDirectory())
                default:
                    return .empty
                }
            default:
                throw ExpressionError.syntaxError("Unexpected token in expression")
            }
        }

        mutating func parseListLiteral(evaluate: Bool) throws -> PADValue {
            var items: [PADValue] = []
            if peek() != .rbracket {
                while true {
                    let el = try parseOr(evaluate: evaluate)
                    if evaluate { items.append(el) }
                    if peek() == .comma {
                        _ = advance()
                        if peek() == .rbracket { break }
                    } else {
                        break
                    }
                }
            }
            guard advance() == .rbracket else {
                throw ExpressionError.syntaxError("Expected ']' at end of list literal")
            }
            return evaluate ? .list(items) : .empty
        }

        /// Parses PAD `{ 'k': v }` custom object literals and `{ ^['Col1', 'Col2'], ['v1', 'v2'] }` DataTable literals.
        mutating func parseBraceLiteral(evaluate: Bool) throws -> PADValue {
            if peek() == .rbrace {
                _ = advance()
                return .object([:])
            }
            if peek() == .caret {
                _ = advance()
                guard advance() == .lbracket else {
                    throw ExpressionError.syntaxError("Expected '[' after '^' in DataTable header literal")
                }
                let headerVal = try parseListLiteral(evaluate: evaluate)
                let columns = headerVal.asList.map(\.asString)
                var rows: [[PADValue]] = []
                while peek() == .comma {
                    _ = advance()
                    if peek() == .rbrace { break }
                    guard advance() == .lbracket else {
                        throw ExpressionError.syntaxError("Expected '[' for DataTable row literal")
                    }
                    let rowVal = try parseListLiteral(evaluate: evaluate)
                    if evaluate { rows.append(rowVal.asList) }
                }
                guard advance() == .rbrace else {
                    throw ExpressionError.syntaxError("Expected '}' at end of DataTable literal")
                }
                return evaluate ? .dataTable(PADDataTable(columns: columns, rows: rows)) : .empty
            }

            var dict: [String: PADValue] = [:]
            while true {
                let keyToken = advance()
                let key: String
                switch keyToken {
                case .string(let s): key = s
                default:
                    if let prop = keyToken.propertyName {
                        key = prop
                    } else {
                        throw ExpressionError.syntaxError("Expected property name or string key in object literal")
                    }
                }
                guard advance() == .colon else {
                    throw ExpressionError.syntaxError("Expected ':' after key '\(key)' in object literal")
                }
                let val = try parseOr(evaluate: evaluate)
                if evaluate { dict[key] = val }
                if peek() == .comma {
                    _ = advance()
                    if peek() == .rbrace { break }
                } else {
                    break
                }
            }
            guard advance() == .rbrace else {
                throw ExpressionError.syntaxError("Expected '}' at end of object literal")
            }
            return evaluate ? .object(dict) : .empty
        }

        mutating func parseFunctionCall(name: String, evaluate: Bool) throws -> PADValue {
            _ = advance()
            var args: [PADValue] = []
            if peek() != .rparen {
                while true {
                    let arg = try parseOr(evaluate: evaluate)
                    if evaluate { args.append(arg) }
                    if peek() == .comma {
                        _ = advance()
                    } else {
                        break
                    }
                }
            }
            guard advance() == .rparen else {
                throw ExpressionError.syntaxError("Expected ')' after function arguments")
            }
            guard evaluate else { return .empty }

            switch name.lowercased() {
            case "length", "len":
                guard let first = args.first else { return .number(0) }
                switch first {
                case .list(let l): return .number(Double(l.count))
                case .dataTable(let t): return .number(Double(t.rowsCount))
                case .dataRow(let r): return .number(Double(r.values.count))
                default: return .number(Double(first.asString.count))
                }
            case "trim":
                return .text(args.first?.asString.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            case "upper", "toupper":
                return .text(args.first?.asString.uppercased() ?? "")
            case "lower", "tolower":
                return .text(args.first?.asString.lowercased() ?? "")
            case "round":
                let val = args.first?.asDouble ?? 0
                let places = args.count > 1 ? (args[1].asInt ?? 0) : 0
                let factor = pow(10.0, Double(places))
                return .number((val * factor).rounded() / factor)
            case "abs":
                return .number(abs(args.first?.asDouble ?? 0))
            case "int":
                guard let i = args.first?.asInt else {
                    throw ExpressionError.invalidOperation("int() requires a finite numeric argument")
                }
                return .number(Double(i))
            case "str", "text":
                return .text(args.first?.asString ?? "")
            case "now":
                return .date(Date())
            case "today":
                return .date(Calendar.current.startOfDay(for: Date()))
            case "contains":
                guard args.count >= 2 else { return .boolean(false) }
                return .boolean(args[0].asString.localizedCaseInsensitiveContains(args[1].asString))
            default:
                throw ExpressionError.invalidOperation("Unknown function '\(name)'")
            }
        }
    }
}
