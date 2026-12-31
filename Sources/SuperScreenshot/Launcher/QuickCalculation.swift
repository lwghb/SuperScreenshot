import Foundation

enum QuickCalculation: Equatable {
    case value(String)
    case invalid
    case divisionByZero

    static func parse(_ input: String) -> Self? {
        guard let first = input.first, first.isNumber || "=＝.．+＋-－−(（".contains(first),
              input.utf8.count <= 4096 else { return nil }
        let symbols: [Character: Character] = ["×":"*", "÷":"/", "−":"-", "＊":"*", "／":"/",
            "＋":"+", "－":"-", "（":"(", "）":")", "％":"%", "＾":"^", "．":".", "＝":"="]
        var chars = input.map { c -> Character in
            if let digit = c.wholeNumberValue, ("０"..."９").contains(c) { return Character(String(digit)) }
            return symbols[c] ?? c
        }
        let explicit = chars.first == "="
        if explicit { chars.removeFirst() }
        if chars.last == "=" { chars.removeLast() }
        if !explicit {
            guard chars.contains(where: { $0.isNumber }),
                  chars.contains(where: { "+-*/%^()".contains($0) }) || input.last == "=" || input.last == "＝",
                  chars.allSatisfy({ $0.isWhitespace || "0123456789.+-*/%^()".contains($0) }) else { return nil }
        }
        guard chars.count <= 1000 else { return .invalid }
        var parser = Parser(chars: chars)
        do {
            var value = try parser.sum(0)
            parser.skipSpaces()
            guard parser.index == chars.count, !value.isNaN else { return .invalid }
            // Trim division noise without rounding large integer results.
            var rounded = Decimal()
            let scale = max(14, 14 - value.exponent - value.significand.description.count)
            NSDecimalRound(&rounded, &value, min(128, scale), .plain)
            return .value(NSDecimalNumber(decimal: rounded).stringValue)
        } catch Failure.zero { return .divisionByZero }
        catch { return .invalid }
    }

    private enum Failure: Error { case syntax, zero }

    private struct Parser {
        let chars: [Character]
        var index = 0

        mutating func skipSpaces() {
            while index < chars.count && chars[index].isWhitespace { index += 1 }
        }

        mutating func take(_ c: Character) -> Bool {
            skipSpaces()
            guard index < chars.count && chars[index] == c else { return false }
            index += 1
            return true
        }

        mutating func sum(_ depth: Int) throws -> Decimal {
            var value = try product(depth)
            while true {
                if take("+") { value += try product(depth) }
                else if take("-") { value -= try product(depth) }
                else { return value }
            }
        }

        mutating func product(_ depth: Int) throws -> Decimal {
            var value = try unary(depth)
            while true {
                if take("*") { value *= try unary(depth) }
                else if take("/") {
                    let divisor = try unary(depth)
                    guard divisor != 0 else { throw Failure.zero }
                    value /= divisor
                } else { return value }
            }
        }

        mutating func unary(_ depth: Int) throws -> Decimal {
            guard depth < 64 else { throw Failure.syntax }
            if take("-") { return -(try unary(depth + 1)) }
            if take("+") { return try unary(depth + 1) }
            var value: Decimal
            if take("(") {
                value = try sum(depth + 1)
                guard take(")") else { throw Failure.syntax }
            } else {
                let start = index
                while index < chars.count && chars[index].isASCII && chars[index].isNumber { index += 1 }
                if index < chars.count && chars[index] == "." {
                    index += 1
                    while index < chars.count && chars[index].isASCII && chars[index].isNumber { index += 1 }
                }
                let literal = String(chars[start..<index])
                guard !literal.isEmpty, literal != ".", literal.count <= 38,
                      let n = Decimal(string: literal, locale: Locale(identifier: "en_US_POSIX")) else {
                    throw Failure.syntax
                }
                value = n
            }
            while take("%") { value /= 100 }
            if take("^") {
                let exponent = try unary(depth + 1)
                guard !value.isNaN, !exponent.isNaN else { throw Failure.syntax }
                if value == 0 && exponent < 0 { throw Failure.zero }
                let power = NSDecimalNumber(decimal: exponent)
                if abs(exponent) <= 128, Decimal(power.intValue) == exponent {
                    let result = pow(value, abs(power.intValue))
                    guard !result.isNaN, result != 0 || value == 0 else { throw Failure.syntax }
                    value = exponent < 0 ? 1 / result : result
                } else {
                    let result = pow(NSDecimalNumber(decimal: value).doubleValue, power.doubleValue)
                    guard result.isFinite, result != 0 || value == 0,
                          let n = Decimal(string: String(result), locale: Locale(identifier: "en_US_POSIX")) else {
                        throw Failure.syntax
                    }
                    value = n
                }
            }
            guard !value.isNaN else { throw Failure.syntax }
            return value
        }
    }
}
