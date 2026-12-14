import Foundation

struct AppInfo: Hashable, Sendable {
    let name: String
    let url: URL
}

/// Installed apps, used as the options of Jev's `target_app` Choice and as speech-recognition hints.
struct AppCatalog: Sendable {
    /// Jev allows 255 options per Choice; keep one slot for `none`.
    static let maxApps = 254

    let apps: [AppInfo]
    private let byName: [String: AppInfo]

    init(apps: [AppInfo]) {
        self.apps = apps
        self.byName = Dictionary(apps.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func app(named name: String) -> AppInfo? { byName[name] }

    static func scan() -> AppCatalog {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        // Ordered by priority: if we're over the option limit, the tail gets dropped.
        let dirs = ["/System/Applications", "/Applications", "\(home)/Applications",
                    "/System/Applications/Utilities", "/Applications/Utilities"]
        var seen = Set<String>()
        var found: [AppInfo] = []
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items.sorted() where item.hasSuffix(".app") && !item.hasPrefix(".") {
                let path = (dir as NSString).appendingPathComponent(item)
                let name = (fm.displayName(atPath: path) as NSString).deletingPathExtension
                guard seen.insert(name).inserted else { continue }
                found.append(AppInfo(name: name, url: URL(fileURLWithPath: path)))
            }
        }
        return AppCatalog(apps: Array(found.prefix(maxApps)))
    }
}
