import Foundation

/// The app was called "Maple EXP" before it was MStr: on launch, its data folder and settings move over
/// (never over anything MStr already has).
enum Migration {
    static let oldBundleID = "local.maple-exp.overlay"
    static let oldFolder = "Maple EXP"
    static let folder = "MStr"

    static func run(fileManager fm: FileManager = .default,
                    appSupport: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                    oldSettings: [String: Any]? = UserDefaults.standard.persistentDomain(forName: oldBundleID),
                    newDefaults: UserDefaults = .standard) {
        let old = appSupport.appendingPathComponent(oldFolder, isDirectory: true)
        let new = appSupport.appendingPathComponent(folder, isDirectory: true)
        if fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: new.path) {
            try? fm.moveItem(at: old, to: new)
        }
        for (key, value) in oldSettings ?? [:] where newDefaults.object(forKey: key) == nil {
            newDefaults.set(value, forKey: key)
        }
    }
}
