import Foundation

/// User-facing text is written in English at the call site and resolved through
/// Localizable.strings, so a new language is a new `.lproj` folder and nothing
/// else. English needs no entry: the key is its own value.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Localized format string with arguments, for example `L("%d running", count)`.
func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: Bundle.main.localizedString(forKey: key, value: key, table: nil), arguments: args)
}
