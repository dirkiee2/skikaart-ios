import Foundation
import Testing
@testable import Skikaart

struct RunEmphasisTests {
    @Test func noneIsConstant() {
        let value = RunEmphasis().opacityExpression(active: 1, dim: 0.16, focusDim: 0.3, normal: 0.9)
        #expect(value as? Double == 0.9)
    }

    @Test func colorFilter() {
        let emphasis = RunEmphasis(colorHex: "#d8363b")
        let value = emphasis.opacityExpression(active: 1, dim: 0.16, focusDim: 0.3, normal: 0.9)
        let expected: [Any] = ["case", ["==", ["get", "color"], "#d8363b"], 1.0, 0.16]
        #expect(value as? NSArray == expected as NSArray)
    }

    @Test func focusWinsOverColor() {
        let emphasis = RunEmphasis(colorHex: "#d8363b", focusSelKey: "a|26")
        let value = emphasis.opacityExpression(active: 1, dim: 0.16, focusDim: 0.3, normal: 0.9)
        let expected: [Any] = ["case", ["==", ["get", "selKey"], "a|26"], 1.0, 0.3]
        #expect(value as? NSArray == expected as NSArray)
    }
}
