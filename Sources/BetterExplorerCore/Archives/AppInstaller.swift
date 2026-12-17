import Foundation

/// The app a mounted disk image is there to install, and where it goes. Reads folders, so callers stay off the main thread.
public struct AppInstaller: Equatable, Sendable {
    public let volume: URL
    public let app: URL

    public var name: String { app.deletingPathExtension().lastPathComponent }

    /// The volume's one app, when the image is an installer: the app sits beside a link to /Applications, or is alone
    /// (documents may accompany it, other folders may not). Several apps are left to the user.
    public static func find(in volume: URL, fileManager: FileManager = .default) -> AppInstaller? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey]
        guard let items = try? fileManager.contentsOfDirectory(at: volume, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else {
            return nil
        }
        var apps: [URL] = []
        var hasFolder = false
        var hasApplicationsLink = false
        for item in items {
            guard let values = try? item.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true || values.isAliasFile == true {
                hasApplicationsLink = hasApplicationsLink || leadsToApplications(item)
            } else if values.isDirectory == true {
                if item.pathExtension.lowercased() == "app" {
                    if !isSetupTool(item) { apps.append(item) }
                } else if values.isPackage != true {
                    hasFolder = true
                }
            }
        }
        guard apps.count == 1, hasApplicationsLink || !hasFolder else { return nil }
        return AppInstaller(volume: volume, app: apps[0])
    }

    /// "Install Something.app" and "Something Uninstaller.app" are run from the image, not copied.
    private static func isSetupTool(_ app: URL) -> Bool {
        let name = app.deletingPathExtension().lastPathComponent.lowercased()
        return ["install ", "uninstall "].contains { name.hasPrefix($0) } || name.hasSuffix("installer")
            || ["install", "uninstall"].contains(name)
    }

    /// Resolves the link without mounting or asking anything.
    private static func leadsToApplications(_ link: URL) -> Bool {
        let applications = URL(fileURLWithPath: "/Applications").resolvingSymlinksInPath().path
        guard let target = try? URL(resolvingAliasFileAt: link, options: [.withoutUI, .withoutMounting]) else { return false }
        return target.resolvingSymlinksInPath().path == applications
    }

    /// /Applications, or the user's own Applications folder on an account that may not change it (no password is asked).
    public static func applicationsFolder(shared: URL = URL(fileURLWithPath: "/Applications", isDirectory: true),
                                          home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        FileManager.default.isWritableFile(atPath: shared.path) ? shared : home.appendingPathComponent("Applications", isDirectory: true)
    }

    /// The version people see, e.g. "2.7.3". Read from the file each time: `Bundle` keeps what it read before a replacement.
    public static func version(of app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let version = info["CFBundleShortVersionString"] as? String, !version.isEmpty else { return nil }
        return version
    }
}
