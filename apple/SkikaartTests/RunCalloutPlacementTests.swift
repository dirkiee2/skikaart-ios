import CoreGraphics
import Foundation
import Testing
@testable import Skikaart

@Suite("Plaatsing van het startlabel")
struct RunCalloutPlacementTests {
    let screen = CGSize(width: 390, height: 844)
    let size = CGSize(width: 190, height: 46)
    let avoid = CGRect(x: 334, y: 56, width: 44, height: 204)

    @Test("Label staat gecentreerd 48 pt boven de start")
    func centeredAboveStart() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 172, y: 222), size: size, screen: screen, avoid: avoid, topLimit: 12)
        #expect(origin == CGPoint(x: 77, y: 128))
    }

    @Test("Links blijft het label 12 pt van de rand")
    func clampedLeft() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 20, y: 400), size: size, screen: screen, avoid: avoid, topLimit: 12)
        #expect(origin.x == 12)
    }

    @Test("Rechts blijft het label 12 pt van de rand")
    func clampedRight() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 385, y: 500), size: size, screen: screen, avoid: avoid, topLimit: 12)
        let expected: CGFloat = 390 - 12 - 190
        #expect(origin.x == expected)
    }

    @Test("Label wijkt uit voor de kaartknoppen")
    func avoidsControls() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 330, y: 262), size: size, screen: screen, avoid: avoid, topLimit: 12)
        let frame = CGRect(origin: origin, size: size)
        #expect(!frame.intersects(avoid))
        #expect(origin.x + 190 <= 334 - 10)
    }

    @Test("Bovenaan blijft het label onder de veilige rand")
    func clampedTop() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 172, y: 40), size: size, screen: screen, avoid: avoid, topLimit: 71)
        #expect(origin.y == 71)
    }

    @Test("Lijntje start binnen de labelbreedte")
    func leaderClamped() {
        let top = RunCalloutPlacement.leaderTop(start: CGPoint(x: 330, y: 262), origin: CGPoint(x: 100, y: 168), size: size)
        #expect(top == CGPoint(x: 272, y: 214))
    }

    @Test("Maximale labelbreedte eindigt links van de kaartknoppen")
    func maxWidthLeftOfControls() {
        #expect(RunCalloutPlacement.maxWidth(screen: screen, avoid: avoid) == 312)
        #expect(RunCalloutPlacement.maxWidth(screen: screen, avoid: .zero) == 366)
    }

    @Test("Breed label blijft links van de kaartknoppen")
    func wideLabelStaysLeftOfControls() {
        let wide = CGSize(width: 312, height: 46)
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 330, y: 262), size: wide, screen: screen, avoid: avoid, topLimit: 12)
        #expect(origin.x == 12)
        #expect(origin.x + 312 <= 324)
    }

    @Test("Start rechtsboven: label onder de veilige rand en niet over de knoppen")
    func topRightCorner() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 370, y: 30), size: size, screen: screen, avoid: avoid, topLimit: 71)
        let frame = CGRect(origin: origin, size: size)
        #expect(frame.minX >= 12 && frame.maxX <= 378)
        #expect(frame.minY >= 71)
        #expect(frame.maxX <= avoid.minX - RunCalloutPlacement.avoidMargin)
    }
}
