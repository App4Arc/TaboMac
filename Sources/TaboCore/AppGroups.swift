/// Puts the windows of one app next to each other.
public enum AppGroups {
    /// Groups keep the order in which their app first appears, and windows
    /// keep their order inside the group. With the most recently used window
    /// first, each group therefore starts with the app's last used window.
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
