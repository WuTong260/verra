import Foundation

/// Lightweight Simplified Chinese / English localization helper that follows
/// the system language (`Locale.preferredLanguages`) without extra bundle setup.
public enum VerraL10n {
    public static var isZh: Bool {
        if let first = Locale.preferredLanguages.first?.lowercased() {
            return first.hasPrefix("zh")
        }
        return false
    }

    public static func tr(_ zh: String, _ en: String) -> String {
        isZh ? zh : en
    }
}
