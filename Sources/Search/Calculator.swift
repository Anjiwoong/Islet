import Foundation

/// 검색창 계산기: 사칙연산·괄호·거듭제곱·퍼센트 (순수 — 테스트 대상).
///
/// - `200 + 10%` 는 200 의 10% 를 더한 220, `200 * 10%` 는 20, `50%` 처럼 퍼센트만 쓰면 0.5.
/// - ×·÷·−, 천 단위 쉼표(1,000), `**`, `π`/`pi` 를 받는다.
/// - 연산자가 하나도 없는 그냥 숫자는 계산으로 보지 않는다 (nil).
public enum Calculator {
    public static func evaluate(_ input: String) -> Double? {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let tokens = tokenize(text), tokens.contains(where: \.isOperatorLike) else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.parseExpression(), parser.isAtEnd, value.value.isFinite else { return nil }
        return value.value
    }

    /// 보여 줄 값: 천 단위 쉼표, 소수는 유효 숫자 12자리까지 (끝의 0 은 뺀다).
    public static func format(_ value: Double, grouping: Bool = true) -> String {
        if value == 0 { return "0" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.usesGroupingSeparator = grouping
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        if abs(value) >= 1e15 || abs(value) < 1e-9 {
            formatter.numberStyle = .scientific
            formatter.maximumSignificantDigits = 10
            formatter.usesSignificantDigits = true
            return formatter.string(from: NSNumber(value: value)) ?? String(value)
        }
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = grouping
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = 12
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    // MARK: - 토큰

    enum Token: Equatable {
        case number(Double)
        case op(Character) // + - * / ^
        case percent
        case open, close

        var isOperatorLike: Bool {
            switch self {
            case .number: false
            default: true
            }
        }
    }

    static func tokenize(_ s: String) -> [Token]? {
        var tokens: [Token] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if c.isNumber || c == "." {
                var j = i
                var text = ""
                while j < chars.count, chars[j].isASCII, chars[j].isNumber || chars[j] == "." || chars[j] == "," {
                    // 쉼표는 뒤에 숫자 세 개가 올 때만 천 단위 구분으로 본다.
                    if chars[j] == "," {
                        let rest = chars[(j + 1)...].prefix(4)
                        guard rest.prefix(3).count == 3, rest.prefix(3).allSatisfy({ $0.isASCII && $0.isNumber }),
                              rest.count < 4 || !(rest.last!.isASCII && rest.last!.isNumber) else { break }
                    } else {
                        text.append(chars[j])
                    }
                    j += 1
                }
                guard j > i, let value = Double(text) else { return nil }
                tokens.append(.number(value))
                i = j
                continue
            }
            switch c {
            case "+": tokens.append(.op("+"))
            case "-", "−", "–": tokens.append(.op("-"))
            case "*", "×", "∙", "·": tokens.append(.op("*"))
            case "/", "÷": tokens.append(.op("/"))
            case "^": tokens.append(.op("^"))
            case "%": tokens.append(.percent)
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "π": tokens.append(.number(.pi))
            case "p" where i + 1 < chars.count && chars[i + 1] == "i":
                tokens.append(.number(.pi)); i += 1
            default: return nil
            }
            // ** 는 거듭제곱.
            if c == "*", i + 1 < chars.count, chars[i + 1] == "*" {
                tokens[tokens.count - 1] = .op("^")
                i += 1
            }
            i += 1
        }
        return tokens
    }

    // MARK: - 파서 (재귀 하강)

    struct Value {
        var value: Double
        /// `10%` 처럼 퍼센트로 끝난 값 (더하기·빼기에서 앞 값의 비율로 쓴다).
        var isPercent = false
    }

    struct Parser {
        let tokens: [Token]
        var index = 0

        var isAtEnd: Bool { index >= tokens.count }
        var peek: Token? { isAtEnd ? nil : tokens[index] }

        mutating func parseExpression() -> Value? {
            guard var left = parseTerm() else { return nil }
            while case .op(let op)? = peek, op == "+" || op == "-" {
                index += 1
                guard let right = parseTerm() else { return nil }
                let amount = right.isPercent ? left.value * right.value : right.value
                left = Value(value: op == "+" ? left.value + amount : left.value - amount)
            }
            return left
        }

        mutating func parseTerm() -> Value? {
            guard var left = parseUnary() else { return nil }
            while true {
                if case .op(let op)? = peek, op == "*" || op == "/" {
                    index += 1
                    guard let right = parseUnary() else { return nil }
                    if op == "/" && right.value == 0 { return nil }
                    left = Value(value: op == "*" ? left.value * right.value : left.value / right.value)
                } else if peek == .open {
                    // 2(3+4) 처럼 괄호 앞 곱하기 생략.
                    guard let right = parseUnary() else { return nil }
                    left = Value(value: left.value * right.value)
                } else {
                    return left
                }
            }
        }

        mutating func parseUnary() -> Value? {
            if case .op(let op)? = peek, op == "-" || op == "+" {
                index += 1
                guard let inner = parseUnary() else { return nil }
                return Value(value: op == "-" ? -inner.value : inner.value, isPercent: inner.isPercent)
            }
            return parsePower()
        }

        mutating func parsePower() -> Value? {
            guard let base = parsePostfix() else { return nil }
            if case .op("^")? = peek {
                index += 1
                guard let exponent = parseUnary() else { return nil }
                return Value(value: pow(base.value, exponent.value))
            }
            return base
        }

        mutating func parsePostfix() -> Value? {
            guard var value = parsePrimary() else { return nil }
            while peek == .percent {
                index += 1
                value = Value(value: value.value / 100, isPercent: true)
            }
            return value
        }

        mutating func parsePrimary() -> Value? {
            switch peek {
            case .number(let n)?:
                index += 1
                return Value(value: n)
            case .open?:
                index += 1
                guard let inner = parseExpression(), peek == .close else { return nil }
                index += 1
                return Value(value: inner.value)
            default:
                return nil
            }
        }
    }
}
