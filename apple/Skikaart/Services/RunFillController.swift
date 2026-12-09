import Observation
import QuartzCore
import UIKit

/// Ontvanger van vulling-GeoJSON (de kaartcoördinator).
@MainActor
public protocol RunFillSink: AnyObject {
    func showRunFill(geoJSON: String)
}

/// Bron van beeldframes; in tests vervangbaar door een handmatige driver.
@MainActor
public protocol RunFillFrameDriver: AnyObject {
    func start(_ tick: @escaping @MainActor (CFTimeInterval) -> Void)
    func stop()
}

/// `CADisplayLink`-driver met 30...60 fps.
@MainActor
public final class DisplayLinkDriver: NSObject, RunFillFrameDriver {
    private var link: CADisplayLink?
    private var tick: (@MainActor (CFTimeInterval) -> Void)?

    public override init() {
        super.init()
    }

    public func start(_ tick: @escaping @MainActor (CFTimeInterval) -> Void) {
        stop()
        self.tick = tick
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    public func stop() {
        link?.invalidate()
        link = nil
        tick = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        tick?(link.targetTimestamp)
    }
}

/// Het enige dat SwiftUI van de vulling observeert (niet per frame de kaart).
@MainActor
@Observable
public final class RunFillProgress {
    public internal(set) var isPlaying = false
    public internal(set) var altitude: Double?
    public internal(set) var distance: Double?
    public internal(set) var key: String?

    public init() {}
}

/// Speelt de vulling af en duwt per frame GeoJSON rechtstreeks naar de kaartbron.
@MainActor
public final class RunFillController {
    public static let duration: CFTimeInterval = 1.5

    public weak var sink: RunFillSink?
    public let progress = RunFillProgress()
    public private(set) var currentKey: String?

    private let driver: RunFillFrameDriver
    private var startTime: CFTimeInterval?

    public init(driver: RunFillFrameDriver = DisplayLinkDriver()) {
        self.driver = driver
    }

    public func play(key: String, series: ProfileSeries, colorHex: String, animated: Bool) {
        driver.stop()
        startTime = nil
        currentKey = key
        progress.key = key

        guard animated, RunFillGeometry.frame(series: series, progress: 0) != nil else {
            show(series: series, progressValue: 1, colorHex: colorHex)
            progress.isPlaying = false
            return
        }

        progress.isPlaying = true
        driver.start { [weak self] now in
            guard let self else { return }
            let t0 = self.startTime ?? now
            self.startTime = t0
            let e = RunFillGeometry.easeInOut(min(1, max(0, (now - t0) / Self.duration)))
            self.show(series: series, progressValue: e, colorHex: colorHex)
            if e >= 1 {
                self.driver.stop()
                self.progress.isPlaying = false
            }
        }
    }

    public func clear() {
        driver.stop()
        startTime = nil
        currentKey = nil
        progress.key = nil
        progress.isPlaying = false
        progress.altitude = nil
        progress.distance = nil
        sink?.showRunFill(geoJSON: RunFillGeometry.emptyGeoJSON)
    }

    private func show(series: ProfileSeries, progressValue: Double, colorHex: String) {
        guard let frame = RunFillGeometry.frame(series: series, progress: progressValue) else {
            sink?.showRunFill(geoJSON: RunFillGeometry.emptyGeoJSON)
            return
        }
        progress.altitude = frame.altitude
        progress.distance = frame.distance
        sink?.showRunFill(geoJSON: RunFillGeometry.geoJSON(frame, colorHex: colorHex))
    }
}
