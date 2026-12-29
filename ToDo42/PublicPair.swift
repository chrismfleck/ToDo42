import CryptoKit
import Foundation
import SwiftUI

/// Option A: a hidden CloudKit pair that only holds clones of items marked public.
/// Record names are derived from the private pair / item ids so both phones compute
/// the same public pair, invite code, and clone ids without new schema fields.
enum PublicPairIdentity {
    static let viewBase = "https://app.save4two.com/"
    private static let codeDefaultsPrefix = "todo42.publicInviteCode."
    private static let bootstrappedPrefix = "todo42.publicPairBootstrapped."

    static func pairID(for privatePairID: String) -> String {
        uuid5(name: "save4two.public.pair.\(privatePairID.lowercased())").uuidString
    }

    static func cloneItemID(original: UUID, privatePairID: String) -> UUID {
        uuid5(name: "save4two.public.item.\(privatePairID.lowercased()).\(original.uuidString.uppercased())")
    }

    static func inviteCode(for privatePairID: String, salt: Int = 0) -> String {
        let digest = SHA256.hash(data: Data("save4two.public.code.\(salt).\(privatePairID.lowercased())".utf8))
        let bytes = Array(digest)
        var n: UInt64 = 0
        for i in 0..<8 {
            n = (n << 8) | UInt64(bytes[i])
        }
        return String(format: "%06d", n % 1_000_000)
    }

    static func isHiddenPublicPair(_ id: String, privatePairID: String?) -> Bool {
        guard let privatePairID, !privatePairID.isEmpty, !id.isEmpty else { return false }
        return id.caseInsensitiveCompare(pairID(for: privatePairID)) == .orderedSame
    }

    static func isHiddenPublicPair(_ id: String, knownPrivatePairIDs: [String]) -> Bool {
        knownPrivatePairIDs.contains { isHiddenPublicPair(id, privatePairID: $0) }
    }

    static func storedInviteCode(for privatePairID: String) -> String? {
        let value = UserDefaults.standard.string(forKey: codeDefaultsPrefix + privatePairID)
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.count == 6 ? trimmed : nil
    }

    static func storeInviteCode(_ code: String, for privatePairID: String) {
        UserDefaults.standard.set(code, forKey: codeDefaultsPrefix + privatePairID)
    }

    static func hasBootstrappedPublicPair(for privatePairID: String) -> Bool {
        UserDefaults.standard.bool(forKey: bootstrappedPrefix + privatePairID)
    }

    static func markBootstrappedPublicPair(for privatePairID: String) {
        UserDefaults.standard.set(true, forKey: bootstrappedPrefix + privatePairID)
    }

    static func namesTitle(myName: String, partnerName: String) -> String {
        [myName, partnerName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " & ")
    }

    static func creatorURL(handle: String) -> URL? {
        CreatorHandle.pageURL(for: handle)
    }

    static func viewURL(code: String, namesTitle: String = "") -> URL? {
        var comps = URLComponents(string: viewBase)
        var items = [URLQueryItem(name: "view", value: code)]
        let title = namesTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            items.append(URLQueryItem(name: "title", value: title))
        }
        comps?.queryItems = items
        return comps?.url
    }

    private static func uuid5(name: String) -> UUID {
        let digest = SHA256.hash(data: Data(name.utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

struct MakePublicButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let isPublic: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: isPublic ? "lock.fill" : "globe")
                    .font(.system(size: 20, weight: .semibold))
                Text(isPublic ? "Make private" : "Make public")
                    .font(.headline)
            }
            .foregroundStyle(Palette.brandBlue(colorScheme))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .appCard(cornerRadius: 12, scheme: colorScheme)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPublic ? "Make private" : "Make public")
        .accessibilityHint(
            isPublic
                ? "Removes this item from the public web list"
                : "Copies this item to the public web list"
        )
    }
}

struct MemoriesHeading: View {
    var body: some View {
        VStack(spacing: 10) {
            Rectangle()
                .fill(Color.white.opacity(0.38))
                .frame(height: 1)
                .padding(.horizontal, 8)
            Text("Memories")
                .font(.custom("SnellRoundhand-Bold", size: 44))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}
