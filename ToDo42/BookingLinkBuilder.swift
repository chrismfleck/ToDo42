import Foundation

/// Builds Reserve Now / Book Now / Shop booking URLs from a title, original link, and place.
/// Foundation-only so `scripts/test_booking_link.swift` can compile it without SwiftUI.
enum BookingLinkBuilder {
    struct Place: Equatable {
        var latitude: Double?
        var longitude: Double?
        var locality: String?
    }

    struct AutoFillResult: Equatable {
        var url: String
        var lastGenerated: String
    }

    static func applyPill(
        _ pill: String,
        currentURL: String,
        lastGenerated: String,
        title: String,
        originalLink: String,
        place: Place?,
        stay22AID: String,
        amazonTag: String,
        creatorHandle: String
    ) -> AutoFillResult? {
        guard shouldReplace(
            current: currentURL,
            lastGenerated: lastGenerated,
            originalLink: originalLink
        ) else { return nil }
        let kind = pill.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind.isEmpty {
            return AutoFillResult(url: "", lastGenerated: "")
        }
        let built = bookingURL(
            pill: kind,
            title: title,
            originalLink: originalLink,
            place: place,
            stay22AID: stay22AID,
            amazonTag: amazonTag,
            creatorHandle: creatorHandle
        ) ?? ""
        return AutoFillResult(url: built, lastGenerated: built)
    }

    static func shouldReplace(current: String, lastGenerated: String, originalLink: String) -> Bool {
        let cur = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if cur.isEmpty { return true }
        if !lastGenerated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           urlsEqual(cur, lastGenerated) {
            return true
        }
        let original = originalLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if !original.isEmpty, urlsEqual(cur, original), isReusableProvider(original) {
            return true
        }
        return false
    }

    static func bookingURL(
        pill: String,
        title: String,
        originalLink: String,
        place: Place?,
        stay22AID: String,
        amazonTag: String,
        creatorHandle: String
    ) -> String? {
        let kind = pill.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = originalLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if isReusableProvider(original, for: kind) {
            if kind.caseInsensitiveCompare("Shop") == .orderedSame {
                return applyAmazonTag(original, amazonTag)
            }
            return original
        }
        let clean = cleanSearchTitle(title)
        guard !clean.isEmpty else { return nil }
        let locality = place?.locality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch kind.lowercased() {
        case "book now", "book":
            return bookNowURL(
                title: clean,
                locality: locality,
                place: place,
                stay22AID: stay22AID,
                creatorHandle: creatorHandle
            )
        case "reserve now", "reserve":
            return openTableSearchURL(title: clean, locality: locality)
        case "shop", "buy":
            return amazonSearchURL(title: clean, amazonTag: amazonTag)
        default:
            return nil
        }
    }

    static func cleanSearchTitle(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let sites = [
            "opentable", "resy", "tock", "exploretock",
            "instagram", "tiktok", "facebook", "youtube",
            "booking(?:\\.com)?", "airbnb", "amazon(?:\\.com)?",
            "hotels\\.com", "expedia", "vrbo", "stay22", "tripadvisor",
        ].joined(separator: "|")
        let pattern = "(?i)(?:\\s+(?:on|via|at)\\s+|\\s*[-–—|:•]+\\s*)(?:\(sites))\\b\\s*[-–—|:•]*$"
        for _ in 0..<4 {
            let next = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if next == text { break }
            text = next
        }
        if text.count >= 2 {
            let first = text.first
            let last = text.last
            if first == "\"", last == "\"" { text = String(text.dropFirst().dropLast()) }
            if first == "'", last == "'" { text = String(text.dropFirst().dropLast()) }
        }
        return text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|:•")))
    }

    static func isAppGenerated(_ raw: String) -> Bool {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host else { return false }
        let h = stripWWW(host)
        let path = url.path.lowercased()
        let items = queryItems(url)
        if h == "stay22.com" || h.hasSuffix(".stay22.com") {
            return path.contains("/allez/")
        }
        if h == "booking.com" || h.hasSuffix(".booking.com") {
            return path.contains("searchresults") && items["ss"] != nil
        }
        if h == "opentable.com" || h.hasSuffix(".opentable.com") {
            let trimmedPath = path.hasSuffix("/") ? String(path.dropLast()) : path
            return trimmedPath == "/s" && items["term"] != nil
        }
        if isAmazonStoreHost(h) {
            let trimmedPath = path.hasSuffix("/") ? String(path.dropLast()) : path
            return (trimmedPath == "/s" || trimmedPath.hasPrefix("/s/")) && items["k"] != nil
        }
        return false
    }

    /// Drop another creator's Stay22 `aid` or Amazon `tag` when saving their public spot.
    static func withoutForeignAffiliate(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = URL(string: text), let host = url.host else { return text }
        let h = stripWWW(host)
        if h == "stay22.com" || h.hasSuffix(".stay22.com"), url.path.lowercased().contains("/allez/") {
            let items = queryItems(url)
            if let link = items["link"], !link.isEmpty {
                return withoutForeignAffiliate(link)
            }
            let hotel = items["hotelname"] ?? ""
            let address = items["address"] ?? ""
            var term = address.isEmpty ? hotel : address
            if !hotel.isEmpty, !address.isEmpty,
               address.range(of: hotel, options: .caseInsensitive) == nil {
                term = "\(hotel) \(address)"
            }
            if term.isEmpty { return "" }
            return bookingDotComSearchURL(term: term) ?? ""
        }
        if isAmazonStoreHost(h) {
            return removingQueryItem(url, name: "tag")
        }
        return text
    }

    static func urlsEqual(_ a: String, _ b: String) -> Bool {
        let left = a.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = b.trimmingCharacters(in: .whitespacesAndNewlines)
        if left.isEmpty || right.isEmpty { return left.isEmpty && right.isEmpty }
        if left == right { return true }
        guard let ua = URL(string: left), let ub = URL(string: right) else {
            return left.lowercased() == right.lowercased()
        }
        return identityKey(ua) == identityKey(ub)
    }

    static func applyAmazonTag(_ raw: String, _ amazonTag: String) -> String {
        let tag = amazonTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty, let url = URL(string: raw), let host = url.host,
              isAmazonStoreHost(stripWWW(host)) else { return raw }
        var items = queryItems(url)
        if items["tag"] != nil { return raw }
        items["tag"] = tag
        return replacingQuery(url, items: items) ?? raw
    }

    // MARK: - Pills

    private static func bookNowURL(
        title: String,
        locality: String,
        place: Place?,
        stay22AID: String,
        creatorHandle: String
    ) -> String? {
        let aid = stay22AID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if aid.isEmpty {
            return bookingDotComSearchURL(term: searchTerm(title: title, locality: locality))
        }
        let address = searchTerm(title: title, locality: locality)
        var query: [(String, String)] = [
            ("aid", aid),
            ("hotelname", title),
            ("address", address),
        ]
        if let lat = place?.latitude, let lng = place?.longitude,
           lat != 0 || lng != 0 {
            query.append(("lat", coordString(lat)))
            query.append(("lng", coordString(lng)))
        }
        let campaign = creatorHandle.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "_")
        if !campaign.isEmpty {
            query.append(("campaign", campaign))
        }
        return makeURL("https://www.stay22.com/allez/roam", query: query)
    }

    private static func openTableSearchURL(title: String, locality: String) -> String? {
        makeURL("https://www.opentable.com/s", query: [
            ("term", searchTerm(title: title, locality: locality)),
        ])
    }

    private static func amazonSearchURL(title: String, amazonTag: String) -> String? {
        var query: [(String, String)] = [("k", title)]
        let tag = amazonTag.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tag.isEmpty {
            query.append(("tag", tag))
        }
        return makeURL("https://www.amazon.com/s", query: query)
    }

    private static func bookingDotComSearchURL(term: String) -> String? {
        makeURL("https://www.booking.com/searchresults.html", query: [("ss", term)])
    }

    private static func searchTerm(title: String, locality: String) -> String {
        if locality.isEmpty { return title }
        if title.range(of: locality, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
            return title
        }
        return "\(title) \(locality)"
    }

    private static func isReusableProvider(_ raw: String, for pill: String) -> Bool {
        let kind = pill.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let host = host(of: raw) else { return false }
        switch kind {
        case "book now", "book":
            return isStay22SupportedHost(host)
        case "reserve now", "reserve":
            return isReserveHost(host)
        case "shop", "buy":
            return isAmazonStoreHost(host)
        default:
            return false
        }
    }

    private static func isReusableProvider(_ raw: String) -> Bool {
        guard let host = host(of: raw) else { return false }
        return isStay22SupportedHost(host) || isReserveHost(host) || isAmazonStoreHost(host)
    }

    static func isStay22SupportedHost(_ host: String) -> Bool {
        let h = stripWWW(host)
        let exact = [
            "booking.com", "agoda.com", "hotels.com", "hoteles.com", "hoteis.com",
            "vrbo.com", "abritel.fr", "stayz.com.au", "bookabach.co.nz", "fewo-direkt.de",
            "kayak.com", "momondo.com", "hotelscombined.com", "cheapflights.com",
            "getyourguide.com", "stay22.com",
            "trip.com", "abnb.me",
        ]
        if exact.contains(where: { h == $0 || h.hasSuffix("." + $0) }) { return true }
        if h == "airbnb.com" || h.hasPrefix("airbnb.") || h.hasSuffix(".airbnb.com") { return true }
        if h.hasPrefix("expedia.") || h == "expedia.com" || h.hasSuffix(".expedia.com") { return true }
        return false
    }

    static func isReserveHost(_ host: String) -> Bool {
        let h = stripWWW(host)
        return ["opentable.com", "resy.com", "tock.com", "exploretock.com"].contains {
            h == $0 || h.hasSuffix("." + $0)
        }
    }

    static func isAmazonStoreHost(_ host: String) -> Bool {
        let h = stripWWW(host)
        if h == "amzn.to" || h.hasSuffix(".amzn.to") || h.contains("amazonaws") { return false }
        if h == "amazon.com" || h.hasSuffix(".amazon.com") { return true }
        if h.hasPrefix("amazon.") { return true }
        if h == "smile.amazon.com" { return true }
        return false
    }

    // MARK: - URL helpers

    private static func makeURL(_ base: String, query: [(String, String)]) -> String? {
        guard var components = URLComponents(string: base) else { return nil }
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.url?.absoluteString
    }

    private static func queryItems(_ url: URL) -> [String: String] {
        var result: [String: String] = [:]
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.forEach { item in
            guard let value = item.value, result[item.name] == nil else { return }
            result[item.name] = value
        }
        return result
    }

    private static func replacingQuery(_ url: URL, items: [String: String]) -> String? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url?.absoluteString
    }

    private static func removingQueryItem(_ url: URL, name: String) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.queryItems = components.queryItems?.filter { $0.name != name }
        if components.queryItems?.isEmpty == true {
            components.queryItems = nil
        }
        return components.url?.absoluteString ?? url.absoluteString
    }

    private static func host(of raw: String) -> String? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return nil
        }
        return stripWWW(host)
    }

    private static func stripWWW(_ host: String) -> String {
        let lower = host.lowercased()
        if lower.hasPrefix("www.") { return String(lower.dropFirst(4)) }
        return lower
    }

    private static func identityKey(_ url: URL) -> String {
        let host = stripWWW(url.host ?? "")
        var path = url.path
        if path.count > 1, path.hasSuffix("/") { path = String(path.dropLast()) }
        let query = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { "\($0.name)=\($0.value ?? "")" }
            .sorted()
            .joined(separator: "&")
        return "\(host)\(path.lowercased())?\(query)"
    }

    private static func coordString(_ value: Double) -> String {
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0"), text.contains(".") {
            text.removeLast()
        }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
