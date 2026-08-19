import OSLog

public enum Log {
    public static let app = Logger(subsystem: AppInfo.bundleIdentifier, category: "app")
    public static let windows = Logger(subsystem: AppInfo.bundleIdentifier, category: "windows")
    public static let input = Logger(subsystem: AppInfo.bundleIdentifier, category: "input")
    public static let switcher = Logger(subsystem: AppInfo.bundleIdentifier, category: "switcher")
    public static let thumbnails = Logger(subsystem: AppInfo.bundleIdentifier, category: "thumbnails")
    public static let permissions = Logger(subsystem: AppInfo.bundleIdentifier, category: "permissions")
    public static let updates = Logger(subsystem: AppInfo.bundleIdentifier, category: "updates")
}
