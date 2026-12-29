import Foundation

/// Public `@handle` for `https://app.save4two.com/@handle`.
/// CloudKit record `TDCreatorHandle` / `handle-<lowercase>`.
enum CreatorHandle {
    static let minLength = 2
    static let maxLength = 30

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^@+", with: "", options: .regularExpression)
            .lowercased()
    }

    static func isValid(_ raw: String) -> Bool {
        let handle = normalize(raw)
        guard handle.count >= minLength, handle.count <= maxLength else { return false }
        if handle == "preview" || handle == "save" { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        guard handle.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        if handle.hasPrefix(".") || handle.hasSuffix(".") { return false }
        if handle.hasPrefix("-") || handle.hasSuffix("-") { return false }
        if handle.hasPrefix("_") || handle.hasSuffix("_") { return false }
        return true
    }

    static func recordName(for raw: String) -> String? {
        let handle = normalize(raw)
        guard isValid(handle) else { return nil }
        return "handle-\(handle)"
    }

    static func pageURL(for raw: String) -> URL? {
        let handle = normalize(raw)
        guard isValid(handle) else { return nil }
        return URL(string: "https://app.save4two.com/@\(handle)")
    }
}
