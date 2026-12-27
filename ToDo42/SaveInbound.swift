import Foundation
import SwiftUI
import SwiftData
import UIKit

/// Universal Link / custom-scheme exact-spot handoff:
/// `https://app.save4two.com/save?handle=<h>&item=<id>`
/// `https://app.save4two.com/save?pair=<p>&item=<id>`
/// `save4two://save?...`
struct SaveInboundLink: Equatable, Identifiable, Hashable {
    var handle: String
    var pairID: String
    var itemID: String
    var id: String { "\(handle)|\(pairID)|\(itemID)" }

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

struct PublicSpot: Identifiable {
    var id: String
    var title: String
    var notes: String
    var categoryRaw: String
    var urlString: String
    var bookingURL: String
    var bookingLabel: String
    var imageData: Data?
    var handle: String
    var publicPairID: String

    var categoryTitle: String {
        ItemCategory.parse(categoryRaw).first?.defaultTitle ?? "Save4Two"
    }
}

struct SaveInboundSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    let link: SaveInboundLink
    @State private var spot: PublicSpot?
    @State private var errorText = ""
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading {
                        ProgressView("Loading spot…")
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 40)
                    } else if let spot {
                        if let data = spot.imageData, let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .frame(height: 220)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        Text(spot.categoryTitle.uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Palette.brandBlue(colorScheme))
                        Text(spot.title)
                            .font(.title2.bold())
                        if !spot.notes.isEmpty {
                            Text(spot.notes)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if !spot.handle.isEmpty {
                            Text("From @\(spot.handle)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await saveToList() }
                        } label: {
                            HStack {
                                if isSaving { ProgressView().controlSize(.small) }
                                Text(saved ? "Saved to your list" : "Save to my list")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(.white)
                            .background(Palette.brandBlue(colorScheme), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving || saved)
                    } else {
                        Text(errorText.isEmpty ? "That spot was not found." : errorText)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .padding(.top, 24)
                    }
                }
                .padding(20)
            }
            .background { AppCanvasBackground().ignoresSafeArea() }
            .navigationTitle("Save4Two")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task { await load() }
        }
        .tint(Palette.brandBlue(colorScheme))
    }

    private func load() async {
        isLoading = true
        errorText = ""
        do {
            spot = try await CloudSync.shared.fetchPublicSpot(link)
        } catch {
            errorText = error.localizedDescription
            spot = nil
        }
        isLoading = false
    }

    private func saveToList() async {
        guard let spot, !saved else { return }
        isSaving = true
        do {
            try await CloudSync.shared.savePublicSpotToMyList(spot, modelContext: modelContext)
            saved = true
        } catch {
            errorText = error.localizedDescription
        }
        isSaving = false
    }
}
