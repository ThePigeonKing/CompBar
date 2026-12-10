import AppKit
import ApplicationServices

struct MenuBarItem: Identifiable, Sendable {
    let bundleID: String
    let pid: pid_t
    let name: String
    let itemCount: Int
    let isDrawn: Bool

    var id: String { bundleID }
}

struct MenuBarSnapshot: Sendable {
    let items: [MenuBarItem]
    let runningBundleIDs: Set<String>
    let incomplete: Bool
}

enum MenuBarAccessibility {
    private struct Application: Sendable {
        let bundleID: String
        let pid: pid_t
        let name: String
    }

    private static let agentBundleID = "com.apple.MenuBarAgent"
    private static let configureMessagingTimeout: Void = {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.18)
    }()

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "CompBar.Accessibility"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 6
        return queue
    }()

    static var isTrusted: Bool { AXIsProcessTrusted() }

    @MainActor
    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @MainActor
    static func scan() async -> MenuBarSnapshot {
        let applications = NSWorkspace.shared.runningApplications.compactMap { app -> Application? in
            guard !app.isTerminated, let bundleID = app.bundleIdentifier else { return nil }
            return Application(bundleID: bundleID, pid: app.processIdentifier, name: app.localizedName ?? bundleID)
        }
        let runningBundleIDs = Set(applications.map(\.bundleID))
        guard isTrusted else {
            return MenuBarSnapshot(items: [], runningBundleIDs: runningBundleIDs, incomplete: true)
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let candidates = applications.filter { $0.pid != currentPID && !$0.bundleID.hasPrefix("com.apple.") }
        let agentPID = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).first?.processIdentifier
        async let extras = scanExtras(candidates)
        let agentCounts: [pid_t: Int]? = await onAXQueue {
            guard let agentPID else { return nil }
            return drawnCounts(in: applicationElement(pid: agentPID), for: Set(candidates.map(\.pid)))
        }
        let drawn = agentCounts ?? [:]
        let (extrasCounts, timedOut) = await extras
        var groups: [String: MenuBarItem] = [:]
        for app in candidates {
            let count = max(extrasCounts[app.pid, default: 0], drawn[app.pid, default: 0])
            guard count > 0 else { continue }
            let old = groups[app.bundleID]
            let currentIsDrawn = drawn[app.pid] != nil
            let menuPID: pid_t
            if let old, old.isDrawn || !currentIsDrawn {
                menuPID = old.pid
            } else {
                menuPID = app.pid
            }
            groups[app.bundleID] = MenuBarItem(
                bundleID: app.bundleID,
                pid: menuPID,
                name: app.name,
                itemCount: (old?.itemCount ?? 0) + count,
                isDrawn: old?.isDrawn == true || currentIsDrawn
            )
        }
        let sorted = groups.values.sorted { left, right in
            let compared = left.name.localizedStandardCompare(right.name)
            return compared == .orderedSame ? left.bundleID < right.bundleID : compared == .orderedAscending
        }
        return MenuBarSnapshot(items: sorted, runningBundleIDs: runningBundleIDs, incomplete: timedOut || agentCounts == nil)
    }

    @MainActor
    static func openMenu(for item: MenuBarItem) async -> Bool {
        guard isTrusted else { return false }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleID).filter { !$0.isTerminated }
        guard let app = apps.first(where: { $0.processIdentifier == item.pid }) ?? apps.first else { return false }
        let pid = app.processIdentifier
        let agentPID = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).first?.processIdentifier
        return await onAXQueue {
            if let agentPID {
                let agent = applicationElement(pid: agentPID)
                for window in elements(for: kAXWindowsAttribute, on: agent) {
                    for item in ownedStatusItems(under: window, owners: [pid]) where performMenuAction(on: item.element) {
                        return true
                    }
                }
            }
            let (items, _) = statusItems(for: applicationElement(pid: pid))
            return items.contains(where: performMenuAction)
        }
    }

    private static func onAXQueue<Result: Sendable>(_ operation: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { continuation in
            queue.addOperation { continuation.resume(returning: operation()) }
        }
    }

    private static func scanExtras(_ applications: [Application]) async -> ([pid_t: Int], Bool) {
        await withTaskGroup(of: (pid_t, Int, Bool).self) { group in
            for app in applications {
                group.addTask {
                    await onAXQueue {
                        let (items, timedOut) = statusItems(for: applicationElement(pid: app.pid))
                        return (app.pid, items.count, timedOut)
                    }
                }
            }
            var counts: [pid_t: Int] = [:]
            var timedOut = false
            for await (pid, count, blocked) in group {
                if count > 0 { counts[pid] = count }
                timedOut = timedOut || blocked
            }
            return (counts, timedOut)
        }
    }

    private static func applicationElement(pid: pid_t) -> AXUIElement {
        _ = configureMessagingTimeout
        return AXUIElementCreateApplication(pid)
    }

    private static func statusItems(for application: AXUIElement) -> ([AXUIElement], Bool) {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(application, kAXExtrasMenuBarAttribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return ([], status == .cannotComplete)
        }
        // The type ID check narrows the returned CF object to an AXUIElement.
        let bar = value as! AXUIElement
        var children: CFTypeRef?
        let childStatus = AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &children)
        return (children as? [AXUIElement] ?? [], childStatus == .cannotComplete)
    }

    private static func drawnCounts(in agent: AXUIElement, for owners: Set<pid_t>) -> [pid_t: Int]? {
        let windows = elements(for: kAXWindowsAttribute, on: agent)
        guard !windows.isEmpty else { return nil }
        var counts: [pid_t: Int] = [:]
        // MenuBarAgent has a window per display. Count only the largest view of each group.
        for window in windows {
            let grouped = Dictionary(grouping: ownedStatusItems(under: window, owners: owners), by: \.pid)
            for (pid, items) in grouped {
                counts[pid] = max(counts[pid, default: 0], items.count)
            }
        }
        return counts
    }

    private static func ownedStatusItems(
        under container: AXUIElement,
        owners: Set<pid_t>,
        depth: Int = 0
    ) -> [(pid: pid_t, element: AXUIElement)] {
        guard depth < 5 else { return [] }
        return elements(for: kAXChildrenAttribute, on: container).flatMap { element -> [(pid: pid_t, element: AXUIElement)] in
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
            switch value as? String {
            case kAXMenuBarItemRole, kAXButtonRole:
                var pid: pid_t = 0
                guard AXUIElementGetPid(element, &pid) == .success, owners.contains(pid) else { return [] }
                return [(pid, element)]
            case kAXGroupRole, kAXMenuBarRole, kAXLayoutAreaRole, kAXScrollAreaRole, kAXUnknownRole:
                return ownedStatusItems(under: element, owners: owners, depth: depth + 1)
            default:
                return []
            }
        }
    }

    private static func elements(for attribute: String, on element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func performMenuAction(on element: AXUIElement) -> Bool {
        let status = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if status == .success { return true }
        guard status == .actionUnsupported else { return false }
        return AXUIElementPerformAction(element, kAXShowMenuAction as CFString) == .success
    }
}
