/// Puts the windows of one app next to each other.
public enum AppGroups {
    /// Groups keep the order in which their app first appears, and windows
    /// keep their order inside the group. With the most recently used window
    /// first, apps are therefore ordered by their last used window, and each
    /// group starts with it.
    public static func arrange<Item, App: Hashable>(_ items: [Item], by app: (Item) -> App) -> [[Item]] {
        var groups: [[Item]] = []
        var place: [App: Int] = [:]
        for item in items {
            let key = app(item)
            if let index = place[key] {
                groups[index].append(item)
            } else {
                place[key] = groups.count
                groups.append([item])
            }
        }
        return groups
    }

    /// Which card is highlighted when the switcher opens. `recent` lists the
    /// windows most recently used first, `shown` the cards in their order, and
    /// cards of apps without a window are in neither count.
    ///
    /// Forwards it is the previously used window, wherever its app put it.
    /// Backwards it is the last card.
    public static func start<ID: Equatable>(recent: [ID], shown: [ID], firstIsInUse: Bool, backwards: Bool) -> Int {
        if backwards { return shown.lastIndex { recent.contains($0) } ?? 0 }
        let start = RecentOrder.startIndex(count: recent.count, firstIsInUse: firstIsInUse, backwards: false)
        guard recent.indices.contains(start) else { return 0 }
        return shown.firstIndex(of: recent[start]) ?? 0
    }

    /// Where the highlight goes after an update, as a position in `new`.
    /// It stays on its window. If that one is gone, it moves to the window that
    /// took its place, but stays with the same app while that has any left.
    public static func selection<ID: Equatable, App: Equatable>(
        after old: [(id: ID, app: App)], selected: Int, in new: [(id: ID, app: App)]) -> Int {
        guard old.indices.contains(selected), !new.isEmpty else { return 0 }
        if let same = new.firstIndex(where: { $0.id == old[selected].id }) { return same }
        let app = old[selected].app
        let next = min(selected, new.count - 1)
        if new[next].app == app { return next }
        return new.lastIndex { $0.app == app } ?? next
    }
}
