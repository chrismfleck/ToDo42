import Foundation

enum CloudKitValues {
    static func flag(_ value: Any?) -> Bool {
        guard let value else { return false }
        if let number = value as? NSNumber { return number.intValue != 0 }
        if let flag = value as? Bool { return flag }
        if let int = value as? Int { return int != 0 }
        if let int64 = value as? Int64 { return int64 != 0 }
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return trimmed == "1" || trimmed == "true" || trimmed == "yes"
        }
        return false
    }

    static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let int = value as? Int { return int }
        if let int64 = value as? Int64 { return Int(int64) }
        if let text = value as? String {
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    /// Prefix stored in the existing `itemIDs` field. Production CloudKit rejects
    /// a brand-new `deletedIDs` field, so a delete has to live in a field both
    /// phones can already write. `x:<uuid>` is not a list row.
    static let deletedMark = "x:"

    static func isDeletedMark(_ token: String) -> Bool {
        token.hasPrefix(deletedMark)
    }

    static func markedDeletedID(_ token: String) -> String? {
        guard isDeletedMark(token) else { return nil }
        let id = String(token.dropFirst(deletedMark.count))
        return id.isEmpty ? nil : id
    }

    static func deletedIDs(in catalog: String?) -> [String] {
        (catalog ?? "")
            .split(separator: ",")
            .compactMap { markedDeletedID(String($0)) }
    }

    static func liveItemIDs(in catalog: String?) -> [String] {
        (catalog ?? "")
            .split(separator: ",")
            .map(String.init)
            .filter { !$0.isEmpty && markedDeletedID($0) == nil }
    }

    /// Drop these ids from the live catalog and remember them with an `x:` mark.
    /// Marks stay in insertion order so the cap keeps the most recent deletes.
    static func markDeleted(_ catalog: String?, ids: [String], cap: Int = 500) -> String {
        let drop = Set(ids.filter { !$0.isEmpty })
        let live = liveItemIDs(in: catalog).filter { !drop.contains($0) }
        var deleted = deletedIDs(in: catalog)
        var seen = Set(deleted)
        for id in ids where !id.isEmpty && !seen.contains(id) {
            deleted.append(id)
            seen.insert(id)
        }
        if deleted.count > cap { deleted = Array(deleted.suffix(cap)) }
        return (live.sorted() + deleted.map { deletedMark + $0 }).joined(separator: ",")
    }

    /// Merge item-id catalogs from two devices without losing either side's
    /// additions (used when reconciling the pair record's `itemIDs` string).
    /// Ids already marked deleted are not added back.
    static func mergedItemIDs(_ a: String?, _ b: [String]) -> String {
        let deleted = Set(deletedIDs(in: a))
        var ids = Set(liveItemIDs(in: a))
        for id in b where !id.isEmpty && !deleted.contains(id) && markedDeletedID(id) == nil {
            ids.insert(id)
        }
        let marks = deletedIDs(in: a).map { deletedMark + $0 }
        return (ids.sorted() + marks).joined(separator: ",")
    }

    /// Stable key so the same YouTube video counts as one item across
    /// `youtu.be` and `youtube.com/watch` links. Other links compare as text.
    static func deletionURLKey(_ urlString: String?) -> String? {
        let trimmed = (urlString ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return trimmed.lowercased()
        }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if bare == "youtu.be" {
            let video = url.path.split(separator: "/").first.map(String.init) ?? ""
            if !video.isEmpty { return "yt:\(video)" }
        }
        if bare == "youtube.com" || bare == "m.youtube.com" || bare == "music.youtube.com" {
            if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
               let video = items.first(where: { $0.name == "v" })?.value, !video.isEmpty {
                return "yt:\(video)"
            }
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]), !parts[1].isEmpty {
                return "yt:\(parts[1])"
            }
        }
        var text = trimmed.lowercased()
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// Append ids to the pair's `deletedIDs` list (a co-writable tombstone list
    /// on the pair record). Insertion order is preserved so the cap keeps the
    /// most recently deleted ids; both devices can write this even when they do
    /// not own the item's own CloudKit row (public DB records are creator-only).
    static func mergedDeletedIDs(_ existing: String?, adding: [String], cap: Int = 500) -> String {
        var ids = (existing ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
        var seen = Set(ids)
        for id in adding where !id.isEmpty && !seen.contains(id) {
            ids.append(id)
            seen.insert(id)
        }
        if ids.count > cap { ids = Array(ids.suffix(cap)) }
        return ids.joined(separator: ",")
    }

    /// Remove one id from a catalog string while preserving every other id
    /// (so a concurrent add on the other device is not clobbered).
    static func removingItemID(_ catalog: String?, _ itemID: String) -> String {
        (catalog ?? "")
            .split(separator: ",")
            .map(String.init)
            .filter { $0 != itemID && !$0.isEmpty }
            .sorted()
            .joined(separator: ",")
    }
}

enum PartnerHeartMerge {
    static func partnerJustHearted(
        myRole: PairRole?,
        localChris: Bool,
        localDeena: Bool,
        remoteChris: Bool,
        remoteDeena: Bool
    ) -> Bool {
        switch myRole {
        case .deena:
            return remoteChris && remoteChris != localChris
        case .chris, nil:
            return remoteDeena && remoteDeena != localDeena
        }
    }

    static func mergedChris(
        myRole: PairRole?,
        localChris: Bool,
        remoteChris: Bool
    ) -> Bool {
        // Primary owns chrisHearted; everyone else takes the cloud value.
        myRole == .chris ? localChris : remoteChris
    }

    static func mergedDeena(
        myRole: PairRole?,
        localDeena: Bool,
        remoteDeena: Bool
    ) -> Bool {
        if myRole == .deena { return localDeena }
        // Partner phone stuck on primary: keep a local partner-heart until
        // CloudKit catches up (role-gated merge used to wipe her tap on pull).
        if localDeena { return true }
        return remoteDeena
    }
}

enum ItemDuplicatePick {
    static func keepFirst(
        firstUpdated: Date,
        firstHasPhoto: Bool,
        firstNoteCount: Int,
        firstTitleEmpty: Bool = false,
        secondUpdated: Date,
        secondHasPhoto: Bool,
        secondNoteCount: Int,
        secondTitleEmpty: Bool = false
    ) -> Bool {
        if firstTitleEmpty != secondTitleEmpty { return !firstTitleEmpty }
        if firstUpdated != secondUpdated { return firstUpdated > secondUpdated }
        if firstHasPhoto != secondHasPhoto { return firstHasPhoto }
        return firstNoteCount >= secondNoteCount
    }
}

/// `save4two://item/<uuid>` opens that list item. Notification taps and
/// CloudKit pushes carry the same id.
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
        if let slot = RemoteItemApply.extraSlot(recordName: trimmed) {
            let raw = String(trimmed.dropFirst(ItemPhotos.recordPrefix(slot: slot).count))
            return UUID(uuidString: raw)
        }
        return UUID(uuidString: trimmed)
    }

    static func itemID(from userInfo: [AnyHashable: Any]) -> UUID? {
        if let raw = userInfo["itemID"] as? String, let id = UUID(uuidString: raw) { return id }
        if let link = userInfo["link"] as? String, let url = URL(string: link), let id = itemID(from: url) {
            return id
        }
        guard let ck = dictionary(userInfo["ck"]), let qry = dictionary(ck["qry"]) else { return nil }
        guard let rid = qry["rid"] as? String else { return nil }
        return itemID(fromRecordName: rid)
    }

    private static func dictionary(_ value: Any?) -> [AnyHashable: Any]? {
        if let dict = value as? [AnyHashable: Any] { return dict }
        guard let dict = value as? NSDictionary else { return nil }
        var out: [AnyHashable: Any] = [:]
        for (key, val) in dict {
            guard let key = key as? AnyHashable else { continue }
            out[key] = val
        }
        return out
    }
}

enum ItemPhotos {
    /// Max photos on one item (1 primary + extras).
    static let maxCount = 10
    /// Extra companion slots (CloudKit `extra-` / `extra2-` … `extra9-`).
    static let maxExtraSlots = maxCount - 1

    static func recordPrefix(slot: Int) -> String {
        slot <= 1 ? "extra-" : "extra\(slot)-"
    }

    static func recordName(slot: Int, itemID: UUID) -> String {
        "\(recordPrefix(slot: slot))\(itemID.uuidString)"
    }
}

/// Companion bottom-photo records are also `TDItem` rows that reuse `image`.
/// They must never be applied as list items or they wipe titles and replace
/// the primary photo.
enum TDItemRecordKind: Equatable {
    case listItem
    case extraPhoto
    case unknown

    static func classify(recordName: String, title: String?, sortOrder: Int?) -> TDItemRecordKind {
        if RemoteItemApply.extraSlot(recordName: recordName) != nil {
            return .extraPhoto
        }
        if recordName.hasPrefix("item-") { return .listItem }
        // Negative sortOrder is reserved for companion photo rows, even if a
        // leftover title was written onto the CloudKit record.
        if let sortOrder, sortOrder < 0 { return .extraPhoto }
        let emptyTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if emptyTitle { return .extraPhoto }
        return .listItem
    }
}

enum RemoteItemApply {
    static func resolvedTitle(localTitle: String, remoteTitle: String?) -> String {
        let trimmed = (remoteTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return localTitle }
        return remoteTitle ?? localTitle
    }

    static func shouldApplyRemoteContent(
        localUpdated: Date,
        remoteUpdated: Date,
        localTitle: String,
        remoteTitle: String?
    ) -> Bool {
        let remoteHasTitle = !(remoteTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // Wiped extra-photo rows must never win, even if iCloud stamped them later.
        if !remoteHasTitle { return false }
        if remoteUpdated > localUpdated { return true }
        let localEmpty = localTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return localEmpty
    }

    static func shouldRepublishTitle(localTitle: String, remoteTitle: String?) -> Bool {
        let localHas = !localTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let remoteEmpty = (remoteTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return localHas && remoteEmpty
    }

    /// Catch-up pushes (`allowCreate: false`, empty `notifyKind`) must not invent
    /// CloudKit rows that are simply missing — that resurrected hard-deleted items
    /// when the partner still held a local copy. Explicit adds/edits and full
    /// restore (`allowCreate: true`) still create records as before.
    static func shouldCreateMissingRecord(allowCreate: Bool, notifyKind: String, title: String) -> Bool {
        if allowCreate { return true }
        let kind = notifyKind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kind.isEmpty, kind != "delete" else { return false }
        return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || kind == "heart"
            || kind == "reorder"
    }

    /// A shared list has one host seat and one guest seat. A third person (or a
    /// second partner code reused from an already-paired list) must not join —
    /// that overwrote `guestName`, copied the catalog, and fired partner pushes
    /// at the original couple (Diane on Chris/Deena).
    ///
    /// Allow: empty guest seat, or the same guest re-joining. Hosts reconnect
    /// with Restore, not Join.
    static func canJoinExistingPair(myName: String, hostName: String, guestName: String) -> Bool {
        _ = hostName
        let me = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        let guest = guestName.trimmingCharacters(in: .whitespacesAndNewlines)
        if guest.isEmpty { return true }
        guard !me.isEmpty else { return false }
        return me.caseInsensitiveCompare(guest) == .orderedSame
    }

    static func extraItemID(recordName: String, itemID: String?) -> String? {
        if let itemID, !itemID.isEmpty { return itemID }
        guard let slot = extraSlot(recordName: recordName) else { return nil }
        return String(recordName.dropFirst(ItemPhotos.recordPrefix(slot: slot).count))
    }

    /// Companion photo slot 1…9 from `extra-` / `extra2-` … `extra9-` record names.
    static func extraSlot(recordName: String) -> Int? {
        for slot in (2...ItemPhotos.maxExtraSlots).reversed() {
            if recordName.hasPrefix(ItemPhotos.recordPrefix(slot: slot)) {
                return slot
            }
        }
        if recordName.hasPrefix(ItemPhotos.recordPrefix(slot: 1)) {
            return 1
        }
        return nil
    }

    static func isSecondExtraPhoto(recordName: String) -> Bool {
        extraSlot(recordName: recordName) == 2
    }

    static func isTombstone(notifyKind: String?) -> Bool {
        (notifyKind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "delete"
    }

    /// A re-push (catch-up `pushAll` or an edit) must never overwrite a
    /// tombstoned record, or a delete on one device gets resurrected by the
    /// other device that still holds the item locally. Delete wins.
    static func shouldSkipSaveOverTombstone(existingNotifyKind: String?) -> Bool {
        isTombstone(notifyKind: existingNotifyKind)
    }

    /// True when a row/item was last touched by us (or has no editor yet). Used
    /// to tell an own add whose catalog registration merely raced/failed (heal
    /// it) apart from a genuine remote removal (which arrives as a tombstone).
    static func isOwnEdit(lastEditor: String?, myRole: String?) -> Bool {
        let editor = (lastEditor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if editor.isEmpty { return true }
        return editor == (myRole ?? "")
    }

    /// What Force sync should do with a local item that is not in `pair.itemIDs`.
    /// A live row is only re-listed. A missing row is uploaded only when we
    /// authored it. Deletes, tombstones, and another list's row stay untouched.
    enum CatalogGap: Equatable {
        case skip
        case register
        case upload
    }

    static func catalogGap(
        inLiveCatalog: Bool,
        blocked: Bool,
        remoteFound: Bool,
        remoteConfirmedMissing: Bool,
        tombstone: Bool,
        pairMatches: Bool,
        authoredByMe: Bool
    ) -> CatalogGap {
        if inLiveCatalog || blocked { return .skip }
        if remoteFound {
            if tombstone || !pairMatches { return .skip }
            return .register
        }
        if remoteConfirmedMissing, authoredByMe { return .upload }
        return .skip
    }

    /// A live CloudKit row missing from the shared catalog is usually a brand-new
    /// add whose `registerItemIDs` raced behind the TDItem push that wakes the
    /// partner. Accept `notifyKind == "add"` or a recently created row so the
    /// partner inserts it; older uncatalogued rows stay ignored (pre-tombstone
    /// hard-deletes). Authoritative deletes must already have been filtered via
    /// `deletedIDs` / `x:` marks / the local ledger before this is consulted.
    static func isProvisionalCatalogAdd(
        notifyKind: String?,
        createdAt: Date,
        now: Date = Date(),
        recentSeconds: TimeInterval = 48 * 3600
    ) -> Bool {
        let kind = (notifyKind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if kind == "add" { return true }
        if kind == "delete" { return false }
        return now.timeIntervalSince(createdAt) < recentSeconds
    }

    static func shouldApplyRemoteSort(
        myRole: String?,
        lastEditor: String?,
        notifyKind: String?,
        localSort: Int,
        remoteSort: Int?,
        localUpdated: Date,
        remoteUpdated: Date
    ) -> Bool {
        guard let remoteSort, remoteSort != localSort else { return false }
        let editor = (lastEditor ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let mine = (myRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = (notifyKind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Reorder always wins (even if Restore left both phones on the same
        // seat so lastEditor looks like "our" echo).
        if kind == "reorder" { return true }
        // Never apply our own non-reorder echo.
        if !editor.isEmpty, !mine.isEmpty, editor == mine { return false }
        // Partner rebalance siblings (empty notifyKind) still move the list.
        if !editor.isEmpty, editor != mine { return true }
        return remoteUpdated >= localUpdated
    }

    /// `notifyKind` stays `"reorder"` on the CloudKit row until a later save
    /// replaces it. Every poll re-reads that same row. Banner only when this
    /// save actually moved the item — a heart, photo, or catch-up that left
    /// the old flag in place is not a reorder.
    static func shouldAnnounceReorder(notifyKind: String?, sortChanged: Bool) -> Bool {
        guard sortChanged else { return false }
        return (notifyKind ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() == "reorder"
    }
}

/// One local banner per CloudKit save. Polls (and a pull that both merges
/// content and sort) re-read the same record; `recordChangeTag` identifies
/// that save. Auto-rank writes `rank` and must stay silent.
enum PartnerNotice {
    static func banners(kind: String) -> Bool {
        switch kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "", "rank":
            return false
        default:
            return true
        }
    }

    static func eventKey(recordName: String, changeTag: String?, updatedAt: Date?, kind: String) -> String {
        let kindNorm = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tag = (changeTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let stamp: String
        if !tag.isEmpty {
            stamp = "tag:\(tag)"
        } else if let updatedAt {
            let ms = Int64((updatedAt.timeIntervalSince1970 * 1000).rounded())
            stamp = "t:\(ms)"
        } else {
            stamp = "t:0"
        }
        return "\(recordName)|\(stamp)|\(kindNorm)"
    }

    struct Log {
        private(set) var keys: [String]
        let cap: Int

        init(keys: [String] = [], cap: Int = 300) {
            self.cap = max(cap, 1)
            self.keys = Array(keys.suffix(self.cap))
        }

        /// True the first time `key` is seen.
        mutating func shouldPost(_ key: String) -> Bool {
            if keys.contains(key) { return false }
            keys.append(key)
            if keys.count > cap {
                keys.removeFirst(keys.count - cap)
            }
            return true
        }
    }
}

enum ListReorder {
    static let spacing = 1000

    static func slot(prev: Int?, next: Int?) -> Int? {
        switch (prev, next) {
        case (nil, nil):
            return 0
        case (nil, let next?):
            return next - spacing
        case (let prev?, nil):
            return prev + spacing
        case (let prev?, let next?):
            guard next > prev + 1 else { return nil }
            return prev + (next - prev) / 2
        }
    }

    static func rebalanced(_ count: Int) -> [Int] {
        (0..<count).map { $0 * spacing }
    }
}

/// Home-list order shared by both phones: not-done first, then 2 hearts,
/// then 1 heart, then most recently created. Done items sink to the bottom
/// (same heart / recency rules within done). Tie-break on id so both partners
/// always compute the same sequence after hearts sync.
enum ListAutoRank {
    static func heartCount(chrisHearted: Bool, deenaHearted: Bool) -> Int {
        (chrisHearted ? 1 : 0) + (deenaHearted ? 1 : 0)
    }

    static func heartCount(_ item: TodoItem) -> Int {
        heartCount(chrisHearted: item.chrisHearted, deenaHearted: item.deenaHearted)
    }

    static func compare(_ lhs: TodoItem, _ rhs: TodoItem) -> Bool {
        if lhs.isDone != rhs.isDone {
            return !lhs.isDone && rhs.isDone
        }
        let leftHearts = heartCount(lhs)
        let rightHearts = heartCount(rhs)
        if leftHearts != rightHearts {
            return leftHearts > rightHearts
        }
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    static func ranked(_ items: [TodoItem]) -> [TodoItem] {
        items.sorted(by: compare)
    }

    /// Writes evenly spaced `sortOrder` values to match `ranked`. Returns whether
    /// any row changed.
    ///
    /// Do not call this after a pull, and do not upload the result as
    /// `notifyKind=reorder`. The home list already ranks from hearts / done /
    /// created date. Rewriting `sortOrder` away from the CloudKit value makes
    /// the next poll look like a brand-new reorder — that banner then repeats
    /// forever, because `notifyKind` stays `"reorder"` on the row.
    @discardableResult
    static func applySortOrders(_ items: [TodoItem]) -> Bool {
        let ordered = ranked(items)
        let orders = ListReorder.rebalanced(ordered.count)
        var changed = false
        for (index, item) in ordered.enumerated() {
            let next = orders[index]
            if item.sortOrder != next {
                item.sortOrder = next
                changed = true
            }
        }
        return changed
    }
}

/// Deletes this phone has made. Survives relaunch, and is checked before any
/// iCloud row is shown again. A partner still on an older build can push a
/// YouTube item back into the catalog; this list is what keeps it off the screen.
enum DeletedItemLedger {
    private struct Record: Codable {
        var id: String
        var urlKey: String
    }

    private static let cap = 500
    private static let keyPrefix = "todo42.deletedLedger.v1."

    static func record(pairID: String?, id: UUID, urlString: String?) {
        let idString = id.uuidString
        var rows = load(pairID: pairID).filter { $0.id != idString }
        rows.append(Record(id: idString, urlKey: CloudKitValues.deletionURLKey(urlString) ?? ""))
        save(rows, pairID: pairID)
    }

    /// A deliberate new save of the same link should stick. The old row's id
    /// stays suppressed so that CloudKit copy cannot come back under the old id.
    static func allowAgain(pairID: String?, urlString: String?, id: UUID) {
        let idString = id.uuidString
        let key = CloudKitValues.deletionURLKey(urlString) ?? ""
        var rows = load(pairID: pairID).filter { $0.id != idString }
        if !key.isEmpty {
            for index in rows.indices where rows[index].urlKey == key {
                rows[index].urlKey = ""
            }
        }
        save(rows, pairID: pairID)
    }

    static func contains(pairID: String?, id: String) -> Bool {
        load(pairID: pairID).contains { $0.id == id }
    }

    static func containsURL(pairID: String?, urlString: String?) -> Bool {
        guard let key = CloudKitValues.deletionURLKey(urlString), !key.isEmpty else { return false }
        return load(pairID: pairID).contains { $0.urlKey == key }
    }

    static func ids(pairID: String?) -> [String] {
        load(pairID: pairID).map(\.id)
    }

    private static func storageKey(pairID: String?) -> String {
        let id = (pairID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return keyPrefix + (id.isEmpty ? "local" : id)
    }

    private static func load(pairID: String?) -> [Record] {
        guard let data = UserDefaults.standard.data(forKey: storageKey(pairID: pairID)),
              let rows = try? JSONDecoder().decode([Record].self, from: data) else {
            return []
        }
        return rows
    }

    private static func save(_ rows: [Record], pairID: String?) {
        let trimmed = rows.count > cap ? Array(rows.suffix(cap)) : rows
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        UserDefaults.standard.set(data, forKey: storageKey(pairID: pairID))
    }
}
