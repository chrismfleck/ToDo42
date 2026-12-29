import Foundation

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

var failures = 0
func expect(_ label: String, _ got: Bool, _ want: Bool) {
    if got != want { failures += 1 }
    print("\(got == want ? "ok  " : "FAIL") \(label) got=\(got) want=\(want)")
}
func expectEq(_ label: String, _ got: String?, _ want: String?) {
    if got != want { failures += 1 }
    print("\(got == want ? "ok  " : "FAIL") \(label) got=\(got ?? "nil") want=\(want ?? "nil")")
}

expect("normalize at", CreatorHandle.normalize("@Chris.Fleck") == "chris.fleck", true)
expect("valid simple", CreatorHandle.isValid("deena"), true)
expect("valid dots", CreatorHandle.isValid("save4.two"), true)
expect("reject space", CreatorHandle.isValid("chris fleck"), false)
expect("reject preview", CreatorHandle.isValid("preview"), false)
expect("reject short", CreatorHandle.isValid("a"), false)
expectEq("record", CreatorHandle.recordName(for: "@Deena"), "handle-deena")
expectEq("url", CreatorHandle.pageURL(for: "Deena")?.absoluteString, "https://app.save4two.com/@deena")

if failures == 0 {
    print("\nALL CREATOR HANDLE TESTS PASSED")
} else {
    print("\n\(failures) TEST(S) FAILED")
    exit(1)
}
