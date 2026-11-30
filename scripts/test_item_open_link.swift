import Foundation

// Standalone copy of ItemOpenLink URL / record-name parsing.
// Keep in sync with ToDo42/CloudKitValues.swift.

enum ItemOpenLink {
    static let scheme = "save4two"

    static func url(itemID: UUID) -> URL {
        URL(string: "\(scheme)://item/\(itemID.uuidString)")!
    }

    static func itemID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let host = url.host?.lowercased() ?? ""
        if host == "item" {
            let part = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let id = UUID(uuidString: part) { return id }
        }
        let pieces = url.path.split(separator: "/").map(String.init)
        if host.isEmpty, pieces.count >= 2, pieces[0].lowercased() == "item" {
            return UUID(uuidString: pieces[1])
        }
        if let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "id" })?
            .value {
            return UUID(uuidString: raw)
        }
        return nil
    }

    static func itemID(fromRecordName name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("item-") {
            return UUID(uuidString: String(trimmed.dropFirst("item-".count)))
        }
        return UUID(uuidString: trimmed)
    }

    static func itemID(from userInfo: [AnyHashable: Any]) -> UUID? {
        if let raw = userInfo["itemID"] as? String, let id = UUID(uuidString: raw) { return id }
        if let link = userInfo["link"] as? String, let url = URL(string: link), let id = itemID(from: url) {
            return id
        }
        guard let ck = userInfo["ck"] as? [AnyHashable: Any],
              let qry = ck["qry"] as? [AnyHashable: Any],
              let rid = qry["rid"] as? String else { return nil }
        return itemID(fromRecordName: rid)
    }
}

let sample = UUID(uuidString: "2E4B6C1A-7D30-4F11-9A55-0C1D2E3F4A5B")!
var failures = 0

func expect(_ label: String, _ got: UUID?, _ want: UUID?) {
    let ok = got == want
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(label) got=\(String(describing: got)) want=\(String(describing: want))")
}

let link = ItemOpenLink.url(itemID: sample)
expect("round trip", ItemOpenLink.itemID(from: link), sample)
expect("record name", ItemOpenLink.itemID(fromRecordName: "item-\(sample.uuidString)"), sample)
expect(
    "notification userInfo",
    ItemOpenLink.itemID(from: ["itemID": sample.uuidString, "link": link.absoluteString]),
    sample
)
expect(
    "cloudkit push",
    ItemOpenLink.itemID(from: ["ck": ["qry": ["rid": "item-\(sample.uuidString)"]]]),
    sample
)
expect("other app", ItemOpenLink.itemID(from: URL(string: "https://save4two.com")!), nil)

if failures == 0 {
    print("\nALL ITEM LINK TESTS PASSED")
} else {
    print("\n\(failures) TEST(S) FAILED")
    exit(1)
}
