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
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 172, y: 222), size: size, screen: screen, avoid: avoid)
        #expect(origin == CGPoint(x: 77, y: 128))
    }

    @Test("Links blijft het label 12 pt van de rand")
    func clampedLeft() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 20, y: 400), size: size, screen: screen, avoid: avoid)
        #expect(origin.x == 12)
    }

    @Test("Rechts blijft het label 12 pt van de rand")
    func clampedRight() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 385, y: 500), size: size, screen: screen, avoid: avoid)
        #expect(origin.x == 390 - 12 - 190)
    }

    @Test("Label wijkt uit voor de kaartknoppen")
    func avoidsControls() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 330, y: 262), size: size, screen: screen, avoid: avoid)
        let frame = CGRect(origin: origin, size: size)
        #expect(!frame.intersects(avoid))
        #expect(origin.x + 190 <= 334 - 10)
    }

    @Test("Bovenaan blijft het label 12 pt van de rand")
    func clampedTop() {
        let origin = RunCalloutPlacement.origin(start: CGPoint(x: 172, y: 40), size: size, screen: screen, avoid: avoid)
        #expect(origin.y == 12)
    }

    @Test("Lijntje start binnen de labelbreedte")
    func leaderClamped() {
        let top = RunCalloutPlacement.leaderTop(start: CGPoint(x: 330, y: 262), origin: CGPoint(x: 100, y: 168), size: size)
        #expect(top == CGPoint(x: 272, y: 214))
    }
}
