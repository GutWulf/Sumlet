import Foundation

// Keep the first notebook at its original key so updates preserve existing text.
// Only the index and active editor are needed when switching notebooks.
final class Books {
    private let defaults: UserDefaults
    private let first = "notebook.v1"
    private let indexKey = "books.v1"
    private let activeKey = "selectedBook.v1"
    private var entries: [[String:String]]
    private(set) var current: Int
    var names: [String] { entries.map { $0["name"]! } }
    var title: String { entries[current]["name"]! }
    private var key: String { entries[current]["id"]! }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.array(forKey: indexKey) as? [[String:String]] ?? []
        entries = saved.filter { $0["id"]?.hasPrefix("notebook.") == true && $0["name"] != nil }
        if entries.isEmpty { entries = [["id": first, "name": "Notebook 1"]] }
        let selected = defaults.string(forKey: activeKey)
        current = entries.firstIndex { $0["id"] == selected } ?? 0
    }

    var text: String {
        get { defaults.string(forKey: key) ?? (key == first ? sample : "") }
        set { defaults.set(newValue, forKey: key) }
    }
    func select(_ index: Int) {
        guard entries.indices.contains(index) else {return}
        current = index
        defaults.set(key, forKey: activeKey)
    }
    func add() {
        var number = entries.count + 1
        let used = Set(names)
        while used.contains("Notebook \(number)") { number += 1 }
        entries.append(["id": "notebook." + UUID().uuidString, "name": "Notebook \(number)"])
        defaults.set(entries, forKey: indexKey)
        select(entries.count - 1)
    }
    func rename(_ name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {return}
        entries[current]["name"] = String(cleaned.prefix(64))
        defaults.set(entries, forKey: indexKey)
    }
    func deleteCurrent() {
        let removed = key
        entries.remove(at: current)
        if entries.isEmpty {
            add()
        } else {
            defaults.set(entries, forKey: indexKey)
            select(min(current, entries.count-1))
        }
        defaults.removeObject(forKey: removed)
    }
}
