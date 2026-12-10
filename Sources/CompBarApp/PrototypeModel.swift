import AppKit
import Observation
import OSLog

@MainActor
@Observable
final class PrototypeModel {
    private static let log = Logger(subsystem: "io.github.thepigeonking.compbar", category: "Prototype")

    private var discoveredItems: [MenuBarItem] = []
    private var layout = MenuBarLayout()
    private var searchSelectionID: String?
    var searchQuery = "" {
        didSet {
            if oldValue != searchQuery { searchSelectionID = nil }
        }
    }
    var isShowingSystemItems = false
    private(set) var searchFocusRequest = 0
    var hiddenBundleIDs: Set<String> { layout.hiddenBundleIDs }
    var hiddenSystemItems: Set<SystemMenuItem> { layout.hiddenSystemItems }
    var hasHiddenItems: Bool { !layout.isEmpty }
    private(set) var isHidingEnabled = true
    private(set) var layoutReadError: String?
    var recoveryShortcutAvailable = false
    private(set) var isTrusted = false
    private(set) var isScanning = false
    private(set) var isBusy = false
    private(set) var revealedBundleID: String?
    private(set) var notice: String?
    private(set) var noticeIsError = false
    private(set) var scanWasIncomplete = false

    @ObservationIgnored private let visibility = MenuBarVisibility()
    @ObservationIgnored private let layoutStore: LayoutStore
    @ObservationIgnored private var shouldRestoreOnFirstGrant = true
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var operationTask: Task<Void, Never>?
    @ObservationIgnored private var revealTask: Task<Void, Never>?
    @ObservationIgnored private var accessTask: Task<Void, Never>?
    @ObservationIgnored private var monitorTask: Task<Void, Never>?

    var unavailableReason: String? { visibility.unavailableReason }

    init(layoutStore: LayoutStore = LayoutStore()) {
        self.layoutStore = layoutStore
        do {
            layout = try layoutStore.load()
            Self.log.notice("Loaded layout. Hidden application count: \(self.hiddenBundleIDs.count). Hidden system count: \(self.hiddenSystemItems.count)")
        } catch {
            isHidingEnabled = false
            layoutReadError = "CompBar не смог прочитать сохранённую раскладку. \(error.localizedDescription)"
        }
    }

    var items: [MenuBarItem] {
        let discoveredIDs = Set(discoveredItems.map(\.bundleID))
        let savedOnlyItems = hiddenBundleIDs.subtracting(discoveredIDs).map { bundleID in
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            let name = app?.localizedName ?? url?.deletingPathExtension().lastPathComponent ?? bundleID
            return MenuBarItem(bundleID: bundleID, pid: app?.processIdentifier ?? 0, name: name, itemCount: 0, isDrawn: false)
        }
        return (discoveredItems + savedOnlyItems).sorted { left, right in
            let order = left.name.localizedStandardCompare(right.name)
            return order == .orderedSame ? left.bundleID < right.bundleID : order == .orderedAscending
        }
    }

    var searchResults: [MenuBarItem] {
        MenuSearch.results(in: items, matching: searchQuery, hiddenBundleIDs: hiddenBundleIDs)
    }

    var selectedSearchItemID: String? { selectedSearchItem?.id }

    private var selectedSearchItem: MenuBarItem? {
        MenuSearch.nextSelection(in: searchResults, currentID: searchSelectionID, offset: 0)
    }

    func beginSearch(clear: Bool = false) {
        isShowingSystemItems = false
        if clear {
            searchQuery = ""
            searchSelectionID = nil
        }
        searchFocusRequest += 1
        refresh()
    }

    func moveSearchSelection(by offset: Int) {
        let results = searchResults
        let currentID = MenuSearch.nextSelection(in: results, currentID: searchSelectionID, offset: 0)?.id
        searchSelectionID = MenuSearch.nextSelection(in: results, currentID: currentID, offset: offset)?.id
    }

    func openSelectedSearchMenu() {
        guard !isShowingSystemItems, let item = selectedSearchItem else { return }
        openMenu(for: item)
    }

    func checkAccess() {
        let trusted = MenuBarAccessibility.isTrusted
        guard trusted != isTrusted else { return }
        isTrusted = trusted
        if trusted {
            accessTask?.cancel()
            refresh()
            if shouldRestoreOnFirstGrant {
                shouldRestoreOnFirstGrant = false
                if hasHiddenItems { resumeHiding() }
            }
        } else {
            scanTask?.cancel()
            isScanning = false
            showAll()
            showNotice("Доступ отозван. CompBar снял ограничения видимости.", isError: true)
        }
    }

    func requestAccess() {
        MenuBarAccessibility.requestAccess()
        accessTask?.cancel()
        accessTask = Task { [weak self] in
            for _ in 0..<90 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.checkAccess()
                if self.isTrusted { return }
            }
        }
    }

    func openAccessibilitySettings() {
        guard let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(settings)
    }

    func refresh() {
        guard isTrusted, !isScanning, !isBusy else { return }
        isScanning = true
        scanTask = Task { [weak self] in
            let snapshot = await MenuBarAccessibility.scan()
            guard !Task.isCancelled, let self else { return }

            let currentIDs = Set(snapshot.items.map(\.bundleID))
            let retained = self.discoveredItems.filter { item in
                !currentIDs.contains(item.bundleID)
                    && snapshot.runningBundleIDs.contains(item.bundleID)
                    && (self.hiddenBundleIDs.contains(item.bundleID) || snapshot.incomplete)
            }
            self.discoveredItems = snapshot.items + retained
            self.scanWasIncomplete = snapshot.incomplete
            self.isScanning = false
            Self.log.notice("Discovery finished. Applications: \(snapshot.items.count). Partial: \(snapshot.incomplete)")
        }
    }

    func toggleVisibility(of item: MenuBarItem) {
        var target = layout
        if target.hiddenBundleIDs.remove(item.bundleID) == nil { target.hiddenBundleIDs.insert(item.bundleID) }
        updateLayout(target)
    }

    func toggleVisibility(of item: SystemMenuItem) {
        var target = layout
        if target.hiddenSystemItems.remove(item) == nil { target.hiddenSystemItems.insert(item) }
        updateLayout(target)
    }

    private func updateLayout(_ target: MenuBarLayout) {
        guard layoutReadError == nil, !isBusy else { return }
        if !isHidingEnabled {
            saveLayout(target)
            return
        }
        let runningBeforeApply = runningBundleIDs
        startOperation {
            if await self.apply(target) {
                self.saveLayout(target)
                if self.isHidingEnabled { self.watchAccessAndApplications(startingWith: runningBeforeApply) }
            }
        }
    }

    func resumeHiding() {
        guard layoutReadError == nil else { return }
        let runningBeforeApply = runningBundleIDs
        startOperation {
            if await self.apply(self.layout) {
                self.isHidingEnabled = true
                self.notice = nil
                self.watchAccessAndApplications(startingWith: runningBeforeApply)
            }
        }
    }

    func revealForRecovery() {
        if isBusy || hasHiddenItems {
            showAll()
            if hasHiddenItems { showNotice("Раскладка сохранена. Скрытие приостановлено.") }
        }
    }

    func openMenu(for item: MenuBarItem) {
        startOperation(replacingReveal: true) {
            self.revealTask?.cancel()
            let layout = self.layout
            let needsReveal = self.isHidingEnabled && layout.hiddenBundleIDs.contains(item.bundleID)
            let previousReveal = self.revealedBundleID
            if previousReveal != item.bundleID, needsReveal || previousReveal != nil {
                var revealedLayout = layout
                if needsReveal { revealedLayout.hiddenBundleIDs.remove(item.bundleID) }
                guard await self.apply(revealedLayout) else { return }
                self.revealedBundleID = needsReveal ? item.bundleID : nil
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }

            NSApp.hide(nil)
            let opened = await MenuBarAccessibility.openMenu(for: item)
            guard !Task.isCancelled else { return }
            Self.log.notice("Native menu request accepted: \(opened)")
            if opened {
                if needsReveal {
                    self.showNotice("Значок временно возвращён. CompBar скроет его снова через 15 секунд.")
                    self.scheduleRehide()
                } else {
                    self.notice = nil
                }
            } else {
                if needsReveal {
                    _ = await self.apply(layout)
                    self.revealedBundleID = nil
                }
                guard !Task.isCancelled else { return }
                NSApp.unhide(nil)
                NSApp.activate(ignoringOtherApps: true)
                self.beginSearch()
                self.showNotice("macOS не открыла меню «\(item.name)». Приложение можно открыть отдельно.", isError: true)
            }
        }
    }

    func openApplication(for item: MenuBarItem) {
        if let app = NSRunningApplication(processIdentifier: item.pid), app.bundleIdentifier == item.bundleID {
            app.activate()
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else {
            showNotice("Не удалось найти «\(item.name)».", isError: true)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func showAll() {
        let wasManagingVisibility = visibility.isActive
        shouldRestoreOnFirstGrant = false
        operationTask?.cancel()
        revealTask?.cancel()
        monitorTask?.cancel()
        visibility.showAll()
        isHidingEnabled = false
        revealedBundleID = nil
        isBusy = false
        notice = nil
        if wasManagingVisibility { Self.log.notice("Released menu bar restrictions.") }
    }

    private func startOperation(replacingReveal: Bool = false, _ work: @escaping @MainActor () async -> Void) {
        guard !isBusy, isTrusted, replacingReveal || revealedBundleID == nil else { return }
        isBusy = true
        operationTask = Task { [weak self] in
            await work()
            if !Task.isCancelled { self?.isBusy = false }
        }
    }

    private func apply(_ layout: MenuBarLayout) async -> Bool {
        guard !Task.isCancelled else { return false }
        guard MenuBarAccessibility.isTrusted else {
            checkAccess()
            return false
        }
        do {
            let runningHidden = layout.hiddenBundleIDs.intersection(runningBundleIDs)
            if runningHidden.isEmpty && layout.hiddenSystemItems.isEmpty {
                visibility.showAll()
            } else {
                try await visibility.apply(hiddenBundleIDs: runningHidden, hiddenSystemItems: layout.hiddenSystemItems)
                Self.log.notice("Visibility request accepted. Hidden application count: \(runningHidden.count). Hidden system count: \(layout.hiddenSystemItems.count)")
            }
            return !Task.isCancelled
        } catch {
            guard !Task.isCancelled else { return false }
            showAll()
            showNotice(error.localizedDescription, isError: true)
            return false
        }
    }

    private func saveLayout(_ target: MenuBarLayout) {
        do {
            try layoutStore.save(target)
            layout = target
            notice = nil
            Self.log.notice("Saved layout. Hidden application count: \(target.hiddenBundleIDs.count). Hidden system count: \(target.hiddenSystemItems.count)")
        } catch {
            showAll()
            showNotice("Раскладку не удалось сохранить. \(error.localizedDescription)", isError: true)
        }
    }

    private func scheduleRehide() {
        revealTask?.cancel()
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self else { return }
            self.revealedBundleID = nil
            self.startOperation {
                if await self.apply(self.layout) { self.notice = nil }
            }
        }
    }

    private var runningBundleIDs: Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private func watchAccessAndApplications(startingWith initialBundleIDs: Set<String>) {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            var known = initialBundleIDs
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.checkAccess()
                guard self.isTrusted, self.hasHiddenItems else { return }
                let running = self.runningBundleIDs
                if running != known, !self.isBusy, self.revealedBundleID == nil {
                    known = running
                    self.startOperation { _ = await self.apply(self.layout) }
                }
            }
        }
    }

    private func showNotice(_ text: String, isError: Bool = false) {
        notice = text
        noticeIsError = isError
    }
}
