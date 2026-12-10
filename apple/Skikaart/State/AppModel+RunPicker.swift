import Foundation
import SwiftUI

/// Overgangen tussen kaart (A), pistekiezer (B) en pistedetails (C).
extension AppModel {
    /// Pistekiezer zichtbaar: open en geen sheet erboven.
    public var isRunPickerVisible: Bool { runPicker != nil && activeMapSheet == nil }

    /// Opent de pistekiezer voor `run`, of kiest hem als de kiezer al open is.
    /// Met `recenter` (een tik op de kaart) worden de kaartjes opnieuw rond `run` gelegd;
    /// vegen, een tik op een kaartje en terugkomen uit de details houden de volgorde vast.
    public func openRunPicker(_ run: RunSummary, replayFill: Bool, recenter: Bool = false) {
        if recenter || runPicker?.select(run.key) != true {
            let notice = RunPickerState.filterNotice(
                colorLabel: activeComposition.first { $0.color == colorFilterHex }?.label,
                skied: skiedRunFilter)
            // Een middelpunt van (0, 0) betekent: geen geometrie, dus geen positie.
            let positions = Dictionary(
                runs.filter { $0.midpoint.count >= 2 && ($0.midpoint[0] != 0 || $0.midpoint[1] != 0) }
                    .map { ($0.key, $0.midpoint) },
                uniquingKeysWith: { first, _ in first })
            runPicker = RunPickerState.make(
                tapped: run.key,
                filtered: filteredRuns.map(\.key),
                positions: positions,
                filterNotice: notice)
        }
        isSearchActive = false
        selectedKey = run.props.selKey ?? activeArea.map { "\($0.id)|\(run.key)" } ?? run.key
        selectedTab = .map
        isMapSheetPresented = false
        if navPath.contains(where: { if case .route = $0 { return true } else { return false } }) {
            clearRouteOverlay()
        }

        let animated = !UIAccessibility.isReduceMotionEnabled
        let needsFill = replayFill || runFill.currentKey != run.key
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard self.runPicker?.selectedKey == run.key else { return }
            if let core = self.core,
               let meta = try? await core.runMeta(key: run.key),
               let bbox = meta.bounds, bbox.count == 4 {
                guard self.runPicker?.selectedKey == run.key else { return }
                self.fitBounds(bbox, animated: animated)
            }
            guard self.runPicker?.selectedKey == run.key else { return }
            if needsFill {
                await self.playRunFill(for: run, animated: animated)
            }
        }

        let neighbours = (runPicker?.neighbors(of: run.key) ?? [])
            .compactMap { key in runs.first { $0.key == key } }
        runPickerPrefetchTask?.cancel()
        runPickerPrefetchTask = Task { @MainActor [weak self] in
            // Eerst de gekozen piste (deelt de lopende laadtaak), dan pas de buren.
            _ = await self?.loadRunProfile(run)
            for neighbour in neighbours {
                if Task.isCancelled { return }
                _ = await self?.loadRunProfile(neighbour)
            }
        }
    }

    /// Kiest een andere piste in de open kiezer (veeg of tik op een kaartje).
    public func selectInRunPicker(_ key: String) {
        guard let picker = runPicker, picker.keys.contains(key),
              let run = runs.first(where: { $0.key == key }) else { return }
        openRunPicker(run, replayFill: true)
    }

    public func closeRunPicker() {
        runPickerPrefetchTask?.cancel()
        runPickerPrefetchTask = nil
        runPicker = nil
        clearRunFill()
        clearProfileCursor()
        selectedKey = nil
        if activeMapSheet == nil { navPath = [] }
    }

    /// Van B naar C voor de gekozen piste; kiezer en vulling blijven bestaan.
    public func openRunDetailsFromPicker() {
        guard let picker = runPicker else { return }
        navPath = [.run(key: picker.selectedKey)]
        sheetDetent = .medium
        isMapSheetPresented = true
    }

    /// Gebiedspil: een open kiezer sluit, daarna opent het gebiedsoverzicht.
    public func openAreaOverviewFromPill() {
        if runPicker != nil {
            closeRunPicker()
            navPath = []
        }
        sheetDetent = .medium
        isMapSheetPresented = true
    }

    /// Alleen door de sheet-binding aangeroepen als de gebruiker de sheet wegveegt.
    public func mapSheetSwipedAway() {
        if activeMapSheet == .area, let run = runInNavPathTop() {
            openRunPicker(run, replayFill: false)
        } else {
            activeMapSheet = nil
        }
    }

    /// Alleen door de detent-binding aangeroepen bij een gebruikersveeg.
    public func userChangedSheetDetent(_ detent: PresentationDetent) {
        if detent == .height(152), activeMapSheet == .area, let run = runInNavPathTop() {
            openRunPicker(run, replayFill: false)
        } else {
            sheetDetent = detent
        }
    }

    private func runInNavPathTop() -> RunSummary? {
        guard case let .run(key)? = navPath.last else { return nil }
        return runs.first { $0.key == key }
    }
}
