import Foundation

enum MenuSearch {
    static func results(
        in items: [MenuBarItem], matching query: String, hiddenBundleIDs: Set<String>
    ) -> [MenuBarItem] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let matchingItems = items.filter { item in
            tokens.allSatisfy { token in
                item.name.localizedStandardContains(token) || item.bundleID.localizedStandardContains(token)
            }
        }

        let hidden = matchingItems.filter { hiddenBundleIDs.contains($0.bundleID) }
        let visible = matchingItems.filter { !hiddenBundleIDs.contains($0.bundleID) }
        return hidden + visible
    }

    static func nextSelection(in results: [MenuBarItem], currentID: String?, offset: Int) -> MenuBarItem? {
        let eligibleItems = results.filter { $0.pid > 0 }
        guard !eligibleItems.isEmpty else { return nil }
        guard let currentIndex = eligibleItems.firstIndex(where: { $0.id == currentID }) else {
            return offset < 0 ? eligibleItems.last : eligibleItems.first
        }

        let count = eligibleItems.count
        let nextIndex = (currentIndex + offset % count) % count
        return eligibleItems[nextIndex < 0 ? nextIndex + count : nextIndex]
    }
}
