import XCTest
import Carbon.HIToolbox
@testable import IsletCore
@testable import Search


final class CalculatorTests: XCTestCase {
    private func eval(_ s: String) -> Double? { Calculator.evaluate(s) }

    func testArithmetic() {
        XCTAssertEqual(eval("1+2*3"), 7)
        XCTAssertEqual(eval("(1+2)*3"), 9)
        XCTAssertEqual(eval("10 / 4"), 2.5)
        XCTAssertEqual(eval("2^10"), 1024)
        XCTAssertEqual(eval("2**3"), 8)
        XCTAssertEqual(eval("-3 + 5"), 2)
        XCTAssertEqual(eval("2(3+4)"), 14)
        XCTAssertEqual(eval("12 × 3 ÷ 4 − 1"), 8)
        XCTAssertEqual(eval("1,000 * 3"), 3000)
        XCTAssertEqual(eval("2^3^2"), 512) // 거듭제곱은 오른쪽부터
        XCTAssertEqual(eval("-2^2"), -4)
        XCTAssertEqual(eval("pi * 2")!, .pi * 2, accuracy: 1e-12)
    }

    func testPercent() {
        XCTAssertEqual(eval("50%"), 0.5)
        XCTAssertEqual(eval("200 * 10%"), 20)
        XCTAssertEqual(eval("200 + 10%"), 220)
        XCTAssertEqual(eval("200 - 10%"), 180)
        XCTAssertEqual(eval("(100 + 50) * 20%"), 30)
    }

    func testNotACalculation() {
        XCTAssertNil(eval("42"))           // 숫자만
        XCTAssertNil(eval("safari"))
        XCTAssertNil(eval("1 +"))
        XCTAssertNil(eval("(1 + 2"))
        XCTAssertNil(eval("1 / 0"))
        XCTAssertNil(eval("10km to mi"))
        XCTAssertNil(eval("1.2.3 + 1"))
    }

    func testFormat() {
        XCTAssertEqual(Calculator.format(1234567), "1,234,567")
        XCTAssertEqual(Calculator.format(1234567, grouping: false), "1234567")
        XCTAssertEqual(Calculator.format(0.1 + 0.2), "0.3")
        XCTAssertEqual(Calculator.format(2.5), "2.5")
        XCTAssertEqual(Calculator.format(-8), "-8")
        XCTAssertEqual(Calculator.format(1.0 / 3), "0.333333333333")
    }
}

final class MeasureConverterTests: XCTestCase {
    private func convert(_ s: String) -> MeasureConverter.Conversion? { MeasureConverter.convert(s) }

    func testExplicitTarget() throws {
        let km = try XCTUnwrap(convert("10km to mi"))
        XCTAssertEqual(km.result, 6.2137119, accuracy: 1e-6)
        XCTAssertEqual(km.to.symbol, "mi")
        XCTAssertEqual(try XCTUnwrap(convert("10 km in m")).result, 10_000)
        XCTAssertEqual(try XCTUnwrap(convert("5 lb kg")).result, 2.26796185, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(convert("1 GB MB")).result, 1000)
        XCTAssertEqual(try XCTUnwrap(convert("1 GiB MiB")).result, 1024)
        XCTAssertEqual(try XCTUnwrap(convert("3시간 분")).result, 180)
        XCTAssertEqual(try XCTUnwrap(convert("100 km/h mph")).result, 62.137119, accuracy: 1e-5)
        // "in" 은 첫 낱말이면 인치, 뒤에 오면 연결어
        XCTAssertEqual(try XCTUnwrap(convert("10 in to cm")).result, 25.4, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(convert("254 cm in in")).result, 100, accuracy: 1e-9)
        // 한국어 조사
        XCTAssertEqual(try XCTUnwrap(convert("5 파운드를 kg 로")).result, 2.26796185, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(convert("2 마일을 킬로미터로")).result, 3.218688, accuracy: 1e-6)
    }

    func testTemperature() throws {
        XCTAssertEqual(try XCTUnwrap(convert("100c to f")).result, 212, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(convert("72°F")).result, 22.2222222, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(convert("0 c k")).result, 273.15, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(convert("-40 f c")).result, -40, accuracy: 1e-9)
    }

    func testDefaultTargets() throws {
        let pyeong = try XCTUnwrap(convert("30평"))
        XCTAssertEqual(pyeong.to.symbol, "㎡")
        XCTAssertEqual(pyeong.result, 99.1735537, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(convert("84㎡")).to.symbol, "평")
        XCTAssertEqual(try XCTUnwrap(convert("1,000 m")).result, 3280.8399, accuracy: 1e-4)
    }

    func testNotAConversion() {
        XCTAssertNil(convert("10 km to kg"))       // 종류가 다름
        XCTAssertNil(convert("10 km to km"))
        XCTAssertNil(convert("1password"))
        XCTAssertNil(convert("km to mi"))           // 숫자 없음
        XCTAssertNil(convert("3 days"))             // 기본 짝이 없음
        XCTAssertNil(convert("10 km to mi please"))
    }

    func testFormat() {
        XCTAssertEqual(MeasureConverter.format(6.2137119224), "6.21371")
        XCTAssertEqual(MeasureConverter.format(10_000), "10,000")
    }
}
