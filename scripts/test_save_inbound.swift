import Foundation

enum CreatorHandle {
    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^@+", with: "", options: .regularExpression)
            .lowercased()
    }
}

struct SaveInboundLink: Equatable {
    var handle: String
    var pairID: String
    var itemID: String

    static func parse(_ url: URL) -> SaveInboundLink? {
        let scheme = (url.scheme ?? "").lowercased()
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let isHTTPS = scheme == "https" || scheme == "http"
        let isAppHost = host == "app.save4two.com"
        let isCustom = scheme == "save4two" && (host == "save" || path.hasPrefix("/save") || host.isEmpty && path.contains("save"))
        let isSavePath = path == "/save" || path.hasPrefix("/save/") || host == "save"
        guard (isHTTPS && isAppHost && isSavePath) || isCustom else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String {
            items.first(where: { $0.name.lowercased() == name })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let handle = CreatorHandle.normalize(value("handle"))
        let pair = value("pair").replacingOccurrences(of: "^pair-", with: "", options: .regularExpression)
        var item = value("item").replacingOccurrences(of: "^item-", with: "", options: .regularExpression)
        if item.isEmpty {
            let tail = url.path.split(separator: "/").map(String.init)
            if let last = tail.last, last.lowercased() != "save" {
                item = last.replacingOccurrences(of: "^item-", with: "", options: .regularExpression)
            }
        }
        guard !item.isEmpty else { return nil }
        guard !handle.isEmpty || !pair.isEmpty else { return nil }
        return SaveInboundLink(handle: handle, pairID: pair, itemID: item)
    }
}

var failures = 0
func expect(_ label: String, _ got: SaveInboundLink?, handle: String, pair: String, item: String) {
    let ok = got?.handle == handle && got?.pairID == pair && got?.itemID == item
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(label) got=\(String(describing: got))")
}

expect(
    "https handle",
    SaveInboundLink.parse(URL(string: "https://app.save4two.com/save?handle=Deena&item=ABC")!),
    handle: "deena",
    pair: "",
    item: "ABC"
)
expect(
    "https pair prefix",
    SaveInboundLink.parse(URL(string: "https://app.save4two.com/save?pair=pair-XYZ&item=item-111")!),
    handle: "",
    pair: "XYZ",
    item: "111"
)
expect(
    "custom scheme",
    SaveInboundLink.parse(URL(string: "save4two://save?handle=chris&item=demo-1")!),
    handle: "chris",
    pair: "",
    item: "demo-1"
)
if SaveInboundLink.parse(URL(string: "https://app.save4two.com/@deena")!) != nil {
    failures += 1
    print("FAIL creator page should not parse as save")
} else {
    print("ok  creator page ignored")
}
if SaveInboundLink.parse(URL(string: "save4two://item/2E4B6C1A-7D30-4F11-9A55-0C1D2E3F4A5B")!) != nil {
    failures += 1
    print("FAIL item deep link should not parse as save")
} else {
    print("ok  item deep link ignored")
}

if failures == 0 {
    print("\nALL SAVE INBOUND TESTS PASSED")
} else {
    print("\n\(failures) TEST(S) FAILED")
    exit(1)
}
