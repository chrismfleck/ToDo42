import Foundation
import Observation
import SwiftData
import CloudKit
import UIKit
import UserNotifications

enum PairRole: String, Codable {
    case chris
    case deena

    /// User-facing seat label. CloudKit still stores `chris` / `deena`.
    var seatLabel: String {
        switch self {
        case .chris: return "primary"
        case .deena: return "partner"
        }
    }
}

struct PairProfile: Codable, Identifiable, Hashable {
    var pairID: String
    var roleRaw: String
    var inviteCode: String?
    var myName: String
    var partnerName: String
    /// Digits for SMS from the Share Extension (on-device / App Group only).
    var partnerPhone: String

    var id: String { pairID }

    var role: PairRole? {
        get { PairRole(rawValue: roleRaw) }
        set { roleRaw = newValue?.rawValue ?? "" }
    }

    init(
        pairID: String,
        role: PairRole,
        inviteCode: String?,
        myName: String,
        partnerName: String,
        partnerPhone: String = ""
    ) {
        self.pairID = pairID
        self.roleRaw = role.rawValue
        self.inviteCode = inviteCode
        self.myName = myName
        self.partnerName = partnerName
        self.partnerPhone = partnerPhone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pairID = try c.decode(String.self, forKey: .pairID)
        roleRaw = try c.decode(String.self, forKey: .roleRaw)
        inviteCode = try c.decodeIfPresent(String.self, forKey: .inviteCode)
        myName = try c.decode(String.self, forKey: .myName)
        partnerName = try c.decode(String.self, forKey: .partnerName)
        partnerPhone = try c.decodeIfPresent(String.self, forKey: .partnerPhone) ?? ""
    }
}

@Observable
@MainActor
final class PairSession {
    static let shared = PairSession()

    var pairID: String?
    var role: PairRole?
    var inviteCode: String?
    var myName = ""
    var partnerName = ""
    /// Partner mobile for “Also text to partner” in the Share Extension.
    var partnerPhone = ""
    /// Public creator @handle for this private pair (lowercase, no @).
    var creatorHandle = ""
    var stay22AID = ""
    var amazonTag = ""
    var statusMessage = ""
    var isBusy = false
    /// Known pairs on this phone (including the active one once persisted).
    var savedPairs: [PairProfile] = []
    /// True while the pair sheet is collecting a second (or first) invite/join.
    var isComposingNewPair = false
    /// Bumps when a local head photo changes so SwiftUI refreshes initials/photos.
    var headPhotoRevision = 0
    /// Which seat heart the user just tapped (so saveHeart writes that flag only).
    var pendingHeartSeat: PairRole?

    private let defaults = UserDefaults.standard
    private let appGroupDefaults = UserDefaults(suiteName: AppGroup.id)
    private let pairKey = "todo42.pairID"
    private let roleKey = "todo42.pairRole"
    private let codeKey = "todo42.inviteCode"
    private let myNameKey = "todo42.myName"
    private let partnerNameKey = "todo42.partnerName"
    private let partnerPhoneKey = "todo42.partnerPhone"
    private let pairHistoryKey = "todo42.pairIDHistory"
    private let savedPairsKey = "todo42.savedPairs"
    private let joinedAsGuestKey = "todo42.joinedAsGuest"
    private let activePairAppGroupKey = "todo42.activePairID"
    /// Must match Share Extension `PartnerTextHandoff` App Group key.
    private let partnerPhoneAppGroupKey = "todo42.partnerPhone"
    private let creatorHandleKeyPrefix = "todo42.creatorHandle."
    private let stay22KeyPrefix = "todo42.stay22AID."
    private let amazonTagKeyPrefix = "todo42.amazonTag."

    var isPaired: Bool { pairID != nil && role != nil }
    var isApplyingRemote = false
    var hasMultiplePairs: Bool { savedPairs.count > 1 }

    var trimmedMyName: String {
        myName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedPartnerName: String {
        partnerName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedPartnerPhone: String {
        PartnerPhone.normalized(partnerPhone)
    }

    var hasNames: Bool {
        !trimmedMyName.isEmpty && !trimmedPartnerName.isEmpty
    }

    var hasPartnerPhone: Bool {
        trimmedPartnerPhone.count >= 7
    }

    var myHeartLabel: String { trimmedMyName.isEmpty ? "YourName" : trimmedMyName }
    var partnerHeartLabel: String { trimmedPartnerName.isEmpty ? "PartnerName" : trimmedPartnerName }
    var revealCategoryRaw: String?
    /// Set when a notification or save4two:// link asks to open an item that
    /// is not on screen yet. Cleared once the item page is shown.
    var pendingOpenItemID: UUID?

    func takeRevealCategory() -> ItemCategory? {
        guard let raw = revealCategoryRaw else { return nil }
        revealCategoryRaw = nil
        return ItemCategory(rawValue: raw)
    }

    var hostName: String { role == .deena ? trimmedPartnerName : trimmedMyName }
    var guestName: String { role == .deena ? trimmedMyName : trimmedPartnerName }

    private init() {
        pairID = defaults.string(forKey: pairKey)
        if let raw = defaults.string(forKey: roleKey) {
            role = PairRole(rawValue: raw)
        }
        inviteCode = defaults.string(forKey: codeKey)
        myName = defaults.string(forKey: myNameKey) ?? ""
        partnerName = defaults.string(forKey: partnerNameKey) ?? ""
        partnerPhone = defaults.string(forKey: partnerPhoneKey) ?? ""
        savedPairs = Self.loadSavedPairs(from: defaults, key: savedPairsKey)
        if savedPairs.isEmpty, let id = pairID, let role {
            savedPairs = [
                PairProfile(
                    pairID: id,
                    role: role,
                    inviteCode: inviteCode,
                    myName: myName,
                    partnerName: partnerName,
                    partnerPhone: partnerPhone
                )
            ]
        } else {
            syncActiveFromSavedPairsIfNeeded()
        }
        // Joiner phones must stay on the partner seat — Restore often flipped
        // Deena to primary so her tappable heart was labeled Chris.
        if defaults.bool(forKey: joinedAsGuestKey), role != .deena, pairID != nil {
            becomePartner(swapIdentity: role == .chris || role == nil)
        }
        loadCreatorProfile()
        mirrorActivePairToAppGroup()
    }

    var rememberedPairIDs: [String] {
        defaults.stringArray(forKey: pairHistoryKey) ?? []
    }

    /// Keep current list, clear the active slot so invite/join can add another pair.
    func beginAddPair() {
        snapshotActiveIntoSavedPairs()
        isComposingNewPair = true
        pairID = nil
        role = nil
        inviteCode = nil
        partnerName = ""
        partnerPhone = ""
        statusMessage = ""
        loadCreatorProfile()
        persistLocal()
    }

    func cancelComposePair() {
        guard isComposingNewPair else { return }
        isComposingNewPair = false
        if let next = savedPairs.first {
            apply(profile: next)
        }
        persistLocal()
    }

    var publicInviteCode: String? {
        guard let pairID, !pairID.isEmpty else { return nil }
        // Only a CloudKit-verified code. A locally computed code made a
        // ?view= URL that the web page could not load.
        return PublicPairIdentity.storedInviteCode(for: pairID)
    }

    var publicViewURL: URL? {
        if let creator = publicCreatorURL {
            return creator
        }
        guard let code = publicInviteCode else { return nil }
        return PublicPairIdentity.viewURL(
            code: code,
            namesTitle: PublicPairIdentity.namesTitle(
                myName: trimmedMyName,
                partnerName: trimmedPartnerName
            )
        )
    }

    var publicCreatorURL: URL? {
        CreatorHandle.pageURL(for: creatorHandle)
    }

    var publicCreatorHandleLabel: String {
        let handle = CreatorHandle.normalize(creatorHandle)
        return handle.isEmpty ? "" : "@\(handle)"
    }

    func switchToPair(_ id: String) {
        guard id != pairID else { return }
        guard !PublicPairIdentity.isHiddenPublicPair(id, privatePairID: pairID) else { return }
        guard let profile = savedPairs.first(where: { $0.pairID == id }) else { return }
        snapshotActiveIntoSavedPairs()
        apply(profile: profile)
        // Last-open first for share targeting.
        savedPairs.removeAll { $0.pairID == id }
        savedPairs.insert(profile, at: 0)
        isComposingNewPair = false
        persistLocal()
    }

    func switchToNextPair() {
        guard savedPairs.count > 1, let current = pairID else { return }
        let ids = savedPairs.map(\.pairID)
        guard let idx = ids.firstIndex(of: current) else { return }
        let next = ids[(idx + 1) % ids.count]
        switchToPair(next)
    }

    func unpair() {
        rememberPairID(pairID)
        if let id = pairID {
            savedPairs.removeAll { $0.pairID == id }
        }
        isComposingNewPair = false
        if let next = savedPairs.first {
            apply(profile: next)
        } else {
            pairID = nil
            role = nil
            inviteCode = nil
            statusMessage = ""
        }
        persistLocal()
    }

    func persist() {
        persistLocal()
        if isPaired {
            Task { await CloudSync.shared.uploadPairNames() }
        }
    }

    /// Mark this phone as the joiner / partner seat. Use when Restore left the
    /// partner on primary so the heart next to their name did nothing.
    func becomePartner(swapIdentity: Bool = true) {
        defaults.set(true, forKey: joinedAsGuestKey)
        let wasPrimary = role == .chris || role == nil
        role = .deena
        if swapIdentity, wasPrimary {
            let oldMine = myName
            myName = partnerName
            partnerName = oldMine
            let key = headPairKey()
            PairHeadPhotos.swapMeAndPartner(pairKey: key)
            headPhotoRevision += 1
        }
        statusMessage = "This phone is the partner. Heart next to \(myHeartLabel)."
        persist()
    }

    func becomePrimary(swapIdentity: Bool = true) {
        defaults.set(false, forKey: joinedAsGuestKey)
        let wasGuest = role == .deena
        role = .chris
        if swapIdentity, wasGuest {
            let oldMine = myName
            myName = partnerName
            partnerName = oldMine
            let key = headPairKey()
            PairHeadPhotos.swapMeAndPartner(pairKey: key)
            headPhotoRevision += 1
        }
        statusMessage = "This phone is primary. Heart next to \(myHeartLabel)."
        persist()
    }

    var joinedAsGuest: Bool { defaults.bool(forKey: joinedAsGuestKey) }

    func markJoinedAsGuest(_ value: Bool) {
        defaults.set(value, forKey: joinedAsGuestKey)
    }

    func persistLocal() {
        snapshotActiveIntoSavedPairs()
        rememberPairID(pairID)
        if let id = pairID {
            PairHeadPhotos.promoteDraft(to: id)
        }
        defaults.set(pairID, forKey: pairKey)
        defaults.set(role?.rawValue, forKey: roleKey)
        defaults.set(inviteCode, forKey: codeKey)
        defaults.set(myName, forKey: myNameKey)
        defaults.set(partnerName, forKey: partnerNameKey)
        defaults.set(partnerPhone, forKey: partnerPhoneKey)
        persistCreatorProfile()
        if let data = try? JSONEncoder().encode(savedPairs) {
            defaults.set(data, forKey: savedPairsKey)
        }
        mirrorActivePairToAppGroup()
    }

    private func creatorKey(_ prefix: String) -> String {
        prefix + (pairID ?? "none")
    }

    func loadCreatorProfile() {
        creatorHandle = defaults.string(forKey: creatorKey(creatorHandleKeyPrefix)) ?? ""
        stay22AID = defaults.string(forKey: creatorKey(stay22KeyPrefix)) ?? ""
        amazonTag = defaults.string(forKey: creatorKey(amazonTagKeyPrefix)) ?? ""
    }

    func persistCreatorProfile() {
        defaults.set(CreatorHandle.normalize(creatorHandle), forKey: creatorKey(creatorHandleKeyPrefix))
        defaults.set(stay22AID.trimmingCharacters(in: .whitespacesAndNewlines), forKey: creatorKey(stay22KeyPrefix))
        defaults.set(amazonTag.trimmingCharacters(in: .whitespacesAndNewlines), forKey: creatorKey(amazonTagKeyPrefix))
    }

    func headPairKey(for pairID: String? = nil) -> String {
        PairHeadPhotos.pairKey(for: pairID ?? self.pairID)
    }

    func headImageData(slot: PairHeadPhotos.Slot, pairID: String? = nil) -> Data? {
        _ = headPhotoRevision
        return PairHeadPhotos.load(pairKey: headPairKey(for: pairID), slot: slot)
    }

    func setHeadPhoto(slot: PairHeadPhotos.Slot, data: Data?, pairID: String? = nil) {
        PairHeadPhotos.save(pairKey: headPairKey(for: pairID), slot: slot, data: data)
        headPhotoRevision += 1
    }

    /// Call before createInvite/join when replacing the active CloudKit pair in place
    /// (e.g. “New invite code”), so the old id is not kept as a second pair.
    func discardActivePairSlotBeforeReplace() {
        guard !isComposingNewPair, let id = pairID else { return }
        savedPairs.removeAll { $0.pairID == id }
        rememberPairID(id)
    }

    func markComposeFinished() {
        isComposingNewPair = false
    }

    private func mirrorActivePairToAppGroup() {
        appGroupDefaults?.set(pairID, forKey: activePairAppGroupKey)
        appGroupDefaults?.set(trimmedPartnerPhone, forKey: partnerPhoneAppGroupKey)
        appGroupDefaults?.set(trimmedPartnerName, forKey: "todo42.partnerName")
    }

    private func snapshotActiveIntoSavedPairs() {
        guard let id = pairID, let role else { return }
        let profile = PairProfile(
            pairID: id,
            role: role,
            inviteCode: inviteCode,
            myName: myName,
            partnerName: partnerName,
            partnerPhone: partnerPhone
        )
        if let idx = savedPairs.firstIndex(where: { $0.pairID == id }) {
            savedPairs[idx] = profile
        } else {
            savedPairs.insert(profile, at: 0)
        }
    }

    private func apply(profile: PairProfile) {
        pairID = profile.pairID
        role = profile.role
        inviteCode = profile.inviteCode
        myName = profile.myName
        partnerName = profile.partnerName
        partnerPhone = profile.partnerPhone
        statusMessage = ""
        loadCreatorProfile()
    }

    private func syncActiveFromSavedPairsIfNeeded() {
        guard let id = pairID else { return }
        if let profile = savedPairs.first(where: { $0.pairID == id }) {
            // Keep live fields; ensure list has current names on next persist.
            _ = profile
        } else if let role {
            savedPairs.insert(
                PairProfile(
                    pairID: id,
                    role: role,
                    inviteCode: inviteCode,
                    myName: myName,
                    partnerName: partnerName,
                    partnerPhone: partnerPhone
                ),
                at: 0
            )
        }
    }

    private static func loadSavedPairs(from defaults: UserDefaults, key: String) -> [PairProfile] {
        guard let data = defaults.data(forKey: key),
              let pairs = try? JSONDecoder().decode([PairProfile].self, from: data) else {
            return []
        }
        return pairs
    }

    private func rememberPairID(_ id: String?) {
        guard let id, !id.isEmpty else { return }
        var history = defaults.stringArray(forKey: pairHistoryKey) ?? []
        history.removeAll { $0 == id }
        history.insert(id, at: 0)
        defaults.set(Array(history.prefix(20)), forKey: pairHistoryKey)
    }

    func applyRemoteNames(host: String?, guest: String?) {
        let hostName = host?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let guestName = guest?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Only fill blanks. Blind overwrite let a third joiner rename the couple
        // (Chris saw “paired to Diane” after Diane wrote guestName).
        var changed = false
        if role == .deena {
            if trimmedMyName.isEmpty, !guestName.isEmpty {
                myName = guestName
                changed = true
            }
            if trimmedPartnerName.isEmpty, !hostName.isEmpty {
                partnerName = hostName
                changed = true
            }
        } else {
            if trimmedMyName.isEmpty, !hostName.isEmpty {
                myName = hostName
                changed = true
            }
            if trimmedPartnerName.isEmpty, !guestName.isEmpty {
                partnerName = guestName
                changed = true
            }
        }
        if reconcileSeat(host: hostName, guest: guestName) {
            changed = true
        }
        if changed {
            persistLocal()
        }
    }

    /// Fix inverted names / wrong seat after Restore (Deena’s phone showed
    /// “Chris” on the tappable heart and her own heart did nothing).
    @discardableResult
    func reconcileSeat(host: String, guest: String) -> Bool {
        let me = trimmedMyName
        let partner = trimmedPartnerName
        guard !me.isEmpty else { return false }
        var changed = false

        // This phone has the primary seat but its name is the CloudKit guest —
        // it is the partner device (common after Restore).
        if role == .chris || role == nil,
           !guest.isEmpty,
           me.caseInsensitiveCompare(guest) == .orderedSame {
            role = .deena
            if !host.isEmpty { partnerName = host }
            myName = guest
            changed = true
        }

        // Partner seat but local names are swapped (myName is host).
        if role == .deena,
           !host.isEmpty,
           me.caseInsensitiveCompare(host) == .orderedSame {
            myName = guest.isEmpty ? partner : guest
            partnerName = host
            changed = true
        }

        // Partner seat: partner label should be the host, not ourselves.
        if role == .deena,
           !host.isEmpty,
           (partner.isEmpty
            || partner.caseInsensitiveCompare(me) == .orderedSame
            || (!guest.isEmpty && partner.caseInsensitiveCompare(guest) == .orderedSame
                && me.caseInsensitiveCompare(guest) != .orderedSame)) {
            // If partner name equals guest but I'm not the guest name, leave it;
            // if partner name equals my name, replace with host.
            if partner.caseInsensitiveCompare(me) == .orderedSame || partner.isEmpty {
                partnerName = host
                changed = true
            }
        }

        return changed
    }

    func displayName(forEditor editor: String) -> String {
        if editor == PairRole.chris.rawValue {
            return hostName.isEmpty ? "Partner" : hostName
        }
        if editor == PairRole.deena.rawValue {
            return guestName.isEmpty ? "Partner" : guestName
        }
        return editor.capitalized
    }

    func noteLocalEdit(_ item: TodoItem, kind: String, heartSeat: PairRole? = nil) {
        // Always stamp locally first. Skipping the stamp while a pull runs let
        // catalog cleanup treat a just-added bottom photo as "missing remotely"
        // and delete it before the companion upload landed.
        if item.pairID.isEmpty, let pairID {
            item.pairID = pairID
        }
        if kind == "add" {
            let pair = item.pairID.isEmpty ? pairID : item.pairID
            DeletedItemLedger.allowAgain(pairID: pair, urlString: item.urlString, id: item.id)
        }
        if kind == "heart" {
            pendingHeartSeat = heartSeat
        }
        item.updatedAt = Date()
        item.lastEditor = role?.rawValue ?? ""
        // Uploads are serialized on CloudSync's queue, so this waits for any
        // in-flight pull instead of dropping the edit.
        Task { await CloudSync.shared.upload(item, notifyKind: kind) }
    }

    func noteLocalReorder(moved: TodoItem, others: [TodoItem]) {
        guard !isApplyingRemote else { return }
        let now = Date()
        moved.updatedAt = now
        moved.lastEditor = role?.rawValue ?? ""
        for item in others {
            item.updatedAt = now
            item.lastEditor = role?.rawValue ?? ""
        }
        Task { await CloudSync.shared.uploadReorder(moved: moved, others: others) }
    }
}

@MainActor
final class CloudSync {
    static let shared = CloudSync()
    static let containerID = "iCloud.com.chrisfleck.ToDo42"

    private init() {}

    private var container: CKContainer { CKContainer(identifier: Self.containerID) }
    private var database: CKDatabase { container.publicCloudDatabase }

    private var operationTail: Task<Void, Never> = Task {}
    /// CloudKit saves we already turned into a local banner. Polls re-fetch the
    /// same reorder row every few seconds; without this, one drag (or a stale
    /// `notifyKind`) banners "reordered the list" until the flag is replaced.
    private var noticeLog = PartnerNotice.Log()
    private var noticeLogLoaded = false
    private static let noticeLogKey = "todo42.partnerNotice.v1"
    /// True while a sync body is running. Polling skips when set so Force sync
    /// is not stuck behind an endless queue of 2s refreshes.
    private(set) var isBusySyncing = false
    private var lastSubscribeAt: Date?
    /// Push hints that arrived while a sync was already in flight. Coalesced
    /// polls used to `return` after waiting and drop these — partner then missed
    /// brand-new TDItems until a later lucky query hit.
    private var pendingHintRecordNames: Set<String> = []
    /// Light pull requested while a sync was busy — run once after the queue drains
    /// instead of making pull-to-refresh await the whole pushAll (UI spinner forever).
    private var pendingLightPull = false
    private var syncGeneration = 0

    /// Open-app polls call this when `isBusySyncing` so a partner add that arrived
    /// mid-Force-sync still gets a light pull after the queue drains.
    func notePendingLightPull() {
        pendingLightPull = true
    }

    private func enqueueHints(_ ids: [CKRecord.ID]) {
        for id in ids {
            let name = id.recordName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            pendingHintRecordNames.insert(name)
        }
    }

    private func takePendingHints() -> [CKRecord.ID] {
        let names = pendingHintRecordNames
        pendingHintRecordNames.removeAll()
        return names.map { CKRecord.ID(recordName: $0) }
    }

    private func enqueue(_ work: @escaping () async -> Void) async {
        let previous = operationTail
        let current = Task {
            await previous.value
            await work()
        }
        operationTail = current
        await current.value
    }

    private static func friendlyMessage(_ error: Error) -> String {
        if let sync = error as? SyncError {
            return sync.errorDescription ?? "Couldn't sync the list."
        }
        if let ck = error as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited:
                return "Couldn't reach iCloud. Try again in a moment."
            case .notAuthenticated:
                return "Sign in to iCloud on this iPhone so the lists can sync."
            case .quotaExceeded:
                return "iCloud storage is full on this Apple Account."
            case .permissionFailure:
                return "iCloud blocked a sync write. Both phones must use the same Apple Account iCloud login used to pair."
            case .unknownItem:
                return "That pair was not found in iCloud. Restore with the 6-digit invite code."
            case .serverRecordChanged:
                return "iCloud had a sync conflict. Tap Force sync now."
            case .limitExceeded, .partialFailure:
                return "iCloud rejected part of the sync. Tap Force sync now."
            case .invalidArguments:
                let detail = ck.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if detail.isEmpty || detail.lowercased().contains("invalid arguments") {
                    return "iCloud rejected a field on sync. Update to latest build, then Force sync."
                }
                return "iCloud field error: \(detail)"
            default:
                return "Couldn't sync the list (iCloud \(ck.code.rawValue)). Try Force sync now."
            }
        }
        return "Couldn't sync the list. Try again in a moment."
    }

    /// Keys known to exist on Production `TDItem` / companions. Anything else is
    /// omitted on retry so a schema mismatch cannot block sync.
    private static let productionItemKeys: Set<String> = [
        "itemID", "pairID", "title", "urlString", "notes", "categoryRaw",
        "chrisHearted", "deenaHearted", "isDone", "sortOrder",
        "createdAt", "updatedAt", "lastEditor", "notifyKind", "image",
        "bookingURL", "bookingLabel",
    ]

    private static let productionPairKeys: Set<String> = [
        "itemIDs", "hostName", "guestName", "createdAt",
    ]

    private static let productionHandleKeys: Set<String> = [
        "handle", "publicPairID", "publicInviteCode", "displayName",
        "avatarAsset", "stay22AID", "amazonTag",
    ]

    private static func allowedKeys(for recordType: String) -> Set<String> {
        switch recordType {
        case "TDPair": return productionPairKeys
        case "TDCreatorHandle": return productionHandleKeys
        default: return productionItemKeys
        }
    }

    private func saveOverwriting(_ record: CKRecord) async throws {
        // changedKeys avoids re-sending unknown server fields. On rejection,
        // rebuild a slim record with only Production-safe keys and retry.
        do {
            try await performSaveOverwriting(record, policy: .changedKeys)
            return
        } catch let error as CKError where error.code == .invalidArguments || error.code == .partialFailure {
            let allowed = Self.allowedKeys(for: record.recordType)
            let slim = (try? Self.systemFieldCopy(of: record))
                ?? CKRecord(recordType: record.recordType, recordID: record.recordID)
            for key in allowed {
                if let value = record[key] {
                    slim[key] = value
                }
            }
            do {
                try await performSaveOverwriting(slim, policy: .changedKeys)
                return
            } catch let retry as CKError where retry.code == .invalidArguments || retry.code == .partialFailure {
                // Last resort for items: drop the image asset (sometimes rejected).
                if record.recordType == "TDItem" {
                    let core = (try? Self.systemFieldCopy(of: record))
                        ?? CKRecord(recordType: record.recordType, recordID: record.recordID)
                    for key in Self.productionItemKeys where key != "image" {
                        if let value = record[key] {
                            core[key] = value
                        }
                    }
                    try await performSaveOverwriting(core, policy: .changedKeys)
                    return
                }
                throw retry
            }
        }
    }

    private func performSaveOverwriting(_ record: CKRecord, policy: CKModifyRecordsOperation.RecordSavePolicy) async throws {
        let outcome = try await database.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: policy
        )
        if let result = outcome.saveResults[record.recordID] {
            switch result {
            case .success:
                break
            case .failure(let error):
                throw error
            }
        }
    }

    /// Preserve CloudKit change tags so a slim retry does not 409.
    private static func systemFieldCopy(of record: CKRecord) throws -> CKRecord {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        unarchiver.requiresSecureCoding = true
        guard let copy = CKRecord(coder: unarchiver) else {
            throw SyncError.message("Couldn't prepare iCloud retry record.")
        }
        return copy
    }

    func createInvite() async throws -> String {
        try await ensureiCloud()
        let pairID = UUID().uuidString
        let code = String((0..<6).map { _ in "0123456789".randomElement()! })

        let codeRecord = CKRecord(recordType: "TDPairCode", recordID: CKRecord.ID(recordName: "code-\(code)"))
        codeRecord["pairID"] = pairID
        codeRecord["createdAt"] = Date()

        let pairRecord = CKRecord(recordType: "TDPair", recordID: CKRecord.ID(recordName: "pair-\(pairID)"))
        pairRecord["itemIDs"] = ""
        pairRecord["createdAt"] = Date()
        pairRecord["hostName"] = PairSession.shared.trimmedMyName
        pairRecord["guestName"] = PairSession.shared.trimmedPartnerName

        _ = try await database.modifyRecords(saving: [codeRecord, pairRecord], deleting: [], savePolicy: .allKeys)

        let session = PairSession.shared
        if !session.isComposingNewPair {
            session.discardActivePairSlotBeforeReplace()
        }
        session.pairID = pairID
        session.role = .chris
        session.inviteCode = code
        session.markJoinedAsGuest(false)
        session.markComposeFinished()
        session.persistLocal()
        try await subscribe()
        try await requestNotifications()
        await uploadCategoryTitles()
        return code
    }

    /// New 6-digit code for the **same** shared list (re-invite). Does not create
    /// a second CloudKit pair or copy items.
    func rotateInviteCode() async throws -> String {
        try await ensureiCloud()
        guard let pairID = PairSession.shared.pairID, !pairID.isEmpty else {
            throw SyncError.message("Pair first, then you can send a new code.")
        }
        let code = String((0..<6).map { _ in "0123456789".randomElement()! })
        let codeRecord = CKRecord(recordType: "TDPairCode", recordID: CKRecord.ID(recordName: "code-\(code)"))
        codeRecord["pairID"] = pairID
        codeRecord["createdAt"] = Date()
        _ = try await database.modifyRecords(saving: [codeRecord], deleting: [], savePolicy: .allKeys)
        if let old = PairSession.shared.inviteCode, old != code {
            try? await database.deleteRecord(withID: CKRecord.ID(recordName: "code-\(old)"))
        }
        PairSession.shared.inviteCode = code
        PairSession.shared.persistLocal()
        return code
    }

    func join(code: String) async throws {
        try await ensureiCloud()
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 6 else { throw SyncError.message("Enter the 6-digit code.") }
        let record: CKRecord
        do {
            record = try await database.record(for: CKRecord.ID(recordName: "code-\(trimmed)"))
        } catch {
            if let ck = error as? CKError, ck.code == .unknownItem {
                throw SyncError.message("That code was not found. The person who sent the invite must tap “New invite code”, then send the new 6-digit code.")
            }
            throw SyncError.message(Self.friendlyMessage(error))
        }
        guard let pairID = record["pairID"] as? String, !pairID.isEmpty else {
            throw SyncError.message("That code was not found.")
        }
        let session = PairSession.shared
        if !session.isComposingNewPair {
            session.discardActivePairSlotBeforeReplace()
        }
        let pair = try await database.record(for: CKRecord.ID(recordName: "pair-\(pairID)"))
        let host = (pair["hostName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let guest = (pair["guestName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard RemoteItemApply.canJoinExistingPair(
            myName: session.trimmedMyName,
            hostName: host,
            guestName: guest
        ) else {
            throw SyncError.message(
                "This list already has two people. For a separate list, your partner must tap Add a pair and send a new code — not the code from their other pair."
            )
        }
        session.pairID = pairID
        session.role = .deena
        session.inviteCode = trimmed
        session.markJoinedAsGuest(true)
        session.markComposeFinished()
        if !host.isEmpty {
            session.partnerName = host
        }
        CategoryNames.shared.applyRemoteJSON(pair[CategoryNames.cloudField] as? String)
        // Only claim the open guest seat (or refresh the same guest re-joining).
        // Never replace an existing guest name with a third person.
        if guest.isEmpty || guest.caseInsensitiveCompare(session.trimmedMyName) == .orderedSame {
            pair["guestName"] = session.trimmedMyName
        }
        if session.trimmedPartnerName.isEmpty == false, host.isEmpty {
            pair["hostName"] = session.trimmedPartnerName
        }
        try await saveOverwriting(pair)
        session.persistLocal()
        try await subscribe()
        try await requestNotifications()
    }

    func uploadPairNames() async {
        guard PairSession.shared.isPaired, let pairID = PairSession.shared.pairID else { return }
        await enqueue {
            do {
                let record = try await self.database.record(for: CKRecord.ID(recordName: "pair-\(pairID)"))
                record["hostName"] = PairSession.shared.hostName
                record["guestName"] = PairSession.shared.guestName
                try await self.saveOverwriting(record)
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
            if PublicPairIdentity.hasBootstrappedPublicPair(for: pairID) {
                await self.copyPublicPairNames(toPairID: PublicPairIdentity.pairID(for: pairID))
            }
        }
    }

    func uploadCategoryTitles() async {
        guard PairSession.shared.isPaired, let pairID = PairSession.shared.pairID else { return }
        let json = CategoryNames.shared.payloadJSON()
        guard !json.isEmpty else { return }
        await enqueue {
            do {
                let record = try await self.database.record(for: CKRecord.ID(recordName: "pair-\(pairID)"))
                record[CategoryNames.cloudField] = json
                try await self.saveOverwriting(record)
            } catch {
                // Production schema may not have this field yet. Names still stay on the phone.
            }
            if PublicPairIdentity.hasBootstrappedPublicPair(for: pairID) {
                await self.copyCategoryTitles(toPairID: PublicPairIdentity.pairID(for: pairID))
            }
        }
    }

    func sync(
        modelContext: ModelContext,
        allowCreate: Bool = false,
        hintRecordIDs: [CKRecord.ID] = [],
        coalesce: Bool = true,
        preferCatalogFetch: Bool = false,
        hintFollowUpsRemaining: Int = 1,
        /// When false (pull-to-refresh / poll), skip `pushAll` so the UI is not
        /// stuck uploading every item’s photos. Force sync / restore keep true.
        catchupPush: Bool = true
    ) async {
        guard PairSession.shared.isPaired else { return }
        // Always bank push hints first so a coalesced wait cannot lose them.
        enqueueHints(hintRecordIDs)
        // Background polls coalesce onto the in-flight sync instead of queueing
        // forever (which froze Force sync / Restore on Build 165).
        if coalesce, isBusySyncing {
            if !catchupPush {
                // Light refresh must NOT await the in-flight pushAll — that left
                // both phones spinning on pull-to-refresh (Build 205).
                pendingLightPull = true
                return
            }
            await operationTail.value
            if !pendingHintRecordNames.isEmpty {
                await sync(
                    modelContext: modelContext,
                    allowCreate: false,
                    coalesce: false,
                    preferCatalogFetch: preferCatalogFetch,
                    hintFollowUpsRemaining: 1,
                    catchupPush: catchupPush
                )
            }
            return
        }
        // Force sync already pulls + repairs. Drop a queued light poll so the
        // spinner is not held for a second full pass after a long photo upload.
        if preferCatalogFetch {
            pendingLightPull = false
        }
        let generation = syncGeneration + 1
        syncGeneration = generation
        await enqueue {
            self.isBusySyncing = true
            defer {
                if self.syncGeneration == generation {
                    self.isBusySyncing = false
                }
            }
            do {
                try await self.ensureiCloud()
                // Refresh push subscriptions every Force sync / first sync so
                // v6 partner-only alerts replace older “notify both phones” subs.
                // Skip on light pull — subscribe alone can burn ~10s and freeze refresh.
                let shouldRefreshSubs = preferCatalogFetch
                    || (
                        catchupPush
                            && self.lastSubscribeAt.map { Date().timeIntervalSince($0) > 600 } ?? true
                    )
                if shouldRefreshSubs {
                    if preferCatalogFetch {
                        PairSession.shared.statusMessage = "Syncing with iCloud… (notifications)"
                    }
                    _ = try? await self.withTimeout(seconds: 8) {
                        try await self.subscribe()
                    }
                    try? await self.requestNotifications()
                    self.lastSubscribeAt = Date()
                }
                ItemStore.migrateUnscopedItems(in: modelContext, to: PairSession.shared.pairID)
                self.dropLedgerMatches(in: modelContext, pairID: PairSession.shared.pairID)
                ItemStore.purgeBlankTitleGhosts(in: modelContext)
                ItemStore.deduplicate(in: modelContext)
                ItemStore.deduplicateContentTwins(in: modelContext)
                // Strict pair scope for uploads — never push another list's rows
                // (or unscoped leftovers) into this pair's CloudKit catalog.
                let pairItems = ItemStore.items(
                    forPair: PairSession.shared.pairID,
                    in: modelContext,
                    includeUnscoped: false
                )
                // Drain hints inside the sync body so anything banked mid-flight
                // is included in this pull's strongly-consistent named fetch.
                let hints = self.takePendingHints()
                if allowCreate {
                    try await self.pushAll(pairItems, allowCreate: true)
                    // Restore may create rows that were never catalogued — list them once.
                    try? await self.registerItemIDs(pairItems.map(\.id.uuidString))
                    try await self.pull(
                        modelContext: modelContext,
                        hintRecordIDs: hints,
                        preferCatalogFetch: preferCatalogFetch
                    )
                } else {
                    if preferCatalogFetch {
                        self.lastRelistedCount = 0
                        PairSession.shared.statusMessage = "Syncing with iCloud… (downloading)"
                    }
                    try await self.pull(
                        modelContext: modelContext,
                        hintRecordIDs: hints,
                        preferCatalogFetch: preferCatalogFetch
                    )
                    let afterPull = ItemStore.items(
                        forPair: PairSession.shared.pairID,
                        in: modelContext,
                        includeUnscoped: false
                    )
                    if catchupPush {
                        if preferCatalogFetch {
                            PairSession.shared.statusMessage = "Syncing with iCloud… (uploading)"
                        }
                        try await self.pushAll(afterPull, allowCreate: false)
                    }
                    // Re-try brand-new locals that never got an iCloud row (failed first
                    // upload). Does not recreate old partner zombies — only recent
                    // items we authored, and never over a delete tombstone.
                    try await self.pushMissingLocals(afterPull)
                    if preferCatalogFetch {
                        await self.relistMissingFromCatalog(afterPull)
                    }
                }
                // Clear a prior failure banner once sync completes. Keep
                // success/diagnostic lines from upload / Force sync.
                let msg = PairSession.shared.statusMessage
                let keep = msg.hasPrefix("Saved")
                    || msg.hasPrefix("Pair …")
                    || msg.hasPrefix("Done")
                    || msg.hasPrefix("Restored")
                    || msg.hasPrefix("Syncing")
                if !keep {
                    PairSession.shared.statusMessage = ""
                }
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
        // At most one follow-up for hints that landed mid-sync — chaining every
        // push during a long pull froze pull-to-refresh on Build 204.
        if !pendingHintRecordNames.isEmpty, hintFollowUpsRemaining > 0 {
            await sync(
                modelContext: modelContext,
                allowCreate: false,
                coalesce: false,
                preferCatalogFetch: preferCatalogFetch,
                hintFollowUpsRemaining: hintFollowUpsRemaining - 1,
                catchupPush: catchupPush
            )
        } else if pendingLightPull, !preferCatalogFetch {
            pendingLightPull = false
            await sync(
                modelContext: modelContext,
                allowCreate: false,
                coalesce: false,
                preferCatalogFetch: false,
                hintFollowUpsRemaining: 0,
                catchupPush: false
            )
        } else if preferCatalogFetch {
            pendingLightPull = false
        }
    }

    func upload(_ item: TodoItem, notifyKind: String) async {
        guard PairSession.shared.isPaired else { return }
        await enqueue {
            do {
                if notifyKind == "heart" {
                    try await self.saveHeart(item)
                    if item.isPublic {
                        await self.mirrorPublicHearts(item)
                    }
                    PairSession.shared.statusMessage = ""
                    return
                }
                // Save text → register catalog → then photos (inside saveItem).
                // Registering before any save left orphan catalog ids when
                // Production rejected the row. Waiting until after photos left a
                // long window where the partner had no catalog id and often missed
                // the add entirely (push hints + query lag are unreliable).
                try await self.saveItem(item, notifyKind: notifyKind)
                let itemID = item.id.uuidString
                // saveItem already registers on "add" right after the text row.
                // Repeat here so edit/heart-adjacent paths and any early-register
                // failure still get a catalog write + background retry.
                do {
                    try await self.registerItemIDs([itemID], retries: 5)
                    PairSession.shared.statusMessage = ""
                } catch {
                    PairSession.shared.statusMessage = notifyKind == "add"
                        ? "Saved item; catalog retry needed — tap Force sync."
                        : Self.friendlyMessage(error)
                    if notifyKind == "add" {
                        Task { await self.retryCatalogRegister(itemID) }
                    }
                }
                await self.syncPublicMirror(for: item, heartsOnly: false)
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
    }

    /// Background retries for `registerItemIDs` after a successful TDItem save.
    private func retryCatalogRegister(_ itemID: String) async {
        let delays: [UInt64] = [
            2_000_000_000,
            5_000_000_000,
            15_000_000_000,
        ]
        for delay in delays {
            try? await Task.sleep(nanoseconds: delay)
            do {
                try await registerItemIDs([itemID], retries: 5)
                if PairSession.shared.statusMessage.hasPrefix("Saved item; catalog") {
                    PairSession.shared.statusMessage = ""
                }
                return
            } catch {
                continue
            }
        }
    }

    /// Writes only this phone's heart flag + notify metadata.
    private func saveHeart(_ item: TodoItem) async throws {
        let pairID: String
        if !item.pairID.isEmpty {
            pairID = item.pairID
        } else if let active = PairSession.shared.pairID {
            pairID = active
            item.pairID = active
        } else {
            throw SyncError.message("Pair first, then heart items.")
        }
        if let active = PairSession.shared.pairID, pairID != active {
            // Retag onto the open list so partner hearts still land after a
            // messy multi-pair restore (silent return made hearts feel dead).
            item.pairID = active
        }
        let effectivePair = PairSession.shared.pairID ?? pairID
        let recordID = CKRecord.ID(recordName: "item-\(item.id.uuidString)")
        if DeletedItemLedger.contains(pairID: effectivePair, id: item.id.uuidString) {
            return
        }
        let record: CKRecord
        if let existing = try? await database.record(for: recordID) {
            if RemoteItemApply.shouldSkipSaveOverTombstone(existingNotifyKind: existing["notifyKind"] as? String) {
                return
            }
            let remotePair = (existing["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !remotePair.isEmpty, remotePair != effectivePair {
                throw SyncError.message("That item belongs to another list. Open the matching pair, then heart.")
            }
            record = existing
        } else {
            record = CKRecord(recordType: "TDItem", recordID: recordID)
            record["itemID"] = item.id.uuidString
            record["pairID"] = effectivePair
            record["title"] = item.title
            record["urlString"] = item.urlString ?? ""
            record["notes"] = item.notes
            record["categoryRaw"] = item.categoryRaw
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
            record["isDone"] = item.isDone ? 1 : 0
            record["sortOrder"] = item.sortOrder
            record["createdAt"] = item.createdAt
        }
        record["pairID"] = effectivePair
        // Write the seat the user tapped. Falls back to this phone's role.
        // Writing only one flag avoids wiping the partner's heart when local
        // state is stale; writing by tap (not role) lets a wrong-seat phone
        // sync the heart next to their headshot.
        let seat = PairSession.shared.pendingHeartSeat ?? PairSession.shared.role
        PairSession.shared.pendingHeartSeat = nil
        switch seat {
        case .chris:
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
        case .deena:
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
        case nil:
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
        }
        record["updatedAt"] = item.updatedAt ?? Date()
        record["lastEditor"] = item.lastEditor
        record["notifyKind"] = "heart"
        try await saveOverwriting(record)
        try? await registerItemIDs([item.id.uuidString], retries: 3)
    }

    /// Short report so both phones can confirm they share the same CloudKit pair.
    /// Avoids unbounded CloudKit queries — those hung Force sync on “Syncing…”.
    func syncDiagnostics() async -> String {
        guard let pairID = PairSession.shared.pairID else {
            return "Not paired — Restore with the 6-digit code first."
        }
        let role = PairSession.shared.role?.seatLabel ?? "?"
        let code = PairSession.shared.inviteCode ?? "no-code"
        let short = String(pairID.suffix(8))
        do {
            try await ensureiCloud()
            let pair = try await withTimeout(seconds: 12) {
                try await self.database.record(for: CKRecord.ID(recordName: "pair-\(pairID)"))
            }
            let live = CloudKitValues.liveItemIDs(in: pair["itemIDs"] as? String)
            let sample = Array(live.suffix(5))
            let fetched = await fetchNamedRecords(sample.map { "item-\($0)" })
            let queryMode = lastPairQuerySucceeded ? "query ok" : (lastUsedCatalogFetch ? "catalog fetch" : "query fallback")
            var line = "Pair …\(short) · \(role) · code \(code) · catalog \(live.count) · fetch \(fetched.records.count)/\(sample.count) · \(queryMode)"
            if lastPullCatalogCount > 0 {
                line += " · pulled \(lastPullFetchedCount)/\(lastPullCatalogCount)"
            }
            if lastPrunedGhostCount > 0 {
                line += "\nCleared \(lastPrunedGhostCount) ghost catalog ids (no iCloud row)."
            }
            if lastRelistedCount > 0 {
                line += "\nPut \(lastRelistedCount) missing items back on the shared list. Force sync on the other phone."
            }
            if !sample.isEmpty, fetched.records.count < sample.count {
                line += "\nSome catalog ids have no item row — partner should Force sync to re-upload."
            } else if lastPullCatalogCount > 0, lastPullFetchedCount + 5 < lastPullCatalogCount {
                line += "\nPartial catalog download — Force sync again on both phones."
            }
            return line
        } catch {
            return "Pair …\(short) · \(role) · code \(code) · \(Self.friendlyMessage(error))"
        }
    }

    func uploadReorder(moved: TodoItem, others: [TodoItem]) async {
        guard PairSession.shared.isPaired else { return }
        await enqueue {
            do {
                // Upload the full category order. Only the moved row uses
                // notifyKind=reorder so the partner gets one banner, not one
                // per sibling.
                for item in others {
                    try await self.saveItem(item, notifyKind: "")
                }
                try await self.saveItem(moved, notifyKind: "reorder")
                try? await self.registerItemIDs(([moved] + others).map(\.id.uuidString))
                PairSession.shared.statusMessage = ""
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
    }

    func restoreFromCloud(modelContext: ModelContext, oldCode: String = "") async {
        await enqueue {
            do {
                try await self.ensureiCloud()
                let result = await self.fetchRecoverableItemRecords(oldCode: oldCode)
                let records = result.records
                let session = PairSession.shared
                session.isApplyingRemote = true
                defer { session.isApplyingRemote = false }

                // Re-attach pairing from the invite code so the list stays in sync
                // (restore alone used to leave the phone unpaired).
                let trimmedCode = oldCode.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedCode.count == 6, let reattached = await self.reattachPair(fromInviteCode: trimmedCode) {
                    _ = reattached
                }

                var localByID = ItemStore.keyedByID(ItemStore.allItems(in: modelContext))
                let itemRecords = records.filter { self.recordKind($0) == .listItem }
                let extraRecords = records.filter { self.recordKind($0) == .extraPhoto }
                for record in itemRecords {
                    guard RemoteItemApply.extraSlot(recordName: record.recordID.recordName) == nil else { continue }
                    guard let itemID = record["itemID"] as? String, let uuid = UUID(uuidString: itemID) else { continue }
                    let recordPairID = (record["pairID"] as? String) ?? ""
                    if RemoteItemApply.isTombstone(notifyKind: record["notifyKind"] as? String) {
                        if let local = localByID[itemID] {
                            modelContext.delete(local)
                            localByID.removeValue(forKey: itemID)
                        }
                        continue
                    }
                    if let local = localByID[itemID] {
                        if local.pairID.isEmpty, !recordPairID.isEmpty {
                            local.pairID = recordPairID
                        }
                        self.apply(record, to: local)
                        continue
                    }
                    let title = RemoteItemApply.resolvedTitle(localTitle: "", remoteTitle: record["title"] as? String)
                    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    let resolvedPair = recordPairID.isEmpty ? (session.pairID ?? "") : recordPairID
                    let item = TodoItem(
                        title: title,
                        category: ItemCategory.parse(record["categoryRaw"] as? String ?? "places").first ?? .places,
                        urlString: record["urlString"] as? String,
                        notes: record["notes"] as? String ?? "",
                        sortOrder: CloudKitValues.intValue(record["sortOrder"]) ?? 0,
                        pairID: resolvedPair
                    )
                    item.id = uuid
                    self.apply(record, to: item)
                    modelContext.insert(item)
                    localByID[itemID] = item
                }
                for record in extraRecords {
                    guard let itemID = RemoteItemApply.extraItemID(
                        recordName: record.recordID.recordName,
                        itemID: record["itemID"] as? String
                    ) else { continue }
                    if let local = localByID[itemID] {
                        self.applyExtraPhoto(record, to: local)
                    }
                }
                try? modelContext.save()
                if session.isPaired {
                    ItemStore.migrateUnscopedItems(in: modelContext, to: session.pairID)
                    let pairItems = ItemStore.items(forPair: session.pairID, in: modelContext)
                    try await self.pushAll(pairItems, allowCreate: true)
                }
                let total = ItemStore.items(forPair: session.pairID, in: modelContext).count
                if records.isEmpty {
                    session.statusMessage = result.emptyMessage
                } else if session.isPaired {
                    session.statusMessage = "Restored \(total) item\(total == 1 ? "" : "s") and reconnected the pair."
                } else {
                    session.statusMessage = "Restored \(total) item\(total == 1 ? "" : "s"). Enter the 6-digit code under Join so sync stays on."
                }
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
    }

    /// Puts this phone back on the pair that owned `code` (host if names match, else guest).
    private func reattachPair(fromInviteCode code: String) async -> String? {
        guard let codeRecord = try? await database.record(for: CKRecord.ID(recordName: "code-\(code)")),
              let pairID = codeRecord["pairID"] as? String,
              !pairID.isEmpty
        else { return nil }

        let session = PairSession.shared
        // Remember role before discardActivePairSlotBeforeReplace drops the slot.
        // Defaulting both phones to .chris after Restore broke partner push filters.
        let priorRole: PairRole? = {
            if let saved = session.savedPairs.first(where: { $0.pairID == pairID })?.role {
                return saved
            }
            if session.pairID == pairID { return session.role }
            if session.inviteCode == code { return session.role }
            return nil
        }()

        if !session.isComposingNewPair {
            session.discardActivePairSlotBeforeReplace()
        }
        session.pairID = pairID
        session.inviteCode = code

        // Default Restore to partner. Empty-name Restore used to assume primary
        // and fill "Your name" with the host (Deena’s phone became “Chris”).
        var role: PairRole = priorRole ?? .deena
        if let pair = try? await database.record(for: CKRecord.ID(recordName: "pair-\(pairID)")) {
            let host = (pair["hostName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let guest = (pair["guestName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let me = session.trimmedMyName
            let partner = session.trimmedPartnerName
            if priorRole == nil {
                if session.joinedAsGuest {
                    role = .deena
                } else if !me.isEmpty, me.caseInsensitiveCompare(host) == .orderedSame,
                          guest.isEmpty || me.caseInsensitiveCompare(guest) != .orderedSame {
                    // Only claim primary when this phone already knows it is the host.
                    role = .chris
                } else if !me.isEmpty, me.caseInsensitiveCompare(guest) == .orderedSame {
                    role = .deena
                } else if !partner.isEmpty, partner.caseInsensitiveCompare(host) == .orderedSame {
                    role = .deena
                } else if !partner.isEmpty, partner.caseInsensitiveCompare(guest) == .orderedSame,
                          !me.isEmpty, me.caseInsensitiveCompare(host) == .orderedSame {
                    role = .chris
                } else {
                    role = .deena
                }
            }
            if role == .chris {
                if session.trimmedMyName.isEmpty, !host.isEmpty { session.myName = host }
                if session.trimmedPartnerName.isEmpty, !guest.isEmpty { session.partnerName = guest }
                session.markJoinedAsGuest(false)
            } else {
                if session.trimmedMyName.isEmpty, !guest.isEmpty { session.myName = guest }
                if session.trimmedPartnerName.isEmpty, !host.isEmpty { session.partnerName = host }
                // If Restore left us as partner but names still say host/guest swapped
                // (myName == Chris, partner == Deena), flip labels to match the seat.
                if !host.isEmpty, session.trimmedMyName.caseInsensitiveCompare(host) == .orderedSame {
                    session.myName = guest.isEmpty ? session.partnerName : guest
                    session.partnerName = host
                }
                session.markJoinedAsGuest(true)
            }
            CategoryNames.shared.applyRemoteJSON(pair[CategoryNames.cloudField] as? String)
        }
        session.role = role
        session.markComposeFinished()
        session.persistLocal()
        try? await subscribe()
        try? await requestNotifications()
        return pairID
    }

    func deleteRemote(_ id: UUID) async {
        guard PairSession.shared.isPaired else { return }
        await enqueue {
            // Two co-writable signals, saved separately. `deletedIDs` is a newer
            // field and Production CloudKit can reject it. The `x:` mark lives
            // in `itemIDs`, which already exists, so a partner on this build
            // still sees the delete when that field save fails. The row
            // tombstone works only for the record's creator.
            try? await self.addDeletedIDs([id.uuidString])
            try? await self.markCatalogDeleted([id.uuidString])
            _ = await self.tombstoneRemote(id)
            await self.removePublicClone(originalID: id)
            PairSession.shared.statusMessage = ""
        }
    }

    private func addDeletedIDs(_ ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try await mutatePairRecord { record in
            let merged = CloudKitValues.mergedDeletedIDs(record["deletedIDs"] as? String, adding: ids)
            guard merged != (record["deletedIDs"] as? String ?? "") else { return false }
            record["deletedIDs"] = merged
            return true
        }
    }

    private func tombstoneRemote(_ id: UUID) async -> Bool {
        let recordID = CKRecord.ID(recordName: "item-\(id.uuidString)")
        let record: CKRecord
        if let existing = try? await database.record(for: recordID) {
            if RemoteItemApply.isTombstone(notifyKind: existing["notifyKind"] as? String) {
                return true
            }
            record = existing
        } else {
            // Item never made it to iCloud (or was hard-deleted by an older build).
            // Still write a tombstone so the partner’s catch-up push cannot recreate it.
            record = CKRecord(recordType: "TDItem", recordID: recordID)
            record["itemID"] = id.uuidString
            record["pairID"] = PairSession.shared.pairID ?? ""
            record["title"] = ""
            record["chrisHearted"] = 0
            record["deenaHearted"] = 0
            record["isDone"] = 0
            record["sortOrder"] = 0
            record["createdAt"] = Date()
        }
        record["notifyKind"] = "delete"
        // Do not write notifyText — Production CloudKit may not have that field
        // (invalidArguments was failing Force sync on both phones).
        record["lastEditor"] = PairSession.shared.role?.rawValue ?? ""
        record["updatedAt"] = Date()
        do {
            try await saveOverwriting(record)
            for slot in 1...ItemPhotos.maxExtraSlots {
                try? await database.deleteRecord(
                    withID: CKRecord.ID(recordName: ItemPhotos.recordName(slot: slot, itemID: id))
                )
            }
            return true
        } catch {
            return false
        }
    }

    func handleRemoteNotification(
        modelContext: ModelContext,
        userInfo: [AnyHashable: Any]? = nil
    ) async {
        var hintIDs: [CKRecord.ID] = []
        if let userInfo,
           let note = CKQueryNotification(fromRemoteNotificationDictionary: userInfo),
           let recordID = note.recordID {
            hintIDs.append(recordID)
        }
        // Push wakes should pull fast — never run a full catch-up pushAll here.
        await sync(
            modelContext: modelContext,
            hintRecordIDs: hintIDs,
            catchupPush: false
        )
    }

    func inviteText(code: String) -> String {
        """
        Join \(PairSession.shared.trimmedMyName.isEmpty ? "me" : PairSession.shared.trimmedMyName) on Save4Two.

        1. Install Save4Two from the App Store:
        https://apps.apple.com/us/app/save4two/id6806054108
        2. Open the app and tap the red heart with a plus.
        3. Choose “I have a code” and enter: \(code)

        Stay signed in to iCloud on your iPhone so our lists can sync.
        """
    }

    private func pull(
        modelContext: ModelContext,
        hintRecordIDs: [CKRecord.ID] = [],
        preferCatalogFetch: Bool = false
    ) async throws {
        guard let pairID = PairSession.shared.pairID else { return }
        let pair: CKRecord
        do {
            pair = try await database.record(for: CKRecord.ID(recordName: "pair-\(pairID)"))
        } catch let error as CKError where error.code == .unknownItem {
            throw SyncError.message(
                "That pair was not found in iCloud. Restore with the 6-digit invite code."
            )
        }
        PairSession.shared.applyRemoteNames(
            host: pair["hostName"] as? String,
            guest: pair["guestName"] as? String
        )
        CategoryNames.shared.applyRemoteJSON(pair[CategoryNames.cloudField] as? String)
        let catalogRaw = pair["itemIDs"] as? String ?? ""
        let listedIDs = CloudKitValues.liveItemIDs(in: catalogRaw)
        let catalogIDs = Set(listedIDs)
        // Anything here must never be shown, inserted, or healed. The pair
        // record's deletedIDs field, the `x:` marks inside itemIDs, and this
        // phone's own delete ledger are all authoritative.
        var deletedIDs = Set(
            (pair["deletedIDs"] as? String ?? "")
                .split(separator: ",")
                .map(String.init)
                .filter { !$0.isEmpty }
        )
        deletedIDs.formUnion(CloudKitValues.deletedIDs(in: catalogRaw))
        deletedIDs.formUnion(DeletedItemLedger.ids(pairID: pairID))
        let fetched = await fetchRemoteItemRecords(
            pairID: pairID,
            listedIDs: listedIDs,
            hintRecordIDs: hintRecordIDs,
            preferCatalogFetch: preferCatalogFetch
        )
        let remote = fetched.records.filter { recordKind($0) == .listItem }
        let extraRecords = fetched.records.filter { recordKind($0) == .extraPhoto }
        let hintNames = Set(hintRecordIDs.map(\.recordName))
        // When the pair catalog is known and non-empty, CloudKit rows that are
        // NOT listed are usually orphans from older hard-deletes — but a brand-
        // new add can also miss the catalog for a moment (registerItemIDs races
        // or fails). Authoritative deletes are already filtered via deletedIDs /
        // x: marks / the local ledger above; recent live rows are accepted below.
        let catalogReady = fetched.catalogComplete && !listedIDs.isEmpty

        let session = PairSession.shared
        session.isApplyingRemote = true
        defer { session.isApplyingRemote = false }

        var localByID = ItemStore.keyedByID(ItemStore.allItems(in: modelContext))
        var idsToHeal: [String] = []
        var idsToStrip: [String] = []
        for record in remote {
            // Companion photo rows must never become home-list tiles.
            if RemoteItemApply.extraSlot(recordName: record.recordID.recordName) != nil {
                continue
            }
            // Public-list clones live on a hidden pair. Never merge them into
            // the private list — that duplicated "tiny home" rows and undid hearts.
            let remotePair = (record["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !remotePair.isEmpty, remotePair != pairID { continue }
            if PublicPairIdentity.isHiddenPublicPair(remotePair, privatePairID: pairID) { continue }
            guard let itemID = record["itemID"] as? String, let uuid = UUID(uuidString: itemID) else { continue }
            // Authoritatively deleted on the shared pair record — never revive it,
            // regardless of who owns the (creator-only) item row.
            if deletedIDs.contains(itemID) {
                if let local = localByID[itemID], local.pairID.isEmpty || local.pairID == pairID {
                    modelContext.delete(local)
                    localByID.removeValue(forKey: itemID)
                    notifyRemoved(record)
                }
                if catalogIDs.contains(itemID) { idsToStrip.append(itemID) }
                continue
            }
            let notifyKind = record["notifyKind"] as? String
            let remoteCreated = record["createdAt"] as? Date
                ?? record["updatedAt"] as? Date
                ?? .distantPast
            // Partner deliberately re-added a link we once deleted. Clear the URL
            // ledger for this new UUID so the add sticks; the old id stays blocked.
            if DeletedItemLedger.containsURL(pairID: pairID, urlString: record["urlString"] as? String) {
                if RemoteItemApply.isProvisionalCatalogAdd(
                    notifyKind: notifyKind,
                    createdAt: remoteCreated
                ) {
                    DeletedItemLedger.allowAgain(
                        pairID: pairID,
                        urlString: record["urlString"] as? String,
                        id: uuid
                    )
                } else {
                    DeletedItemLedger.record(pairID: pairID, id: uuid, urlString: record["urlString"] as? String)
                    if let local = localByID[itemID], local.pairID.isEmpty || local.pairID == pairID {
                        modelContext.delete(local)
                        localByID.removeValue(forKey: itemID)
                    }
                    idsToStrip.append(itemID)
                    continue
                }
            }
            if RemoteItemApply.isTombstone(notifyKind: notifyKind) {
                if let local = localByID[itemID], local.pairID.isEmpty || local.pairID == pairID {
                    modelContext.delete(local)
                    localByID.removeValue(forKey: itemID)
                    notifyRemoved(record)
                }
                continue
            }
            if catalogReady, !catalogIDs.contains(itemID) {
                // Off the shared catalog. Deletes are already handled above via
                // deletedIDs / x: marks / ledger / tombstones. A live row here is
                // almost always a brand-new add whose registerItemIDs has not
                // landed yet. Accept:
                //   • push-hinted rows
                //   • rows last-edited by the partner (even if roles were wrong)
                //   • recent / notifyKind=="add" provisional rows
                // Leave older non-hinted own-side orphans alone so pre-tombstone
                // hard-deletes stay gone.
                let hinted = hintNames.contains(record.recordID.recordName)
                    || hintNames.contains("item-\(itemID)")
                let editor = (record["lastEditor"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let myRole = (session.role?.rawValue ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let fromPartner = !editor.isEmpty && editor != myRole
                if hinted
                    || fromPartner
                    || RemoteItemApply.isProvisionalCatalogAdd(
                        notifyKind: notifyKind,
                        createdAt: remoteCreated
                    )
                {
                    idsToHeal.append(itemID)
                    // fall through — merge/insert below
                } else {
                    continue
                }
            }
            let remoteUpdated = record["updatedAt"] as? Date ?? .distantPast
            let local = localByID[itemID] ?? ItemStore.item(id: uuid, in: modelContext)
            if let local {
                // Never merge another list's row into this pair's pull.
                if !local.pairID.isEmpty, local.pairID != pairID {
                    continue
                }
                if local.pairID.isEmpty {
                    local.pairID = pairID
                }
                let remoteChris = CloudKitValues.flag(record["chrisHearted"])
                let remoteDeena = CloudKitValues.flag(record["deenaHearted"])
                let remoteSortValue = CloudKitValues.intValue(record["sortOrder"])
                let sortChanged = remoteSortValue.map { $0 != local.sortOrder } ?? false
                let justHearted = PartnerHeartMerge.partnerJustHearted(
                    myRole: session.role,
                    localChris: local.chrisHearted,
                    localDeena: local.deenaHearted,
                    remoteChris: remoteChris,
                    remoteDeena: remoteDeena
                )
                let localHeartAt = local.updatedAt ?? local.createdAt
                let localHeartFresh = Date().timeIntervalSince(localHeartAt) < 90
                if !localHeartFresh {
                    local.chrisHearted = PartnerHeartMerge.mergedChris(
                        myRole: session.role,
                        localChris: local.chrisHearted,
                        remoteChris: remoteChris
                    )
                    local.deenaHearted = PartnerHeartMerge.mergedDeena(
                        myRole: session.role,
                        localDeena: local.deenaHearted,
                        remoteDeena: remoteDeena
                    )
                }
                if RemoteItemApply.shouldApplyRemoteContent(
                    localUpdated: local.updatedAt ?? local.createdAt,
                    remoteUpdated: remoteUpdated,
                    localTitle: local.title,
                    remoteTitle: record["title"] as? String
                ) {
                    apply(record, to: local, hearts: false)
                    notifyUpdate(record, heartChanged: justHearted, sortChanged: sortChanged)
                } else if justHearted {
                    notifyUpdate(record, heartChanged: true, sortChanged: false)
                }
                // Apply order on its own path. Content merge used to run as an
                // if/else with sort, so a title/heart skip blocked reorders.
                if RemoteItemApply.shouldApplyRemoteSort(
                    myRole: session.role?.rawValue,
                    lastEditor: record["lastEditor"] as? String,
                    notifyKind: notifyKind,
                    localSort: local.sortOrder,
                    remoteSort: CloudKitValues.intValue(record["sortOrder"]),
                    localUpdated: local.updatedAt ?? local.createdAt,
                    remoteUpdated: remoteUpdated
                ) {
                    local.sortOrder = CloudKitValues.intValue(record["sortOrder"]) ?? local.sortOrder
                    if remoteUpdated > (local.updatedAt ?? local.createdAt) {
                        local.updatedAt = remoteUpdated
                    }
                    local.lastEditor = record["lastEditor"] as? String ?? local.lastEditor
                    if RemoteItemApply.shouldAnnounceReorder(notifyKind: notifyKind, sortChanged: true) {
                        notifyUpdate(record, heartChanged: false, sortChanged: true)
                    }
                }
            } else {
                // Never revive a CloudKit orphan the catalog already dropped,
                // unless it is a provisional new add we are healing above.
                if catalogReady, !catalogIDs.contains(itemID),
                   !idsToHeal.contains(itemID) {
                    continue
                }
                if DeletedItemLedger.containsURL(pairID: pairID, urlString: record["urlString"] as? String) {
                    if RemoteItemApply.isProvisionalCatalogAdd(
                        notifyKind: notifyKind,
                        createdAt: remoteCreated
                    ) {
                        DeletedItemLedger.allowAgain(
                            pairID: pairID,
                            urlString: record["urlString"] as? String,
                            id: uuid
                        )
                    } else {
                        DeletedItemLedger.record(pairID: pairID, id: uuid, urlString: record["urlString"] as? String)
                        idsToStrip.append(itemID)
                        continue
                    }
                }
                let title = RemoteItemApply.resolvedTitle(localTitle: "", remoteTitle: record["title"] as? String)
                guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let item = TodoItem(
                    title: title,
                    category: ItemCategory.parse(record["categoryRaw"] as? String ?? "places").first ?? .places,
                    urlString: record["urlString"] as? String,
                    notes: record["notes"] as? String ?? "",
                    sortOrder: CloudKitValues.intValue(record["sortOrder"]) ?? 0,
                    pairID: pairID
                )
                item.id = uuid
                apply(record, to: item)
                modelContext.insert(item)
                localByID[itemID] = item
                if (record["lastEditor"] as? String ?? "") != (session.role?.rawValue ?? "") {
                    session.revealCategoryRaw = item.categoryRaw
                }
                notifyNew(record)
            }
        }
        for record in extraRecords {
            let extraPair = (record["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !extraPair.isEmpty, extraPair != pairID { continue }
            guard let itemID = RemoteItemApply.extraItemID(
                recordName: record.recordID.recordName,
                itemID: record["itemID"] as? String
            ) else { continue }
            guard let local = localByID[itemID] ?? {
                guard let uuid = UUID(uuidString: itemID) else { return nil }
                return ItemStore.item(id: uuid, in: modelContext)
            }() else { continue }
            applyExtraPhoto(record, to: local)
        }
        if fetched.catalogComplete, !remote.isEmpty {
            let remoteIDs = Set(remote.compactMap { record -> String? in
                guard !RemoteItemApply.isTombstone(notifyKind: record["notifyKind"] as? String) else { return nil }
                return record["itemID"] as? String
            })
            var extrasBySlot: [Int: Set<String>] = [:]
            for record in extraRecords {
                guard let slot = RemoteItemApply.extraSlot(recordName: record.recordID.recordName),
                      let itemID = RemoteItemApply.extraItemID(
                        recordName: record.recordID.recordName,
                        itemID: record["itemID"] as? String
                      ) else { continue }
                extrasBySlot[slot, default: []].insert(itemID)
            }
            for local in ItemStore.items(forPair: pairID, in: modelContext) {
                let idString = local.id.uuidString
                if deletedIDs.contains(idString)
                    || DeletedItemLedger.containsURL(pairID: pairID, urlString: local.urlString) {
                    if DeletedItemLedger.containsURL(pairID: pairID, urlString: local.urlString) {
                        DeletedItemLedger.record(pairID: pairID, id: local.id, urlString: local.urlString)
                    }
                    if catalogIDs.contains(idString) {
                        idsToStrip.append(idString)
                    }
                    modelContext.delete(local)
                    continue
                }
                if catalogReady, !catalogIDs.contains(idString) {
                    // Off the shared catalog — this is the ambiguous case that
                    // caused both "new items vanish" and "deleted items come
                    // back". Resolve it authoritatively with a strongly-consistent
                    // per-record fetch (CloudKit record fetches are consistent;
                    // the catalog string and queries are not).
                    //
                    // Already pulled live this pass (partner add notification but
                    // catalog register still racing) — never delete; heal instead.
                    if remoteIDs.contains(idString) {
                        idsToHeal.append(idString)
                        continue
                    }
                    let recordID = CKRecord.ID(recordName: "item-\(idString)")
                    if let row = try? await database.record(for: recordID) {
                        if RemoteItemApply.isTombstone(notifyKind: row["notifyKind"] as? String) {
                            // Genuinely deleted — drop it and never re-list it.
                            modelContext.delete(local)
                            continue
                        }
                        // A live row that merely fell off the catalog — re-list it.
                        idsToHeal.append(idString)
                        continue
                    }
                    // No row on the server at all (or a transient fetch miss).
                    if RemoteItemApply.isOwnEdit(lastEditor: local.lastEditor, myRole: session.role?.rawValue) {
                        // Our own add whose first upload never landed — keep it
                        // (do not delete a brand-new item that just hasn't synced).
                        idsToHeal.append(idString)
                        continue
                    }
                    // Partner add: a failed record fetch used to wipe the row we
                    // just inserted from the same pull (banner fired, list empty).
                    let recentPartner = Date().timeIntervalSince(local.createdAt) < 48 * 3600
                        || Date().timeIntervalSince(local.updatedAt ?? local.createdAt) < 48 * 3600
                    if recentPartner {
                        idsToHeal.append(idString)
                        continue
                    }
                    // Older partner-authored and gone from both catalog and server.
                    modelContext.delete(local)
                    continue
                }
                if remoteIDs.contains(idString) {
                    let remoteItem = remote.first {
                        ($0["itemID"] as? String) == idString
                    }
                    let remoteUpdated = remoteItem?["updatedAt"] as? Date
                        ?? remoteItem?.modificationDate
                        ?? .distantPast
                    let localUpdated = local.updatedAt ?? local.createdAt
                    // Item record save and companion photo save are not atomic.
                    // A pull that sees the updated item but not the companion yet
                    // must not erase a bottom photo we just added. Only clear when
                    // the remote item is strictly newer (partner removed it) and
                    // we were not the last editor.
                    let remoteClearlyNewer = remoteUpdated > localUpdated
                    let iAmLastEditor = local.lastEditor == session.role?.rawValue
                        && !(session.role?.rawValue ?? "").isEmpty
                    if remoteClearlyNewer, !iAmLastEditor {
                        for slot in 1...ItemPhotos.maxExtraSlots {
                            let present = extrasBySlot[slot]?.contains(idString) == true
                            if local.extraSlotData(slot) != nil, !present {
                                local.setExtraSlotData(slot, nil)
                            }
                        }
                    }
                    continue
                }
                // Missing from the remote query but still in the catalog: keep
                // local so catch-up / pushMissingLocals can upload it. Removals
                // require an explicit tombstone or catalog drop above.
            }
        }
        // Re-read the ledger. A delete can land while this pull is awaiting
        // iCloud, and the snapshot above would otherwise insert the item again.
        let freshDeleted = Set(DeletedItemLedger.ids(pairID: pairID))
        var stripIDs = Set(idsToStrip)
            .union(deletedIDs.intersection(catalogIDs))
            .union(freshDeleted.intersection(catalogIDs))
        for local in ItemStore.items(forPair: pairID, in: modelContext) {
            let idString = local.id.uuidString
            let urlHit = DeletedItemLedger.containsURL(pairID: pairID, urlString: local.urlString)
            guard freshDeleted.contains(idString) || urlHit else { continue }
            if urlHit {
                DeletedItemLedger.record(pairID: pairID, id: local.id, urlString: local.urlString)
            }
            modelContext.delete(local)
            stripIDs.insert(idString)
        }
        let healIDs = Set(idsToHeal).subtracting(stripIDs).subtracting(freshDeleted)
        if !healIDs.isEmpty {
            try? await registerItemIDs(Array(healIDs))
        }
        if !stripIDs.isEmpty {
            // Partner builds that do not understand deletes merge the id back
            // into the catalog and can overwrite a tombstone. Put the mark back
            // and tombstone again so the row does not stay listed.
            try? await markCatalogDeleted(Array(stripIDs))
            for id in stripIDs {
                guard let uuid = UUID(uuidString: id) else { continue }
                _ = await tombstoneRemote(uuid)
            }
        }
        try? modelContext.save()
        await reconcilePublicFlags(in: modelContext, privatePairID: pairID)
    }

    private func pushAll(_ items: [TodoItem], allowCreate: Bool) async throws {
        // One bad row must not fail the whole sync (that left a sticky
        // "Couldn't sync" banner on the home screen).
        let total = items.count
        for (index, item) in items.enumerated() {
            if total > 3, index == 0 || index % 5 == 0 || index + 1 == total {
                PairSession.shared.statusMessage =
                    "Syncing with iCloud… (uploading \(index + 1)/\(total))"
            }
            do {
                try await saveItem(item, notifyKind: "", allowCreate: allowCreate)
                if item.isPublic {
                    try? await pushPublicClone(item, includePhotos: true)
                }
            } catch {
                continue
            }
        }
        // Do NOT register every local ID on catch-up. That merged deleted items
        // back into pair.itemIDs whenever the partner still held a local copy,
        // which made old deletes reappear on the other phone.
    }

    /// Upload locals that have no CloudKit row yet (first push failed / raced).
    /// Skips older rows so a partner’s leftover copy of a hard-deleted item is
    /// not resurrected as a brand-new record.
    private func pushMissingLocals(_ items: [TodoItem]) async throws {
        let role = PairSession.shared.role?.rawValue ?? ""
        let now = Date()
        var uploaded: [String] = []
        for item in items {
            if DeletedItemLedger.contains(pairID: item.pairID, id: item.id.uuidString) { continue }
            if DeletedItemLedger.containsURL(pairID: item.pairID, urlString: item.urlString) { continue }
            let mine = item.lastEditor.isEmpty || item.lastEditor == role
            // Wider window so Force sync can repair “some items miss” after a
            // failed photo upload from earlier in the day / weekend.
            let recent = now.timeIntervalSince(item.createdAt) < 7 * 24 * 3600
            guard mine, recent else { continue }
            let recordID = CKRecord.ID(recordName: "item-\(item.id.uuidString)")
            if let existing = try? await database.record(for: recordID) {
                if RemoteItemApply.isTombstone(notifyKind: existing["notifyKind"] as? String) {
                    // Partner (or we) already deleted this — drop the local leftover.
                    continue
                }
                // Only re-upload when the primary photo is missing remotely.
                // Re-pushing every recent photo item on Force sync left "Syncing…"
                // stuck for minutes after a multi-photo add.
                let remoteHasPhoto = (existing["image"] as? CKAsset) != nil
                    || (existing["image2"] as? CKAsset) != nil
                let localHasPhoto = item.hasAnyPhotos || (item.imageData?.isEmpty == false)
                if localHasPhoto, !remoteHasPhoto {
                    try? await saveItem(item, notifyKind: "", allowCreate: false)
                }
                continue
            }
            do {
                try await saveItem(item, notifyKind: "add", allowCreate: true)
                uploaded.append(item.id.uuidString)
            } catch {
                continue
            }
        }
        if !uploaded.isEmpty {
            try? await registerItemIDs(uploaded)
        }
    }

    /// Force sync: items that saved to iCloud but never joined `pair.itemIDs`
    /// stay invisible on the other phone. Re-list live rows. Upload our own
    /// rows that never landed, including ones older than the 7-day catch-up.
    private func relistMissingFromCatalog(_ items: [TodoItem]) async {
        lastRelistedCount = 0
        guard let pairID = PairSession.shared.pairID, !pairID.isEmpty else { return }
        guard let pair = try? await database.record(for: CKRecord.ID(recordName: "pair-\(pairID)")) else { return }
        let catalogRaw = pair["itemIDs"] as? String
        let live = Set(CloudKitValues.liveItemIDs(in: catalogRaw))
        var blocked = Set(CloudKitValues.deletedIDs(in: catalogRaw))
        blocked.formUnion(
            (pair["deletedIDs"] as? String ?? "")
                .split(separator: ",")
                .map(String.init)
                .filter { !$0.isEmpty }
        )
        blocked.formUnion(DeletedItemLedger.ids(pairID: pairID))
        let role = PairSession.shared.role?.rawValue
        let candidates = items.filter { item in
            let id = item.id.uuidString
            if live.contains(id) || blocked.contains(id) { return false }
            if DeletedItemLedger.containsURL(pairID: pairID, urlString: item.urlString) { return false }
            return !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !candidates.isEmpty else { return }
        PairSession.shared.statusMessage = "Syncing with iCloud… (sharing \(candidates.count) missing items)"
        let fetched = await fetchNamedRecords(candidates.map { "item-\($0.id.uuidString)" })
        var byName: [String: CKRecord] = [:]
        for record in fetched.records {
            byName[record.recordID.recordName] = record
        }
        var register: [String] = []
        var upload: [TodoItem] = []
        for item in candidates {
            let name = "item-\(item.id.uuidString)"
            let remote = byName[name]
            let remotePair = (remote?["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let step = RemoteItemApply.catalogGap(
                inLiveCatalog: false,
                blocked: false,
                remoteFound: remote != nil,
                remoteConfirmedMissing: fetched.unknownNames.contains(name),
                tombstone: RemoteItemApply.isTombstone(notifyKind: remote?["notifyKind"] as? String),
                pairMatches: remotePair.isEmpty || remotePair == pairID,
                authoredByMe: RemoteItemApply.isOwnEdit(lastEditor: item.lastEditor, myRole: role)
            )
            switch step {
            case .register:
                register.append(item.id.uuidString)
            case .upload:
                upload.append(item)
            case .skip:
                break
            }
        }
        if !upload.isEmpty {
            PairSession.shared.statusMessage = "Syncing with iCloud… (uploading \(upload.count) missing items)"
        }
        for item in upload {
            do {
                try await saveItem(item, notifyKind: "add", allowCreate: true)
                register.append(item.id.uuidString)
            } catch {
                continue
            }
        }
        let unique = Array(Set(register))
        guard !unique.isEmpty else { return }
        do {
            try await registerItemIDs(unique, retries: 5)
            lastRelistedCount = unique.count
        } catch {
            // A lost catalog race is retried on the next Force sync.
        }
    }

    private func fetchRemoteItemRecords(
        pairID: String,
        listedIDs: [String],
        hintRecordIDs: [CKRecord.ID] = [],
        preferCatalogFetch: Bool = false
    ) async -> (records: [CKRecord], catalogComplete: Bool) {
        var found: [String: CKRecord] = [:]

        let pairQuery = CKQuery(
            recordType: "TDItem",
            predicate: NSPredicate(format: "pairID == %@", pairID)
        )
        var pairQueryOK = false
        // Force sync skips the pairID query — it often hangs/times out on
        // Production and burned the whole sync before catalog downloads finished.
        if !preferCatalogFetch {
            do {
                let queried = try await withTimeout(seconds: 8) {
                    try await self.queryAll(pairQuery)
                }
                pairQueryOK = true
                for record in queried {
                    let pid = (record["pairID"] as? String ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !pid.isEmpty, pid != pairID { continue }
                    found[record.recordID.recordName] = record
                }
            } catch {
                pairQueryOK = false
            }
        }

        // Do NOT fall back to querying every TDItem in the public DB — that can
        // hang Force sync / Restore for minutes on a non-moving spinner.

        // Push payloads name the changed record. Query indexes can lag seconds
        // behind a save, so the partner's pull would miss the brand-new TDItem
        // without this strongly-consistent named fetch.
        var ghostCatalogIDs: [String] = []
        if !hintRecordIDs.isEmpty {
            let hinted = await fetchNamedRecords(hintRecordIDs.map(\.recordName))
            for record in hinted.records {
                if let pid = record["pairID"] as? String, !pid.isEmpty, pid != pairID {
                    continue
                }
                found[record.recordID.recordName] = record
            }
        }

        let sawReorder = found.values.contains {
            (($0["notifyKind"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == "reorder"
        }
        // pairID queries lag on sortOrder. A reorder notification used to fetch
        // only the moved row + the last 30 catalog ids, so Deena got the banner
        // but her list order never changed. Always named-fetch the shared catalog
        // (or the whole list on reorder / push hint) so order matches.
        let missing = listedIDs.filter { found["item-\($0)"] == nil }
        let refreshNames: [String]
        if sawReorder || !hintRecordIDs.isEmpty {
            refreshNames = listedIDs
        } else if pairQueryOK {
            if listedIDs.count <= 250 {
                refreshNames = listedIDs
            } else {
                refreshNames = Array(Set(missing + Array(listedIDs.suffix(80))))
            }
        } else if listedIDs.count <= 400 {
            refreshNames = listedIDs
        } else {
            refreshNames = Array(Set(missing + Array(listedIDs.suffix(80))))
        }
        if !refreshNames.isEmpty {
            let refreshed = await fetchNamedRecords(refreshNames.map { "item-\($0)" })
            for record in refreshed.records {
                let pid = (record["pairID"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !pid.isEmpty, pid != pairID { continue }
                found[record.recordID.recordName] = record
            }
            for name in refreshed.unknownNames where name.hasPrefix("item-") {
                ghostCatalogIDs.append(String(name.dropFirst("item-".count)))
            }
        }
        // One short retry for catalog ids still missing (index lag). Build 204
        // ran 3 full rounds and froze pull-to-refresh on large lists.
        var stillMissing = listedIDs.filter { found["item-\($0)"] == nil }
        if !stillMissing.isEmpty, stillMissing.count <= 120 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            let retried = await fetchNamedRecords(stillMissing.map { "item-\($0)" })
            for record in retried.records {
                let pid = (record["pairID"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !pid.isEmpty, pid != pairID { continue }
                found[record.recordID.recordName] = record
            }
            for name in retried.unknownNames where name.hasPrefix("item-") {
                ghostCatalogIDs.append(String(name.dropFirst("item-".count)))
            }
            stillMissing = listedIDs.filter { found["item-\($0)"] == nil }
        }
        // Force sync: prune catalog ids with no CloudKit row so pulled N/N can
        // finish. These ghosts permanently showed as 206/236 for Chris.
        let uniqueGhosts = Array(Set(ghostCatalogIDs.filter { stillMissing.contains($0) }))
        lastPrunedGhostCount = 0
        if preferCatalogFetch, !uniqueGhosts.isEmpty {
            try? await markCatalogDeleted(uniqueGhosts)
            lastPrunedGhostCount = uniqueGhosts.count
            stillMissing.removeAll { uniqueGhosts.contains($0) }
        }
        // Extra photos only for list items we actually downloaded. Probe slot N+1
        // only when slot N exists — fetching empty extra4…extra9 for every item
        // (× 3 retries) froze the app on Build 204.
        let fetchedListIDs = found.values.compactMap { record -> String? in
            guard recordKind(record) == .listItem else { return nil }
            return record["itemID"] as? String
        }
        for slot in 1...ItemPhotos.maxExtraSlots {
            let prefix = ItemPhotos.recordPrefix(slot: slot)
            let candidates: [String]
            if slot == 1 {
                candidates = fetchedListIDs
            } else {
                let prev = ItemPhotos.recordPrefix(slot: slot - 1)
                candidates = fetchedListIDs.filter { found["\(prev)\($0)"] != nil }
            }
            guard !candidates.isEmpty else { break }
            let missing = candidates.filter { found["\(prefix)\($0)"] == nil }
            guard !missing.isEmpty else { continue }
            let extras = await fetchNamedRecords(missing.map { "\(prefix)\($0)" })
            for record in extras.records {
                found[record.recordID.recordName] = record
            }
        }
        lastPairQuerySucceeded = pairQueryOK
        lastUsedCatalogFetch = preferCatalogFetch
        let listItems = found.values.filter { recordKind($0) == .listItem }.count
        // After pruning ghosts, report against the live catalog that remains.
        let effectiveCatalog = listedIDs.count - lastPrunedGhostCount
        lastPullCatalogCount = max(0, effectiveCatalog)
        lastPullFetchedCount = listItems
        // Only treat the catalog as complete when every listed id was fetched.
        // A non-empty catalog with large gaps used to trigger cleanup as if we
        // had everything — partners then looked like items "never synced".
        let coverageOK = listedIDs.isEmpty || stillMissing.isEmpty
        return (Array(found.values), coverageOK)
    }

    /// For Force sync diagnostics — false when Production pairID query failed.
    private(set) var lastPairQuerySucceeded = true
    /// True when the last pull skipped the pairID query and used catalog ids.
    private(set) var lastUsedCatalogFetch = false
    private(set) var lastPullCatalogCount = 0
    private(set) var lastPullFetchedCount = 0
    /// Ghost pair.itemIDs cleared on the last Force sync (no TDItem row).
    private(set) var lastPrunedGhostCount = 0
    /// Local items Force sync put back on the shared catalog or uploaded.
    private(set) var lastRelistedCount = 0

    private func fetchRecoverableItemRecords(oldCode: String) async -> (records: [CKRecord], emptyMessage: String) {
        var found: [String: CKRecord] = [:]
        var lastError: String?

        func add(_ records: [CKRecord]) {
            for record in records {
                found[record.recordID.recordName] = record
            }
        }

        func queryItems(_ predicate: NSPredicate) async {
            do {
                add(try await queryAll(CKQuery(recordType: "TDItem", predicate: predicate)))
            } catch {
                lastError = Self.friendlyMessage(error)
            }
        }

        func addItems(forPair pairID: String) async {
            await queryItems(NSPredicate(format: "pairID == %@", pairID))
            if let pair = try? await database.record(for: CKRecord.ID(recordName: "pair-\(pairID)")) {
                let ids = (pair["itemIDs"] as? String ?? "")
                    .split(separator: ",")
                    .map(String.init)
                    .filter { !$0.isEmpty }
                add(await fetchNamedRecords(ids.map { "item-\($0)" }).records)
            }
        }

        let session = PairSession.shared
        var pairIDs = Set(session.rememberedPairIDs)
        if let current = session.pairID { pairIDs.insert(current) }

        let trimmedCode = oldCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCode.count == 6 {
            do {
                let codeRecord = try await database.record(for: CKRecord.ID(recordName: "code-\(trimmedCode)"))
                if let pairID = codeRecord["pairID"] as? String, !pairID.isEmpty {
                    pairIDs.insert(pairID)
                }
            } catch {
                if found.isEmpty {
                    return ([], "That older code was not found in iCloud. Check Messages for a previous 6-digit code.")
                }
            }
        }

        let names = [session.trimmedMyName, session.trimmedPartnerName].filter { !$0.isEmpty }
        for name in names {
            for key in ["hostName", "guestName"] {
                do {
                    let pairs = try await queryAll(
                        CKQuery(recordType: "TDPair", predicate: NSPredicate(format: "%K == %@", key, name))
                    )
                    for pair in pairs {
                        let pairID = pair.recordID.recordName.replacingOccurrences(of: "pair-", with: "")
                        if !pairID.isEmpty { pairIDs.insert(pairID) }
                    }
                } catch {
                    lastError = Self.friendlyMessage(error)
                }
            }
        }

        for pairID in pairIDs {
            await addItems(forPair: pairID)
        }

        for category in ItemCategory.allCases {
            await queryItems(NSPredicate(format: "categoryRaw == %@", category.rawValue))
        }
        for editor in ["chris", "deena"] {
            await queryItems(NSPredicate(format: "lastEditor == %@", editor))
        }

        if found.isEmpty {
            do {
                add(try await queryAll(CKQuery(recordType: "TDItem", predicate: NSPredicate(value: true))))
            } catch {
                lastError = Self.friendlyMessage(error)
            }
        }

        if found.isEmpty {
            let hint = "Enter an older 6-digit invite code from Messages, then tap Restore again."
            if let lastError {
                return ([], "iCloud search failed. \(lastError) \(hint)")
            }
            return ([], "Could not find the old list in iCloud. \(hint)")
        }
        return (Array(found.values), "")
    }

    private func queryAll(_ query: CKQuery) async throws -> [CKRecord] {
        var records: [CKRecord] = []
        var cursor: CKQueryOperation.Cursor?
        var pages = 0
        repeat {
            let matchResults: [(CKRecord.ID, Result<CKRecord, Error>)]
            let next: CKQueryOperation.Cursor?
            if let cursor {
                (matchResults, next) = try await database.records(continuingMatchFrom: cursor)
            } else {
                (matchResults, next) = try await database.records(matching: query, inZoneWith: nil)
            }
            for (_, result) in matchResults {
                if let record = try? result.get() {
                    records.append(record)
                }
            }
            cursor = next
            pages += 1
            // Safety: never page forever on a stuck public-DB cursor.
            if pages >= 20 { break }
        } while cursor != nil
        return records
    }

    /// Race an iCloud call against a deadline so Force sync cannot spin forever.
    private func withTimeout<T>(
        seconds: TimeInterval,
        _ operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { @MainActor in
                try await operation()
            }
            group.addTask {
                let ns = UInt64(max(1, seconds) * 1_000_000_000)
                try await Task.sleep(nanoseconds: ns)
                throw SyncError.message("iCloud timed out. Tap Force sync again.")
            }
            guard let value = try await group.next() else {
                throw SyncError.message("iCloud timed out. Tap Force sync again.")
            }
            group.cancelAll()
            return value
        }
    }

    private struct NamedFetchResult {
        var records: [CKRecord]
        var unknownNames: Set<String>
    }

    private func fetchNamedRecords(_ names: [String]) async -> NamedFetchResult {
        var records: [CKRecord] = []
        var got = Set<String>()
        var unknownNames = Set<String>()
        let uniqueNames = Array(Set(names.filter { !$0.isEmpty }))
        let ids = uniqueNames.map { CKRecord.ID(recordName: $0) }
        var start = 0
        while start < ids.count {
            let end = min(start + 50, ids.count)
            var pending = Array(ids[start..<end])
            // Retry only transient failures. unknownItem is permanent (empty
            // photo slots / ghost catalog ids) — retrying those ×3 per pull
            // froze Build 204.
            for attempt in 0..<3 where !pending.isEmpty {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(200_000_000 * attempt))
                }
                guard let result = try? await database.records(for: pending) else {
                    continue
                }
                var still: [CKRecord.ID] = []
                for id in pending {
                    switch result[id] {
                    case .success(let record):
                        if got.insert(id.recordName).inserted {
                            records.append(record)
                        }
                    case .failure(let error):
                        if let ck = error as? CKError, ck.code == .unknownItem {
                            unknownNames.insert(id.recordName)
                            continue
                        }
                        still.append(id)
                    case .none:
                        still.append(id)
                    }
                }
                pending = still
            }
            start = end
        }
        return NamedFetchResult(records: records, unknownNames: unknownNames)
    }

    private func saveItem(_ item: TodoItem, notifyKind: String, allowCreate: Bool = true) async throws {
        let pairID: String
        if !item.pairID.isEmpty {
            pairID = item.pairID
        } else if let active = PairSession.shared.pairID {
            pairID = active
            item.pairID = active
        } else {
            return
        }
        // Upload for this item's pair even if the user switched lists before the
        // enqueued save ran. Never rewrite pairID onto a different active pair.
        let recordID = CKRecord.ID(recordName: "item-\(item.id.uuidString)")
        if DeletedItemLedger.contains(pairID: pairID, id: item.id.uuidString) {
            return
        }
        let wipedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if wipedTitle {
            // Do not push a blank title over iCloud. Hearts can still move,
            // and Chris's copy will republish the real title on catch-up.
            if let existing = try? await database.record(for: recordID) {
                let remotePair = (existing["pairID"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !remotePair.isEmpty, remotePair != pairID {
                    return
                }
                // Never write over a tombstone — the delete must stay deleted.
                if RemoteItemApply.shouldSkipSaveOverTombstone(existingNotifyKind: existing["notifyKind"] as? String) {
                    return
                }
                switch PairSession.shared.role {
                case .chris:
                    existing["chrisHearted"] = item.chrisHearted ? 1 : 0
                case .deena:
                    existing["deenaHearted"] = item.deenaHearted ? 1 : 0
                case nil:
                    existing["chrisHearted"] = item.chrisHearted ? 1 : 0
                    existing["deenaHearted"] = item.deenaHearted ? 1 : 0
                }
                try? await saveOverwriting(existing)
            }
            await saveCompanionPhotos(for: item, pairID: pairID)
            return
        }
        let record: CKRecord
        if let existing = try? await database.record(for: recordID) {
            let remotePair = (existing["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // item-<uuid> ids are global in the public DB. Never rewrite another
            // list's row onto this pair (that is how Diane inherited Chris/Deena).
            if !remotePair.isEmpty, remotePair != pairID {
                return
            }
            // Never resurrect a deleted item: if the server copy is a tombstone,
            // the delete wins over any local catch-up push or edit.
            if RemoteItemApply.shouldSkipSaveOverTombstone(existingNotifyKind: existing["notifyKind"] as? String) {
                return
            }
            if notifyKind.isEmpty, shouldSkipCatchupPush(item, existing: existing) {
                // Only repair companions when the primary remote photo is missing.
                // Unconditional companion re-upload on every Force sync made
                // "Syncing…" look stuck after adding several photos.
                let remoteHasPhoto = (existing["image"] as? CKAsset) != nil
                    || (existing["image2"] as? CKAsset) != nil
                if item.hasAnyExtraPhotos, !remoteHasPhoto {
                    await saveCompanionPhotos(for: item, pairID: pairID)
                }
                return
            }
            record = existing
        } else {
            guard RemoteItemApply.shouldCreateMissingRecord(
                allowCreate: allowCreate,
                notifyKind: notifyKind,
                title: item.title
            ) else { return }
            record = CKRecord(recordType: "TDItem", recordID: recordID)
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
        }
        record["itemID"] = item.id.uuidString
        record["pairID"] = pairID
        record["title"] = item.title
        record["urlString"] = item.urlString ?? ""
        record["notes"] = item.notes
        record["categoryRaw"] = item.categoryRaw
        switch PairSession.shared.role {
        case .chris:
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
        case .deena:
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
        case nil:
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
        }
        record["isDone"] = item.isDone ? 1 : 0
        record["sortOrder"] = item.sortOrder
        record["createdAt"] = item.createdAt
        record["updatedAt"] = item.updatedAt ?? item.createdAt
        record["lastEditor"] = item.lastEditor
        record["bookingURL"] = item.bookingURL
        record["bookingLabel"] = item.bookingLabel
        // Do not write isPublic / publicItemID. Production schema does not have
        // them yet; a failed save + retry counts toward CloudKit error-rate
        // mitigation and then heart saves start failing.
        // Catch-up pushes pass an empty notifyKind — do not wipe "add" on the
        // server or the partner's provisional-catalog accept can miss the row.
        // Never write notifyText: Production schema may reject it and break sync.
        if !notifyKind.isEmpty {
            record["notifyKind"] = notifyKind
        }
        // Always land the text row first. Attaching a large photo in the same
        // save used to fail the whole upload — partner saw “some items sync,
        // others miss”. Photo is best-effort afterward.
        let photoData = item.imageData
        try await saveOverwriting(record)
        // Put the id on the shared catalog as soon as the text row exists —
        // before photo / companion uploads. Partner discovery keys off
        // pair.itemIDs; waiting for images left Chris/Deena missing each
        // other's new items for a long (sometimes permanent) window.
        if notifyKind == "add" {
            try? await registerItemIDs([item.id.uuidString], retries: 5)
        }
        if let data = photoData, !data.isEmpty {
            do {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(item.id.uuidString).jpg")
                try data.write(to: url)
                record["image"] = CKAsset(fileURL: url)
                try await saveOverwriting(record)
            } catch {
                // Item row is already shared; photo can retry on next Force sync.
            }
        }
        // Bottom photos use a companion record with the existing `image` asset field.
        // Writing a second `image2` field on the item used to happen in a follow-up
        // save that failed silently on Production CloudKit, so partners never saw it.
        await saveCompanionPhotos(for: item, pairID: pairID)
    }

    /// Extra photos sync through companion TDItem rows that reuse the known
    /// `image` asset field, so Production CloudKit does not need new image fields.
    private func saveCompanionPhotos(for item: TodoItem, pairID: String) async {
        let highestFilled = (1...ItemPhotos.maxExtraSlots)
            .reversed()
            .first { item.extraSlotData($0) != nil } ?? 0
        // Always maintain slots 1…3 (legacy). Higher slots only up through the
        // highest filled — avoid 6 empty deletes on every heart/edit.
        let syncThrough = max(highestFilled, 3)
        for slot in 1...syncThrough {
            let suffix = slot == 1 ? "extra" : "extra\(slot)"
            await saveCompanionPhoto(
                data: item.extraSlotData(slot),
                recordID: CKRecord.ID(recordName: ItemPhotos.recordName(slot: slot, itemID: item.id)),
                item: item,
                pairID: pairID,
                sortOrder: -slot,
                fileSuffix: suffix
            )
        }
        // Clear orphaned higher slots only when there is a gap below max.
        // `(syncThrough+1)...max` traps when syncThrough == maxExtraSlots (full 10 photos).
        let clearFrom = syncThrough + 1
        if highestFilled > 0, clearFrom <= ItemPhotos.maxExtraSlots {
            for slot in clearFrom...ItemPhotos.maxExtraSlots {
                _ = try? await database.deleteRecord(
                    withID: CKRecord.ID(recordName: ItemPhotos.recordName(slot: slot, itemID: item.id))
                )
            }
        }
    }

    private func saveCompanionPhoto(
        data: Data?,
        recordID: CKRecord.ID,
        item: TodoItem,
        pairID: String,
        sortOrder: Int,
        fileSuffix: String,
        ownerItemID: UUID? = nil
    ) async {
        guard let extra = data, !extra.isEmpty else {
            try? await database.deleteRecord(withID: recordID)
            return
        }
        let record = (try? await database.record(for: recordID))
            ?? CKRecord(recordType: "TDItem", recordID: recordID)
        record["pairID"] = pairID
        record["itemID"] = (ownerItemID ?? item.id).uuidString
        record["sortOrder"] = sortOrder
        record["createdAt"] = item.createdAt
        record["updatedAt"] = item.updatedAt ?? item.createdAt
        record["lastEditor"] = item.lastEditor
        // Clear list fields with empty/zero values — do not nil-delete keys
        // (nil deletes can trigger invalidArguments on Production).
        record["title"] = ""
        record["urlString"] = ""
        record["notes"] = ""
        record["categoryRaw"] = ""
        record["chrisHearted"] = 0
        record["deenaHearted"] = 0
        record["isDone"] = 0
        record["notifyKind"] = ""
        let extraURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(item.id.uuidString)-\(fileSuffix).jpg")
        guard (try? extra.write(to: extraURL)) != nil else { return }
        record["image"] = CKAsset(fileURL: extraURL)
        try? await saveOverwriting(record)
    }

    private func applyExtraPhoto(_ record: CKRecord, to item: TodoItem) {
        guard let slot = RemoteItemApply.extraSlot(recordName: record.recordID.recordName),
              (1...ItemPhotos.maxExtraSlots).contains(slot) else { return }
        if let asset = record["image"] as? CKAsset, let url = asset.fileURL,
           let data = try? Data(contentsOf: url), !data.isEmpty, data.count < 8_000_000 {
            let remoteUpdated = record["updatedAt"] as? Date
                ?? record.modificationDate
                ?? .distantPast
            let localUpdated = item.updatedAt ?? item.createdAt
            // Never clobber a newer local bottom photo with a stale companion.
            let remoteMayOverwrite = remoteUpdated > localUpdated
            // New remote slot while already at 10 local photos — ignore the newest.
            if item.extraSlotData(slot) == nil,
               item.photoCount >= ItemPhotos.maxCount {
                return
            }
            if item.extraSlotData(slot) == nil || remoteMayOverwrite {
                item.setExtraSlotData(slot, data)
            }
        }
    }

    private func recordKind(_ record: CKRecord) -> TDItemRecordKind {
        TDItemRecordKind.classify(
            recordName: record.recordID.recordName,
            title: record["title"] as? String,
            sortOrder: CloudKitValues.intValue(record["sortOrder"])
        )
    }

    private func apply(_ record: CKRecord, to item: TodoItem, hearts: Bool = true) {
        item.title = RemoteItemApply.resolvedTitle(
            localTitle: item.title,
            remoteTitle: record["title"] as? String
        )
        guard recordKind(record) == .listItem else { return }
        let url = record["urlString"] as? String ?? ""
        item.urlString = url.isEmpty ? nil : url
        item.notes = record["notes"] as? String ?? item.notes
        item.categoryRaw = record["categoryRaw"] as? String ?? item.categoryRaw
        if hearts {
            item.chrisHearted = CloudKitValues.flag(record["chrisHearted"])
            item.deenaHearted = CloudKitValues.flag(record["deenaHearted"])
        }
        item.isDone = CloudKitValues.flag(record["isDone"])
        item.sortOrder = CloudKitValues.intValue(record["sortOrder"]) ?? item.sortOrder
        item.createdAt = record["createdAt"] as? Date ?? item.createdAt
        item.updatedAt = record["updatedAt"] as? Date ?? item.updatedAt
        item.lastEditor = record["lastEditor"] as? String ?? item.lastEditor
        if record["isPublic"] != nil {
            item.isPublic = CloudKitValues.flag(record["isPublic"])
        }
        if let publicItemID = record["publicItemID"] as? String, !publicItemID.isEmpty {
            item.publicItemID = publicItemID
        }
        if let bookingURL = record["bookingURL"] as? String {
            item.bookingURL = bookingURL
        }
        if let bookingLabel = record["bookingLabel"] as? String {
            item.bookingLabel = bookingLabel
        }
        if let asset = record["image"] as? CKAsset, let url = asset.fileURL,
           let data = try? Data(contentsOf: url), data.count < 8_000_000 {
            item.imageData = data
        }
        // Legacy image2 on the item record is superseded by companion extra-*
        // rows. Only fill an empty slot so a stale image2 cannot replace a
        // photo the user just added (looked like "deleted + duplicate").
        if item.extraImageData == nil,
           let asset = record["image2"] as? CKAsset, let url = asset.fileURL,
           let data = try? Data(contentsOf: url), data.count < 8_000_000 {
            item.extraImageData = data
        }
    }

    private func shouldSkipCatchupPush(_ item: TodoItem, existing: CKRecord) -> Bool {
        if RemoteItemApply.shouldRepublishTitle(
            localTitle: item.title,
            remoteTitle: existing["title"] as? String
        ) {
            return false
        }
        // Local photos that never made it up must still push — skipping left
        // partners with text-only / missing tiles.
        let remoteHasPhoto = (existing["image"] as? CKAsset) != nil
            || (existing["image2"] as? CKAsset) != nil
        if item.hasAnyPhotos, !remoteHasPhoto {
            return false
        }
        let remoteUpdated = existing["updatedAt"] as? Date ?? .distantPast
        let localUpdated = item.updatedAt ?? item.createdAt
        let remoteSort = CloudKitValues.intValue(existing["sortOrder"])
        // Catch-up used to rewrite the whole row when hearts differed, which
        // clobbered a partner's newer list order with our stale sortOrder.
        if remoteUpdated >= localUpdated,
           let remoteSort,
           remoteSort != item.sortOrder {
            return true
        }
        guard remoteUpdated >= localUpdated else { return false }
        switch PairSession.shared.role {
        case .chris:
            return CloudKitValues.flag(existing["chrisHearted"]) == item.chrisHearted
        case .deena:
            return CloudKitValues.flag(existing["deenaHearted"]) == item.deenaHearted
        case nil:
            return true
        }
    }

    /// Read-modify-write the shared pair record with optimistic concurrency so a
    /// simultaneous update from the partner device cannot clobber our change
    /// (which used to drop freshly-added item IDs from the catalog and make new
    /// entries disappear). `mutate` returns true when it changed the record.
    private func mutatePairRecord(_ mutate: @escaping (CKRecord) -> Bool) async throws {
        guard let pairID = PairSession.shared.pairID else { return }
        let recordID = CKRecord.ID(recordName: "pair-\(pairID)")
        var attempt = 0
        while true {
            let record = try await database.record(for: recordID)
            guard mutate(record) else { return }
            do {
                let outcome = try await database.modifyRecords(
                    saving: [record],
                    deleting: [],
                    savePolicy: .ifServerRecordUnchanged
                )
                if case .failure(let error)? = outcome.saveResults[record.recordID] {
                    throw error
                }
                return
            } catch let error as CKError where error.code == .serverRecordChanged && attempt < 5 {
                attempt += 1
                continue
            }
        }
    }

    private func registerItemIDs(_ itemIDs: [String], retries: Int = 1) async throws {
        let blocked = Set(DeletedItemLedger.ids(pairID: PairSession.shared.pairID))
        let allowed = itemIDs.filter { !blocked.contains($0) && CloudKitValues.markedDeletedID($0) == nil }
        guard !allowed.isEmpty else { return }
        // Rethrow so upload can surface catalog failures. Callers that must not
        // fail (heal / reorder) use try?. Pull still accepts push-hint and
        // provisional uncatalogued adds when this write races or is rejected.
        var attempt = 0
        var lastError: Error?
        let maxAttempts = max(1, retries)
        while attempt < maxAttempts {
            do {
                try await mutatePairRecord { record in
                    let merged = CloudKitValues.mergedItemIDs(record["itemIDs"] as? String, allowed)
                    guard merged != (record["itemIDs"] as? String ?? "") else { return false }
                    record["itemIDs"] = merged
                    return true
                }
                return
            } catch {
                lastError = error
                attempt += 1
                if attempt < maxAttempts {
                    try? await Task.sleep(nanoseconds: UInt64(250_000_000 * attempt))
                }
            }
        }
        if let lastError { throw lastError }
    }

    /// Remember a delete inside `itemIDs` (`x:<uuid>`), which Production CloudKit
    /// already accepts. Saved apart from `deletedIDs` so a schema rejection of
    /// that newer field cannot roll back the mark.
    private func markCatalogDeleted(_ ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try await mutatePairRecord { record in
            let updated = CloudKitValues.markDeleted(record["itemIDs"] as? String, ids: ids)
            guard updated != (record["itemIDs"] as? String ?? "") else { return false }
            record["itemIDs"] = updated
            return true
        }
    }

    /// Drop local rows this phone already deleted, including a copy of the same
    /// YouTube link that came back under a new id.
    private func dropLedgerMatches(in modelContext: ModelContext, pairID: String?) {
        guard let pairID, !pairID.isEmpty else { return }
        var didDelete = false
        for item in ItemStore.items(forPair: pairID, in: modelContext) {
            let idHit = DeletedItemLedger.contains(pairID: pairID, id: item.id.uuidString)
            let urlHit = DeletedItemLedger.containsURL(pairID: pairID, urlString: item.urlString)
            guard idHit || urlHit else { continue }
            if urlHit {
                DeletedItemLedger.record(pairID: pairID, id: item.id, urlString: item.urlString)
            }
            modelContext.delete(item)
            didDelete = true
        }
        if didDelete {
            try? modelContext.save()
        }
    }

    private func subscribe() async throws {
        guard let pairID = PairSession.shared.pairID,
              let myRole = PairSession.shared.role else { return }
        let partnerRole = myRole == .chris ? PairRole.deena.rawValue : PairRole.chris.rawValue
        let prefix = pairID.prefix(8)
        // v6: alert only for partner edits — v5's last-resort pairID predicate
        // made BOTH phones banner on every local save.
        let alertID = "todo42-alert-v6-\(prefix)-\(myRole.rawValue)"
        let silentID = "todo42-silent-v6-\(prefix)-\(myRole.rawValue)"

        let migrateKey = "todo42.pushSub.v6.\(prefix)"
        if !UserDefaults.standard.bool(forKey: migrateKey) {
            for oldID in [
                "todo42-tditem-\(prefix)",
                "todo42-tditem-all",
                "todo42-alert-\(prefix)-\(myRole.rawValue)",
                "todo42-alert-v4-\(prefix)-\(myRole.rawValue)",
                "todo42-silent-v4-\(prefix)-\(myRole.rawValue)",
                "todo42-alert-v5-\(prefix)-\(myRole.rawValue)",
                "todo42-silent-v5-\(prefix)-\(myRole.rawValue)",
            ] {
                try? await database.deleteSubscription(withID: oldID)
            }
            UserDefaults.standard.set(true, forKey: migrateKey)
        }

        let silentInfo = CKSubscription.NotificationInfo()
        silentInfo.shouldSendContentAvailable = true
        silentInfo.shouldBadge = false
        // Silent wake on any pair change (for pull). No lock-screen banner.
        let silent = CKQuerySubscription(
            recordType: "TDItem",
            predicate: NSPredicate(format: "pairID == %@", pairID),
            subscriptionID: silentID,
            options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion]
        )
        silent.notificationInfo = silentInfo
        do {
            _ = try await database.save(silent)
        } catch {
            try? await database.deleteSubscription(withID: silentID)
            try? await database.save(silent)
        }

        // Visible banners: partner edits only. Never fall back to pairID-only —
        // that notified the sender too.
        let notifyKinds = ["add", "heart", "edit", "reorder", "delete"]
        let predicates = [
            NSPredicate(format: "pairID == %@ AND lastEditor == %@ AND notifyKind IN %@", pairID, partnerRole, notifyKinds),
            NSPredicate(format: "pairID == %@ AND lastEditor == %@", pairID, partnerRole),
        ]
        for predicate in predicates {
            let subscription = CKQuerySubscription(
                recordType: "TDItem",
                predicate: predicate,
                subscriptionID: alertID,
                options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion]
            )
            subscription.notificationInfo = Self.alertNotificationInfo()
            do {
                _ = try await database.save(subscription)
                return
            } catch {
                try? await database.deleteSubscription(withID: alertID)
                if let _ = try? await database.save(subscription) {
                    return
                }
                continue
            }
        }
    }

    private static func alertNotificationInfo() -> CKSubscription.NotificationInfo {
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        info.shouldBadge = false
        info.soundName = "default"
        info.title = "Save 4 Two"
        info.alertBody = "Your list was updated"
        return info
    }

    private static func pushBody(kind: String, title: String) -> String {
        let who = PairSession.shared.myHeartLabel
        let item = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = item.isEmpty ? "an item" : item
        switch kind {
        case "heart": return "\(who) hearted \(label)"
        case "add": return "\(who) added \(label)"
        case "reorder": return "\(who) reordered the list"
        case "delete": return "\(who) removed \(label)"
        default: return "\(who) updated \(label)"
        }
    }

    private func requestNotifications() async throws {
        let center = UNUserNotificationCenter.current()
        _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        UIApplication.shared.registerForRemoteNotifications()
    }

    private func ensureiCloud() async throws {
        let status = try await container.accountStatus()
        guard status == .available else {
            throw SyncError.message("Sign in to iCloud on this iPhone (Settings → Apple Account → iCloud) so the lists can sync.")
        }
    }

    private func notifyRemoved(_ record: CKRecord) {
        guard recordKind(record) == .listItem else { return }
        let editor = record["lastEditor"] as? String ?? ""
        guard editor != PairSession.shared.role?.rawValue else { return }
        let who = PairSession.shared.displayName(forEditor: editor)
        let title = record["title"] as? String ?? "an item"
        announce(record, kind: "delete", title: "\(who) removed an item", body: title)
    }

    private func notifyNew(_ record: CKRecord) {
        guard recordKind(record) == .listItem else { return }
        let editor = record["lastEditor"] as? String ?? ""
        guard editor != PairSession.shared.role?.rawValue else { return }
        let who = PairSession.shared.displayName(forEditor: editor)
        let title = record["title"] as? String ?? "an item"
        announce(record, kind: "add", title: "\(who) added an item", body: title)
    }

    private func notifyUpdate(_ record: CKRecord, heartChanged: Bool, sortChanged: Bool) {
        let title = record["title"] as? String ?? "an item"
        if heartChanged {
            let who = PairSession.shared.partnerHeartLabel
            announce(record, kind: "heart", title: "\(who) hearted an item", body: title)
            return
        }
        let editor = record["lastEditor"] as? String ?? ""
        guard editor != PairSession.shared.role?.rawValue else { return }
        let who = PairSession.shared.displayName(forEditor: editor)
        let kind = (record["notifyKind"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        // A later heart/photo/catch-up used to leave notifyKind=reorder on the
        // row. Polls then announced "reordered the list" even though the order
        // was unchanged.
        if kind == "reorder" {
            guard RemoteItemApply.shouldAnnounceReorder(notifyKind: kind, sortChanged: sortChanged) else { return }
            announce(record, kind: "reorder", title: "\(who) reordered the list", body: title)
            return
        }
        guard PartnerNotice.banners(kind: kind) else { return }
        announce(record, kind: kind, title: "\(who) updated an item", body: title)
    }

    /// Foreground-only banner. The same CloudKit save must not banner again on
    /// the next poll; a closed app still gets the CloudKit lock-screen push.
    private func announce(_ record: CKRecord, kind: String, title: String, body: String) {
        guard PartnerNotice.banners(kind: kind) else { return }
        guard UIApplication.shared.applicationState == .active else { return }
        guard claimNotice(record, kind: kind) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = .default
        if let itemID = ItemOpenLink.itemID(fromRecordName: record.recordID.recordName) {
            let link = ItemOpenLink.url(itemID: itemID).absoluteString
            content.body = "\(body)\n\(link)"
            content.userInfo = [
                "itemID": itemID.uuidString,
                "link": link,
            ]
        } else {
            content.body = body
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func ensureHiddenPublicPair(modelContext: ModelContext? = nil) async {
        guard let privateID = PairSession.shared.pairID else { return }
        await enqueue {
            do {
                try await self.ensureiCloud()
                PairSession.shared.statusMessage = "Publishing public list…"
                _ = try await self.bootstrapHiddenPublicPair(privatePairID: privateID)
                if let modelContext {
                    await self.publishAllPublicItems(in: modelContext, privatePairID: privateID)
                }
                await self.pushCreatorHandleIfNeeded()
                PairSession.shared.statusMessage = ""
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
    }

    func setItemPublic(_ item: TodoItem, isPublic: Bool) {
        item.isPublic = isPublic
        if let privateID = PairSession.shared.pairID, isPublic {
            item.publicItemID = PublicPairIdentity.cloneItemID(
                original: item.id,
                privatePairID: privateID
            ).uuidString
        }
        PairSession.shared.noteLocalEdit(item, kind: "edit")
    }

    /// Copy heart / Done onto an existing public clone so the web `?view=` page
    /// updates. Does not create records or write optional schema fields.
    private func mirrorPublicHearts(_ item: TodoItem) async {
        guard let privateID = PairSession.shared.pairID else { return }
        let publicID = PublicPairIdentity.pairID(for: privateID)
        let cloneID = PublicPairIdentity.cloneItemID(original: item.id, privatePairID: privateID)
        let recordID = CKRecord.ID(recordName: "item-\(cloneID.uuidString)")
        if let record = try? await database.record(for: recordID) {
            let remotePair = (record["pairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !remotePair.isEmpty, remotePair != publicID { return }
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
            record["isDone"] = item.isDone ? 1 : 0
            record["updatedAt"] = item.updatedAt ?? Date()
            record["lastEditor"] = item.lastEditor
            try? await saveOverwriting(record)
            return
        }
        try? await pushPublicClone(item, includePhotos: false)
    }

    private func syncPublicMirror(for item: TodoItem, heartsOnly: Bool) async {
        guard let privateID = PairSession.shared.pairID, !privateID.isEmpty else { return }
        if PublicPairIdentity.isHiddenPublicPair(item.pairID, privatePairID: privateID) {
            return
        }
        if item.isPublic {
            do {
                try await pushPublicClone(item, includePhotos: true)
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        } else if !item.publicItemID.isEmpty {
            await removePublicClone(originalID: item.id)
            item.publicItemID = ""
        }
    }

    private func bootstrapHiddenPublicPair(privatePairID: String) async throws -> (pairID: String, code: String) {
        let publicID = PublicPairIdentity.pairID(for: privatePairID)
        let pairRecordID = CKRecord.ID(recordName: "pair-\(publicID)")
        if (try? await database.record(for: pairRecordID)) == nil {
            let created = CKRecord(recordType: "TDPair", recordID: pairRecordID)
            created["itemIDs"] = ""
            created["createdAt"] = Date()
            created["hostName"] = PairSession.shared.hostName
            created["guestName"] = PairSession.shared.guestName
            try await saveOverwriting(created)
        }
        let code = try await resolvePublicInviteCode(privatePairID: privatePairID, publicPairID: publicID)
        PublicPairIdentity.storeInviteCode(code, for: privatePairID)
        PublicPairIdentity.markBootstrappedPublicPair(for: privatePairID)
        await copyPublicPairNames(toPairID: publicID)
        await copyCategoryTitles(toPairID: publicID)
        return (publicID, code)
    }

    /// Web subtitle reads public-pair hostName / guestName. Copy the Add names
    /// fields onto an already-created public pair (create only ran once).
    private func copyPublicPairNames(toPairID pairID: String) async {
        var host = PairSession.shared.hostName
        var guest = PairSession.shared.guestName
        if host.isEmpty { host = PairSession.shared.trimmedMyName }
        if guest.isEmpty { guest = PairSession.shared.trimmedPartnerName }
        if host.isEmpty || guest.isEmpty, let privateID = PairSession.shared.pairID {
            if let privatePair = try? await database.record(
                for: CKRecord.ID(recordName: "pair-\(privateID)")
            ) {
                let remoteHost = (privatePair["hostName"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let remoteGuest = (privatePair["guestName"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if host.isEmpty { host = remoteHost }
                if guest.isEmpty { guest = remoteGuest }
            }
        }
        if host.caseInsensitiveCompare("Public list") == .orderedSame { host = "" }
        if guest.caseInsensitiveCompare("Public list") == .orderedSame { guest = "" }
        guard !host.isEmpty || !guest.isEmpty else { return }
        let recordID = CKRecord.ID(recordName: "pair-\(pairID)")
        guard let record = try? await database.record(for: recordID) else { return }
        if !host.isEmpty { record["hostName"] = host }
        if !guest.isEmpty { record["guestName"] = guest }
        try? await saveOverwriting(record)
    }

    /// Web `?view=` reads this pair. Renamed tabs (a “new category”) live in
    /// `categoryTitlesJSON` on the private pair only unless we copy them here.
    private func copyCategoryTitles(toPairID pairID: String) async {
        let json = CategoryNames.shared.payloadJSON()
        guard !json.isEmpty else { return }
        let recordID = CKRecord.ID(recordName: "pair-\(pairID)")
        guard let record = try? await database.record(for: recordID) else { return }
        record[CategoryNames.cloudField] = json
        do {
            let outcome = try await database.modifyRecords(
                saving: [record],
                deleting: [],
                savePolicy: .changedKeys
            )
            if case .failure? = outcome.saveResults[record.recordID] {
                return
            }
        } catch {
            // Production may reject the optional titles field.
        }
    }

    private func resolvePublicInviteCode(privatePairID: String, publicPairID: String) async throws -> String {
        if let stored = PublicPairIdentity.storedInviteCode(for: privatePairID),
           await publicCodeRecordPointsToPair(stored, publicPairID: publicPairID) {
            return stored
        }
        for salt in 0..<3 {
            let code = PublicPairIdentity.inviteCode(for: privatePairID, salt: salt)
            if await publicCodeRecordPointsToPair(code, publicPairID: publicPairID) {
                return code
            }
            if await publicCodeRecordExists(code) { continue }
            try await savePublicCodeRecord(code, publicPairID: publicPairID)
            return code
        }
        throw SyncError.message("Couldn't create the public list link. Try Force sync, then open Pair again.")
    }

    private func publicCodeRecordExists(_ code: String) async -> Bool {
        let id = CKRecord.ID(recordName: "code-\(code)")
        return (try? await database.record(for: id)) != nil
    }

    private func publicCodeRecordPointsToPair(_ code: String, publicPairID: String) async -> Bool {
        let id = CKRecord.ID(recordName: "code-\(code)")
        guard let existing = try? await database.record(for: id) else { return false }
        let owner = (existing["pairID"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return owner.caseInsensitiveCompare(publicPairID) == .orderedSame
    }

    private func savePublicCodeRecord(_ code: String, publicPairID: String) async throws {
        let record = CKRecord(recordType: "TDPairCode", recordID: CKRecord.ID(recordName: "code-\(code)"))
        record["pairID"] = publicPairID
        record["createdAt"] = Date()
        let outcome = try await database.modifyRecords(
            saving: [record],
            deleting: [],
            savePolicy: .allKeys
        )
        if case .failure(let error)? = outcome.saveResults[record.recordID] {
            throw error
        }
        guard await publicCodeRecordPointsToPair(code, publicPairID: publicPairID) else {
            throw SyncError.message("Public list code did not save. Open Pair and try again.")
        }
    }

    private func publishAllPublicItems(in modelContext: ModelContext, privatePairID: String) async {
        let items = ItemStore.items(forPair: privatePairID, in: modelContext, includeUnscoped: false)
            .filter(\.isPublic)
        let publicID = PublicPairIdentity.pairID(for: privatePairID)
        let catalog: Set<String>
        if let pair = try? await database.record(for: CKRecord.ID(recordName: "pair-\(publicID)")) {
            catalog = Set(CloudKitValues.liveItemIDs(in: pair["itemIDs"] as? String).map { $0.uppercased() })
        } else {
            catalog = []
        }
        var cloneIDs: [String] = []
        for item in items {
            let cloneID = PublicPairIdentity.cloneItemID(original: item.id, privatePairID: privatePairID)
            cloneIDs.append(cloneID.uuidString)
            let listed = catalog.contains(cloneID.uuidString.uppercased())
            do {
                // Text + catalog only on Pair open. Re-uploading every photo
                // tripped CloudKit error-rate mitigation and then hearts failed.
                try await pushPublicClone(item, includePhotos: !listed)
            } catch {
                PairSession.shared.statusMessage = Self.friendlyMessage(error)
            }
        }
        // One catalog write for every public clone. Per-item register can lag
        // or fail; the web `?view=` page only lists ids in pair.itemIDs.
        try? await registerPublicCatalog(cloneIDs, onPairID: publicID)
        await copyPublicPairNames(toPairID: publicID)
        await copyCategoryTitles(toPairID: publicID)
    }

    private func pushPublicClone(_ item: TodoItem, heartsOnly: Bool = false, includePhotos: Bool = true) async throws {
        guard let privateID = PairSession.shared.pairID else { return }
        let publicID = try await bootstrapHiddenPublicPair(privatePairID: privateID).pairID
        let cloneID = PublicPairIdentity.cloneItemID(original: item.id, privatePairID: privateID)
        item.publicItemID = cloneID.uuidString
        let recordID = CKRecord.ID(recordName: "item-\(cloneID.uuidString)")
        var record = (try? await database.record(for: recordID))
            ?? CKRecord(recordType: "TDItem", recordID: recordID)
        record["itemID"] = cloneID.uuidString
        record["pairID"] = publicID
        if heartsOnly, record["title"] != nil {
            record["chrisHearted"] = item.chrisHearted ? 1 : 0
            record["deenaHearted"] = item.deenaHearted ? 1 : 0
            record["isDone"] = item.isDone ? 1 : 0
            record["updatedAt"] = item.updatedAt ?? Date()
            record["lastEditor"] = item.lastEditor
            try await saveOverwriting(record)
            try await registerPublicCatalog([cloneID.uuidString], onPairID: publicID)
            return
        }
        record["title"] = item.title
        record["urlString"] = item.urlString ?? ""
        record["notes"] = item.notes
        record["categoryRaw"] = item.categoryRaw
        record["chrisHearted"] = item.chrisHearted ? 1 : 0
        record["deenaHearted"] = item.deenaHearted ? 1 : 0
        record["isDone"] = item.isDone ? 1 : 0
        record["sortOrder"] = item.sortOrder
        record["createdAt"] = item.createdAt
        record["updatedAt"] = item.updatedAt ?? item.createdAt
        record["lastEditor"] = item.lastEditor
        record["bookingURL"] = item.bookingURL
        record["bookingLabel"] = item.bookingLabel
        // Do not use notifyKind "add" — that is a private-list signal. A clone
        // marked add was accepted as a new private item and undid hearts.
        record["notifyKind"] = ""
        try await saveOverwriting(record)
        try await registerPublicCatalog([cloneID.uuidString], onPairID: publicID)
        guard includePhotos else { return }
        if let data = item.imageData, !data.isEmpty {
            do {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(cloneID.uuidString).jpg")
                try data.write(to: url)
                record["image"] = CKAsset(fileURL: url)
                try await saveOverwriting(record)
            } catch {
                // Clone row is listed; photo can retry on the next public save.
            }
        }
        await saveCompanionPhotos(forCloneID: cloneID, from: item, pairID: publicID)
    }

    private func saveCompanionPhotos(forCloneID cloneID: UUID, from item: TodoItem, pairID: String) async {
        for slot in 1...ItemPhotos.maxExtraSlots {
            guard let data = item.extraSlotData(slot) else { continue }
            let suffix = slot == 1 ? "extra" : "extra\(slot)"
            await saveCompanionPhoto(
                data: data,
                recordID: CKRecord.ID(recordName: ItemPhotos.recordName(slot: slot, itemID: cloneID)),
                item: item,
                pairID: pairID,
                sortOrder: -slot,
                fileSuffix: "\(cloneID.uuidString)-\(suffix)",
                ownerItemID: cloneID
            )
        }
    }

    private func removePublicClone(originalID: UUID) async {
        guard let privateID = PairSession.shared.pairID else { return }
        let publicID = PublicPairIdentity.pairID(for: privateID)
        let cloneID = PublicPairIdentity.cloneItemID(original: originalID, privatePairID: privateID)
        try? await markCatalogDeleted([cloneID.uuidString], onPairID: publicID)
        let recordID = CKRecord.ID(recordName: "item-\(cloneID.uuidString)")
        if let existing = try? await database.record(for: recordID) {
            existing["notifyKind"] = "delete"
            existing["title"] = ""
            existing["pairID"] = publicID
            existing["itemID"] = cloneID.uuidString
            try? await saveOverwriting(existing)
        }
        // Do not delete extra-* clones that may never have existed — each
        // unknownItem feeds CloudKit error-rate mitigation.
    }

    private func reconcilePublicFlags(in modelContext: ModelContext, privatePairID: String) async {
        guard PublicPairIdentity.hasBootstrappedPublicPair(for: privatePairID) else { return }
        let publicID = PublicPairIdentity.pairID(for: privatePairID)
        guard let publicPair = try? await database.record(for: CKRecord.ID(recordName: "pair-\(publicID)")) else { return }
        let live = Set(CloudKitValues.liveItemIDs(in: publicPair["itemIDs"] as? String).map { $0.uppercased() })
        for item in ItemStore.items(forPair: privatePairID, in: modelContext, includeUnscoped: false) {
            let cloneID = PublicPairIdentity.cloneItemID(original: item.id, privatePairID: privatePairID)
            let listed = live.contains(cloneID.uuidString.uppercased())
            if listed {
                item.isPublic = true
                item.publicItemID = cloneID.uuidString
            }
            // Do not clear isPublic when the catalog lags. That undid Make
            // public and left new clones off the web list.
        }
        try? modelContext.save()
    }

    private func registerItemIDs(_ itemIDs: [String], onPairID pairID: String) async throws {
        try await registerPublicCatalog(itemIDs, onPairID: pairID)
    }

    /// Web `?view=` loads pair.itemIDs. Production pairID queries often return
    /// nothing, so a clone that is not in this catalog is invisible on the web.
    private func registerPublicCatalog(_ itemIDs: [String], onPairID pairID: String) async throws {
        let allowed = itemIDs.filter { !$0.isEmpty && CloudKitValues.markedDeletedID($0) == nil }
        guard !allowed.isEmpty else { return }
        do {
            try await mutatePairRecord(pairID: pairID) { record in
                let merged = CloudKitValues.mergedItemIDs(record["itemIDs"] as? String, allowed)
                guard merged != (record["itemIDs"] as? String ?? "") else { return false }
                record["itemIDs"] = merged
                return true
            }
        } catch {
            let recordID = CKRecord.ID(recordName: "pair-\(pairID)")
            guard let record = try? await database.record(for: recordID) else { throw error }
            record["itemIDs"] = CloudKitValues.mergedItemIDs(record["itemIDs"] as? String, allowed)
            do {
                try await saveOverwriting(record)
            } catch {
                let outcome = try await database.modifyRecords(
                    saving: [record],
                    deleting: [],
                    savePolicy: .allKeys
                )
                if case .failure(let saveError)? = outcome.saveResults[record.recordID] {
                    throw saveError
                }
            }
        }
    }

    private func markCatalogDeleted(_ ids: [String], onPairID pairID: String) async throws {
        guard !ids.isEmpty else { return }
        try await mutatePairRecord(pairID: pairID) { record in
            let updated = CloudKitValues.markDeleted(record["itemIDs"] as? String, ids: ids)
            guard updated != (record["itemIDs"] as? String ?? "") else { return false }
            record["itemIDs"] = updated
            return true
        }
    }

    private func mutatePairRecord(pairID: String, _ mutate: @escaping (CKRecord) -> Bool) async throws {
        let recordID = CKRecord.ID(recordName: "pair-\(pairID)")
        var attempt = 0
        while true {
            let record = try await database.record(for: recordID)
            guard mutate(record) else { return }
            do {
                let outcome = try await database.modifyRecords(
                    saving: [record],
                    deleting: [],
                    savePolicy: .ifServerRecordUnchanged
                )
                if case .failure(let error)? = outcome.saveResults[record.recordID] {
                    throw error
                }
                return
            } catch let error as CKError where error.code == .serverRecordChanged && attempt < 5 {
                attempt += 1
                continue
            }
        }
    }

    private func claimNotice(_ record: CKRecord, kind: String) -> Bool {
        if !noticeLogLoaded {
            noticeLogLoaded = true
            let stored = UserDefaults.standard.stringArray(forKey: Self.noticeLogKey) ?? []
            noticeLog = PartnerNotice.Log(keys: stored)
        }
        let key = PartnerNotice.eventKey(
            recordName: record.recordID.recordName,
            changeTag: record.recordChangeTag,
            updatedAt: record["updatedAt"] as? Date,
            kind: kind
        )
        guard noticeLog.shouldPost(key) else { return false }
        UserDefaults.standard.set(noticeLog.keys, forKey: Self.noticeLogKey)
        return true
    }

    func claimCreatorHandle(_ raw: String) async throws {
        try await ensureiCloud()
        let handle = CreatorHandle.normalize(raw)
        guard CreatorHandle.isValid(handle), let recordName = CreatorHandle.recordName(for: handle) else {
            throw SyncError.message("Use letters, numbers, dots, underscores, or hyphens. 2–30 characters.")
        }
        if PairSession.shared.pairID == nil {
            _ = try await createInvite()
        }
        guard let privateID = PairSession.shared.pairID else {
            throw SyncError.message("Couldn't start a public page. Try again.")
        }
        let publicID = try await bootstrapHiddenPublicPair(privatePairID: privateID).pairID
        let recordID = CKRecord.ID(recordName: recordName)
        if let existing = try? await database.record(for: recordID) {
            let owner = (existing["publicPairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !owner.isEmpty, owner.caseInsensitiveCompare(publicID) != .orderedSame {
                throw SyncError.message("@\(handle) is already taken.")
            }
        }
        let previous = CreatorHandle.normalize(PairSession.shared.creatorHandle)
        try await writeCreatorHandleRecord(handle: handle, publicPairID: publicID, privatePairID: privateID)
        if !previous.isEmpty, previous != handle,
           let oldName = CreatorHandle.recordName(for: previous) {
            await releaseCreatorHandleIfOwned(recordName: oldName, publicPairID: publicID)
        }
        PairSession.shared.creatorHandle = handle
        PairSession.shared.persistCreatorProfile()
        PairSession.shared.persistLocal()
    }

    func saveCreatorAffiliateFields() async {
        guard let privateID = PairSession.shared.pairID else { return }
        PairSession.shared.persistCreatorProfile()
        let handle = CreatorHandle.normalize(PairSession.shared.creatorHandle)
        guard !handle.isEmpty else { return }
        let publicID = PublicPairIdentity.pairID(for: privateID)
        try? await writeCreatorHandleRecord(handle: handle, publicPairID: publicID, privatePairID: privateID)
    }

    private func pushCreatorHandleIfNeeded() async {
        let handle = CreatorHandle.normalize(PairSession.shared.creatorHandle)
        guard !handle.isEmpty, let privateID = PairSession.shared.pairID else { return }
        let publicID = PublicPairIdentity.pairID(for: privateID)
        try? await writeCreatorHandleRecord(handle: handle, publicPairID: publicID, privatePairID: privateID)
    }

    private func writeCreatorHandleRecord(handle: String, publicPairID: String, privatePairID: String) async throws {
        guard let recordName = CreatorHandle.recordName(for: handle) else { return }
        let recordID = CKRecord.ID(recordName: recordName)
        var record = (try? await database.record(for: recordID))
            ?? CKRecord(recordType: "TDCreatorHandle", recordID: recordID)
        record["handle"] = handle
        record["publicPairID"] = publicPairID
        record["publicInviteCode"] = PublicPairIdentity.storedInviteCode(for: privatePairID) ?? ""
        let display = PublicPairIdentity.namesTitle(
            myName: PairSession.shared.trimmedMyName,
            partnerName: PairSession.shared.trimmedPartnerName
        )
        record["displayName"] = display.isEmpty ? handle : display
        record["stay22AID"] = PairSession.shared.stay22AID.trimmingCharacters(in: .whitespacesAndNewlines)
        record["amazonTag"] = PairSession.shared.amazonTag.trimmingCharacters(in: .whitespacesAndNewlines)
        try await saveOverwriting(record)
    }

    private func releaseCreatorHandleIfOwned(recordName: String, publicPairID: String) async {
        let recordID = CKRecord.ID(recordName: recordName)
        guard let existing = try? await database.record(for: recordID) else { return }
        let owner = (existing["publicPairID"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard owner.caseInsensitiveCompare(publicPairID) == .orderedSame else { return }
        try? await database.deleteRecord(withID: recordID)
    }

    func fetchPublicSpot(_ link: SaveInboundLink) async throws -> PublicSpot {
        try await ensureiCloud()
        var publicPairID = link.pairID
        var handle = CreatorHandle.normalize(link.handle)
        if !handle.isEmpty, let recordName = CreatorHandle.recordName(for: handle) {
            guard let record = try? await database.record(for: CKRecord.ID(recordName: recordName)) else {
                throw SyncError.message("No public page for @\(handle).")
            }
            publicPairID = (record["publicPairID"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if handle.isEmpty {
                handle = (record["handle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard !publicPairID.isEmpty else {
            throw SyncError.message("That save link is missing a public list.")
        }
        let itemID = link.itemID.replacingOccurrences(of: "^item-", with: "", options: .regularExpression)
        let recordID = CKRecord.ID(recordName: "item-\(itemID)")
        guard let item = try? await database.record(for: recordID) else {
            throw SyncError.message("That spot was not found.")
        }
        let remotePair = (item["pairID"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !remotePair.isEmpty, remotePair.caseInsensitiveCompare(publicPairID) != .orderedSame {
            throw SyncError.message("That spot was not found on this public list.")
        }
        var imageData: Data?
        if let asset = item["image"] as? CKAsset, let url = asset.fileURL,
           let data = try? Data(contentsOf: url), data.count < 8_000_000 {
            imageData = data
        }
        return PublicSpot(
            id: itemID,
            title: (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            notes: item["notes"] as? String ?? "",
            categoryRaw: item["categoryRaw"] as? String ?? "places",
            urlString: item["urlString"] as? String ?? "",
            bookingURL: item["bookingURL"] as? String ?? "",
            bookingLabel: item["bookingLabel"] as? String ?? "",
            imageData: imageData,
            handle: handle,
            publicPairID: publicPairID
        )
    }

    func savePublicSpotToMyList(_ spot: PublicSpot, modelContext: ModelContext) async throws {
        if PairSession.shared.pairID == nil {
            _ = try await createInvite()
        }
        let title = spot.title.isEmpty ? "Saved spot" : spot.title
        let item = TodoItem(
            title: title,
            category: ItemCategory.parse(spot.categoryRaw).first ?? .places,
            categories: ItemCategory.parse(spot.categoryRaw),
            urlString: spot.urlString.isEmpty ? nil : BookingLinkBuilder.withoutForeignAffiliate(spot.urlString),
            imageData: spot.imageData,
            notes: spot.notes,
            pairID: PairSession.shared.pairID
        )
        item.bookingURL = BookingLinkBuilder.withoutForeignAffiliate(spot.bookingURL)
        item.bookingLabel = spot.bookingLabel
        modelContext.insert(item)
        try? modelContext.save()
        PairSession.shared.noteLocalEdit(item, kind: "add")
    }
}

enum SyncError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}
