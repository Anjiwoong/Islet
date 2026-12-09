import Foundation

/// 단위 변환: 길이·무게·온도·부피·넓이·속도·데이터·시간 (순수 — 테스트 대상).
///
/// 받는 꼴: `10km to mi`, `10 km in m`, `10km mi`, `30평`, `72°F`, `5 파운드를 kg 로`, `3시간 분`.
/// 바꿀 단위를 안 쓰면 자주 쓰는 짝(km↔mi, 평↔㎡, °C↔°F 등)으로 바꾼다. 환율은 네트워크가 필요해 다루지 않는다.
public enum MeasureConverter {
    public enum Category: String, Sendable {
        case length = "길이", mass = "무게", temperature = "온도", volume = "부피", area = "넓이"
        case speed = "속도", data = "데이터", time = "시간"
    }

    public struct Unit: Equatable, Sendable {
        public let symbol: String
        public let name: String
        public let category: Category
        /// 기준 단위로 바꾸는 배수 (온도는 따로 계산).
        let factor: Double
    }

    public struct Conversion: Equatable, Sendable {
        public let value: Double
        public let from: Unit
        public let result: Double
        public let to: Unit
    }

    // MARK: - 단위 표

    static let table: [(aliases: [String], unit: Unit)] = {
        func u(_ symbol: String, _ name: String, _ category: Category, _ factor: Double) -> Unit {
            Unit(symbol: symbol, name: name, category: category, factor: factor)
        }
        return [
            // 길이 (m)
            (["mm", "밀리미터", "밀리"], u("mm", "밀리미터", .length, 0.001)),
            (["cm", "센티미터", "센티", "센치"], u("cm", "센티미터", .length, 0.01)),
            (["m", "미터"], u("m", "미터", .length, 1)),
            (["km", "킬로미터", "키로"], u("km", "킬로미터", .length, 1000)),
            (["in", "inch", "inches", "인치", "\""], u("in", "인치", .length, 0.0254)),
            (["ft", "feet", "foot", "피트", "'"], u("ft", "피트", .length, 0.3048)),
            (["yd", "yard", "yards", "야드"], u("yd", "야드", .length, 0.9144)),
            (["mi", "mile", "miles", "마일"], u("mi", "마일", .length, 1609.344)),
            (["자", "척"], u("자", "자", .length, 10.0 / 33)),
            // 무게 (kg)
            (["mg", "밀리그램"], u("mg", "밀리그램", .mass, 1e-6)),
            (["g", "그램", "gram", "grams"], u("g", "그램", .mass, 0.001)),
            (["kg", "킬로그램", "킬로", "kilogram", "kilograms"], u("kg", "킬로그램", .mass, 1)),
            (["t", "ton", "tons", "톤"], u("t", "톤", .mass, 1000)),
            (["oz", "ounce", "ounces", "온스"], u("oz", "온스", .mass, 0.028349523125)),
            (["lb", "lbs", "pound", "pounds", "파운드"], u("lb", "파운드", .mass, 0.45359237)),
            (["근"], u("근", "근", .mass, 0.6)),
            (["돈"], u("돈", "돈", .mass, 0.00375)),
            // 온도 (factor 는 쓰지 않음)
            (["c", "°c", "℃", "celsius", "섭씨", "도"], u("°C", "섭씨", .temperature, 0)),
            (["f", "°f", "℉", "fahrenheit", "화씨"], u("°F", "화씨", .temperature, 1)),
            (["k", "kelvin", "켈빈"], u("K", "켈빈", .temperature, 2)),
            // 부피 (L)
            (["ml", "밀리리터", "cc"], u("mL", "밀리리터", .volume, 0.001)),
            (["l", "liter", "liters", "litre", "리터"], u("L", "리터", .volume, 1)),
            (["gal", "gallon", "gallons", "갤런"], u("gal", "갤런", .volume, 3.785411784)),
            (["floz", "fl.oz", "액량온스"], u("fl oz", "액량 온스", .volume, 0.0295735295625)),
            (["cup", "cups", "컵"], u("cup", "컵", .volume, 0.2365882365)),
            (["tbsp", "큰술"], u("tbsp", "큰술", .volume, 0.01478676478125)),
            (["tsp", "작은술"], u("tsp", "작은술", .volume, 0.00492892159375)),
            // 넓이 (㎡)
            (["m2", "㎡", "m²", "제곱미터", "sqm"], u("㎡", "제곱미터", .area, 1)),
            (["cm2", "㎠", "cm²", "제곱센티미터"], u("㎠", "제곱센티미터", .area, 1e-4)),
            (["km2", "㎢", "km²", "제곱킬로미터"], u("㎢", "제곱킬로미터", .area, 1e6)),
            (["ft2", "ft²", "sqft", "제곱피트"], u("ft²", "제곱피트", .area, 0.09290304)),
            (["평"], u("평", "평", .area, 400.0 / 121)),
            (["acre", "acres", "에이커"], u("acre", "에이커", .area, 4046.8564224)),
            (["ha", "헥타르"], u("ha", "헥타르", .area, 10_000)),
            // 속도 (m/s)
            (["m/s", "mps"], u("m/s", "초속 미터", .speed, 1)),
            (["km/h", "kmh", "kph", "시속"], u("km/h", "시속 킬로미터", .speed, 1 / 3.6)),
            (["mph"], u("mph", "시속 마일", .speed, 0.44704)),
            (["knot", "knots", "kn", "노트"], u("kn", "노트", .speed, 1852.0 / 3600)),
            // 데이터 (byte)
            (["b", "byte", "bytes", "바이트"], u("B", "바이트", .data, 1)),
            (["kb", "킬로바이트"], u("KB", "킬로바이트", .data, 1e3)),
            (["mb", "메가바이트", "메가"], u("MB", "메가바이트", .data, 1e6)),
            (["gb", "기가바이트", "기가"], u("GB", "기가바이트", .data, 1e9)),
            (["tb", "테라바이트", "테라"], u("TB", "테라바이트", .data, 1e12)),
            (["kib"], u("KiB", "키비바이트", .data, 1024)),
            (["mib"], u("MiB", "메비바이트", .data, 1_048_576)),
            (["gib"], u("GiB", "기비바이트", .data, 1_073_741_824)),
            (["tib"], u("TiB", "테비바이트", .data, 1_099_511_627_776)),
            // 시간 (s)
            (["ms", "밀리초"], u("ms", "밀리초", .time, 0.001)),
            (["s", "sec", "secs", "second", "seconds", "초"], u("초", "초", .time, 1)),
            (["min", "mins", "minute", "minutes", "분"], u("분", "분", .time, 60)),
            (["h", "hr", "hrs", "hour", "hours", "시간"], u("시간", "시간", .time, 3600)),
            (["day", "days", "일"], u("일", "일", .time, 86_400)),
            (["week", "weeks", "주"], u("주", "주", .time, 604_800)),
        ]
    }()

    static let lookup: [String: Unit] = {
        var map: [String: Unit] = [:]
        for (aliases, unit) in table { for alias in aliases { map[alias] = unit } }
        return map
    }()

    /// 바꿀 단위를 안 썼을 때의 짝.
    static let defaultTargets: [String: String] = [
        "km": "mi", "mi": "km", "m": "ft", "ft": "m", "cm": "in", "in": "cm", "yd": "m", "mm": "in",
        "kg": "lb", "lb": "kg", "g": "oz", "oz": "g", "근": "kg", "돈": "g",
        "°C": "°F", "°F": "°C", "K": "°C",
        "L": "gal", "gal": "L", "fl oz": "mL", "cup": "mL",
        "평": "㎡", "㎡": "평", "ft²": "㎡", "acre": "㎡", "ha": "평",
        "mph": "km/h", "km/h": "mph", "kn": "km/h",
    ]

    public static func unit(named raw: String) -> Unit? {
        let key = raw.lowercased()
        if let unit = lookup[key] ?? lookup[raw] { return unit }
        // 조사·'로' 가 붙은 꼴 ("kg로", "마일로", "인치를").
        for suffix in ["으로", "로", "을", "를", "은", "는", "에서"] where key.hasSuffix(suffix) && key.count > suffix.count {
            if let unit = lookup[String(key.dropLast(suffix.count))] { return unit }
        }
        return nil
    }

    static let connectors: Set<String> = ["to", "in", "->", "→", "=", "은", "는", "을", "를", "로", "으로", "에서", "as"]

    /// 입력 한 줄을 변환한다. 변환 꼴이 아니면 nil.
    public static func convert(_ input: String) -> Conversion? {
        let text = input.trimmingCharacters(in: .whitespaces)
        // 앞의 숫자 (음수·소수·천 단위 쉼표).
        var index = text.startIndex
        if index < text.endIndex, text[index] == "-" || text[index] == "−" { index = text.index(after: index) }
        while index < text.endIndex, text[index].isASCII, text[index].isNumber || text[index] == "." || text[index] == "," {
            index = text.index(after: index)
        }
        let numberText = text[..<index].replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "−", with: "-")
        guard let value = Double(numberText) else { return nil }
        let rest = String(text[index...])
        var tokens = rest.replacingOccurrences(of: "->", with: " -> ").replacingOccurrences(of: "→", with: " → ")
            .split(whereSeparator: \.isWhitespace).map(String.init)
        // 첫 낱말은 단위 ("in" 도 인치), 그 뒤의 연결어는 뺀다.
        tokens = tokens.enumerated().filter { $0.offset == 0 || !connectors.contains($0.element.lowercased()) }.map(\.element)
        guard (1...2).contains(tokens.count), let from = unit(named: tokens[0]) else { return nil }
        let to: Unit
        if tokens.count == 2 {
            guard let target = unit(named: tokens[1]) else { return nil }
            to = target
        } else {
            guard let symbol = defaultTargets[from.symbol], let target = table.first(where: { $0.unit.symbol == symbol })?.unit else { return nil }
            to = target
        }
        guard from.category == to.category, from != to else { return nil }
        return Conversion(value: value, from: from, result: convert(value, from: from, to: to), to: to)
    }

    static func convert(_ value: Double, from: Unit, to: Unit) -> Double {
        guard from.category == .temperature else { return value * from.factor / to.factor }
        let celsius: Double = switch from.symbol {
        case "°F": (value - 32) * 5 / 9
        case "K": value - 273.15
        default: value
        }
        return switch to.symbol {
        case "°F": celsius * 9 / 5 + 32
        case "K": celsius + 273.15
        default: celsius
        }
    }

    /// 보여 줄 값: 유효 숫자 6자리 (천 단위 쉼표).
    public static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesSignificantDigits = true
        formatter.maximumSignificantDigits = abs(value) >= 1e6 ? 10 : 6
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
