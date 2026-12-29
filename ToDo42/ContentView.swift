import SwiftUI
import SwiftData
import UIKit
import PhotosUI

/// Home wordmark. The item-page title is separate so the logo can stay large.
private enum TitleMark {
    static let size: CGFloat = 26 * 1.15
    /// title-wordmark.png is 895×240, but the script only occupies 192px of that height.
    static let wordmarkHeight: CGFloat = size / (192.0 / 240.0)
    static let wordmarkWidth: CGFloat = wordmarkHeight * (895.0 / 240.0)
}

/// Item-page title: smaller than the home wordmark, larger than the notes (16pt).
private enum ItemTitleFont {
    static let size: CGFloat = 22
}

enum Palette {
    static func isDark(_ scheme: ColorScheme) -> Bool {
        scheme == .dark || UITraitCollection.current.userInterfaceStyle == .dark
    }

    static func brandBlue(_ scheme: ColorScheme) -> Color {
        isDark(scheme)
            ? Color(red: 0.45, green: 0.66, blue: 1.0)
            : Color(red: 0.14, green: 0.42, blue: 0.92)
    }

    static func canvas(_ scheme: ColorScheme) -> Color {
        isDark(scheme) ? .black : Color(red: 0.93, green: 0.96, blue: 1.0)
    }

    static func card(_ scheme: ColorScheme) -> Color {
        isDark(scheme) ? Color.black.opacity(0.72) : Color.white.opacity(0.92)
    }

    static func uiCanvas(_ scheme: ColorScheme) -> UIColor {
        isDark(scheme) ? .black : UIColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 1)
    }
}

/// Full-bleed balcony photo in dark mode; solid canvas in light mode.
struct AppCanvasBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if Palette.isDark(colorScheme) {
                GeometryReader { geo in
                    ZStack {
                        Image("AppBackground")
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                        Color.black.opacity(0.35)
                    }
                }
            } else {
                Palette.canvas(colorScheme)
            }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func appCard(cornerRadius: CGFloat, scheme: ColorScheme) -> some View {
        background(Palette.card(scheme), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Palette.isDark(scheme) ? Color.white.opacity(0.16) : Color.clear, lineWidth: 1)
            }
    }

    func appCanvasBackground() -> some View {
        background { AppCanvasBackground() }
    }
}

private let heartPink = Color(red: 0.92, green: 0.28, blue: 0.45)

struct PairHeartPlusIcon: View {
    /// Match other header chrome circles (`headerGlyphPoint` = 28).
    var size: CGFloat = 28
    /// Ring color — same brand blue as pencil / ? / +.
    var tint: Color
    /// Same ring math as `ChromeCircleIcon` / header chrome (`diameter * 0.054`).
    var lineWidth: CGFloat? = nil

    private var ringWidth: CGFloat {
        lineWidth ?? max(1.0, size * 0.054)
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(tint, lineWidth: ringWidth)
            // Red heart + white plus — same circle diameter as the other chrome icons.
            ZStack(alignment: .top) {
                Image(systemName: "heart.fill")
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(Color(red: 0.90, green: 0.16, blue: 0.22))
                Image(systemName: "plus")
                    .font(.system(size: size * 0.20, weight: .heavy))
                    .foregroundStyle(.white)
                    .offset(y: size * 0.12)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Toolbar circle icons with an explicit ring width (SF Symbol `.circle` weight was not thin enough).
struct ChromeCircleIcon: View {
    var systemName: String
    var diameter: CGFloat = 28
    var tint: Color
    /// Baseline SF ring ≈ 7.2% of diameter; 25% thinner → 5.4%.
    var lineWidth: CGFloat? = nil

    private var ringWidth: CGFloat {
        lineWidth ?? max(1.0, diameter * 0.054)
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(tint, lineWidth: ringWidth)
            Image(systemName: systemName)
                .font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// UIKit-backed icon button so TabView page gestures cannot swallow the tap.
struct ReliableIconButton: UIViewRepresentable {
    var systemName: String
    var tint: Color
    var side: CGFloat = 48
    var pointSize: CGFloat = 22
    var weight: UIImage.SymbolWeight = .semibold
    /// When set, draws `systemName` inside a custom thin circle (not SF `.circle`).
    var chromeDiameter: CGFloat? = nil
    var chromeLineWidth: CGFloat? = nil
    var accessibilityLabel: String
    var action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> UIView {
        let container = HitContainerView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = true
        container.isAccessibilityElement = true
        container.accessibilityTraits = .button

        let imageView = UIImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .center
        imageView.isUserInteractionEnabled = false
        container.addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            container.widthAnchor.constraint(equalToConstant: side),
            container.heightAnchor.constraint(equalToConstant: side),
        ])

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.cancelsTouchesInView = true
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        container.addGestureRecognizer(tap)

        context.coordinator.imageView = imageView
        context.coordinator.container = container
        apply(context: context)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        context.coordinator.action = action
        apply(context: context)
    }

    private func apply(context: Context) {
        guard let imageView = context.coordinator.imageView else { return }
        let color = UIColor(tint)
        if let diameter = chromeDiameter {
            let line = chromeLineWidth ?? max(1, diameter * 0.054)
            imageView.image = Self.chromeImage(
                systemName: systemName,
                diameter: diameter,
                lineWidth: line,
                tint: color
            )
            imageView.tintColor = nil
        } else {
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            imageView.image = UIImage(systemName: systemName, withConfiguration: config)
            imageView.tintColor = color
        }
        context.coordinator.container?.accessibilityLabel = accessibilityLabel
    }

    private static func chromeImage(
        systemName: String,
        diameter: CGFloat,
        lineWidth: CGFloat,
        tint: UIColor
    ) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let inset = lineWidth / 2
            let ring = UIBezierPath(ovalIn: CGRect(
                x: inset,
                y: inset,
                width: diameter - lineWidth,
                height: diameter - lineWidth
            ))
            tint.setStroke()
            ring.lineWidth = lineWidth
            ring.stroke()

            let config = UIImage.SymbolConfiguration(pointSize: diameter * 0.42, weight: .semibold)
            guard let glyph = UIImage(systemName: systemName, withConfiguration: config)?
                .withTintColor(tint, renderingMode: .alwaysOriginal) else { return }
            let glyphSize = glyph.size
            let origin = CGPoint(
                x: (diameter - glyphSize.width) / 2,
                y: (diameter - glyphSize.height) / 2
            )
            glyph.draw(in: CGRect(origin: origin, size: glyphSize))
        }
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        weak var imageView: UIImageView?
        weak var container: UIView?
        private var lastTap = Date.distantPast

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func tapped() {
            let now = Date()
            guard now.timeIntervalSince(lastTap) > 0.28 else { return }
            lastTap = now
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }
    }

    /// Claims the full layout box for hit-testing even when the image is smaller.
    private final class HitContainerView: UIView {
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: -4, dy: -4).contains(point)
        }
    }
}

struct PairHeadButton: View {
    let label: String
    var tint: Color
    var isActive: Bool = true
    var size: CGFloat = 30
    var imageData: Data? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            PairHeadAvatar(label: label, tint: tint, isActive: isActive, size: size, imageData: imageData)
                // Keep the hit box to the avatar so it cannot steal taps from
                // adjacent hearts / Done on the item page.
                .contentShape(Circle())
        }
        .buttonStyle(.borderless)
    }
}

struct PairHeadAvatar: View {
    let label: String
    var tint: Color
    var isActive: Bool = true
    var size: CGFloat = 30
    var imageData: Data? = nil

    private var initials: String {
        let parts = label
            .split(whereSeparator: { $0.isWhitespace })
            .prefix(2)
        let letters = parts.compactMap { $0.first.map(String.init) }
        let joined = letters.joined().uppercased()
        return joined.isEmpty ? "?" : joined
    }

    private var fontSize: CGFloat {
        max(9, size * 0.36)
    }

    var body: some View {
        Group {
            if let imageData, let uiImage = UIImage(data: imageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(tint.opacity(isActive ? 1 : 0.45))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(Color.white.opacity(0.85), lineWidth: isActive && size >= 28 ? 2 : 1)
        }
        .opacity(isActive ? 1 : 0.55)
    }
}

private struct CategoryTabStrip: View {
    var categories: [ItemCategory]
    var compact: Bool = false
    var isSelected: (ItemCategory) -> Bool
    var onSelect: (ItemCategory) -> Void
    @Environment(CategoryNames.self) private var categoryNames
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(categories) { cat in
                let selected = isSelected(cat)
                Button {
                    onSelect(cat)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: cat.systemImage)
                            .font(.system(size: compact ? 14.5 : 16, weight: .semibold))
                            .foregroundStyle(cat.iconColor)
                        Text(categoryNames.title(for: cat))
                            .font(.system(size: compact ? 10 : 11, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(Palette.brandBlue(colorScheme))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.card(colorScheme))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                selected
                                    ? Palette.brandBlue(colorScheme)
                                    : (Palette.isDark(colorScheme) ? Color.white.opacity(0.16) : Color.black.opacity(0.06)),
                                lineWidth: selected ? 3 : 1
                            )
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(categoryNames.title(for: cat))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private enum BookingCTA {
    static let options = ["Reserve Now", "Book Now", "Shop"]

    static func isSelected(_ stored: String, option: String) -> Bool {
        let value = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.compare(option, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return true
        }
        switch option {
        case "Reserve Now":
            return value.compare("Reserve", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        case "Book Now":
            return value.compare("Book", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        default:
            return false
        }
    }
}

private struct BookingLabelPills: View {
    @Binding var selection: String
    var onPillTap: ((String) -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            ForEach(BookingCTA.options, id: \.self) { option in
                let on = BookingCTA.isSelected(selection, option: option)
                Button {
                    let next = on ? "" : option
                    selection = next
                    onPillTap?(next)
                } label: {
                    Text(option)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(on ? Color.white : Palette.brandBlue(colorScheme))
                        .background(
                            (on ? Palette.brandBlue(colorScheme) : Palette.card(colorScheme)),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    on ? Color.clear : Palette.brandBlue(colorScheme).opacity(0.35),
                                    lineWidth: 1
                                )
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

private enum BookingLinkFill {
    static func snapshotPlace(title: String, link: String, cached: ItemPlace.Fix?) -> BookingLinkBuilder.Place {
        if let cached {
            return BookingLinkBuilder.Place(
                latitude: cached.latitude,
                longitude: cached.longitude,
                locality: cached.locality
            )
        }
        let haystack = [link, title].joined(separator: "\n")
        if let coords = ItemPlace.coordinates(in: haystack) {
            return BookingLinkBuilder.Place(latitude: coords.0, longitude: coords.1, locality: nil)
        }
        return BookingLinkBuilder.Place(latitude: nil, longitude: nil, locality: nil)
    }

    static func fromFix(_ fix: ItemPlace.Fix?) -> BookingLinkBuilder.Place {
        BookingLinkBuilder.Place(
            latitude: fix?.latitude,
            longitude: fix?.longitude,
            locality: fix?.locality
        )
    }
}

private struct BookingLinkPreviewButton: View {
    let urlString: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let url = OpenableURL.from(urlString) {
            Button {
                OpenableURL.presentInSafari(url)
            } label: {
                Text("Preview")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.brandBlue(colorScheme))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Preview booking link")
        }
    }
}

struct CategoryPickerGrid: View {
    @Binding var selection: Set<ItemCategory>
    var compact: Bool = false

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(ItemCategory.pages.enumerated()), id: \.offset) { _, page in
                CategoryTabStrip(
                    categories: page,
                    compact: compact,
                    isSelected: { selection.contains($0) },
                    onSelect: { toggle($0) }
                )
            }
        }
    }

    private func toggle(_ cat: ItemCategory) {
        if selection.contains(cat) {
            guard selection.count > 1 else { return }
            selection.remove(cat)
        } else {
            selection.insert(cat)
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Query private var items: [TodoItem]
    @Environment(\.scenePhase) private var scenePhase
    @State private var category: ItemCategory = .places
    @State private var categoryPage = 0
    @State private var pageSelection: [Int: ItemCategory] = [
        0: .places,
        1: .projects,
        2: .vegasTrip,
    ]
    @State private var showAdd = false
    @State private var showPairing = false
    @State private var showHelp = false
    @State private var didOfferPairRestore = false
    @Environment(PairSession.self) private var pairSession
    @State private var swipingItemID: UUID?
    @State private var selectedItem: TodoItem?
    @State private var isListEditing = !UserDefaults.standard.bool(forKey: Self.hasLeftListEditKey)
    @State private var reorderDrag: ReorderDrag?
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var syncPollTask: Task<Void, Never>?
    @State private var pendingSaveInbound: SaveInboundLink?

    private static let hasLeftListEditKey = "todo42.hasLeftListEditMode"
    private static let headerIconHit: CGFloat = 44
    /// Home headshots — larger than the toolbar circle glyphs.
    private static let headerHeadSize: CGFloat = 52
    /// pencil / ? / + circles — same diameter for all.
    private static let headerGlyphPoint: CGFloat = 28
    /// Explicit ring: ~25% thinner than a typical SF Symbol circle stroke.
    private static let headerCircleLineWidth: CGFloat = 28 * 0.054
    /// Equal vertical gap: heads → categories, and categories → item cards.
    private static let homeChromeGap: CGFloat = 12

    private var pairScopedItems: [TodoItem] {
        let active = pairSession.pairID
        let scoped: [TodoItem]
        if let active, !active.isEmpty {
            // With more than one pair, never show unscoped leftovers on the
            // open list (that mixed Chris/Deena rows into a Diane list).
            if pairSession.hasMultiplePairs {
                scoped = items.filter { $0.pairID == active }
            } else {
                scoped = items.filter { $0.pairID == active || $0.pairID.isEmpty }
            }
        } else {
            scoped = Array(items)
        }
        // Hide blank-title companion ghosts that used to land on the list.
        return scoped.filter {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var filtered: [TodoItem] {
        ListAutoRank.ranked(pairScopedItems.filter { $0.belongs(to: category) })
    }

    private var pagerItems: [TodoItem] {
        var list = filtered
        if let selected = selectedItem, !list.contains(where: { $0.id == selected.id }) {
            list.insert(selected, at: 0)
        }
        return list
    }

    private var reorderRowStride: CGFloat {
        let heights = filtered.compactMap { rowHeights[$0.id] }
        let averageHeight = heights.isEmpty ? 104 : heights.reduce(0, +) / CGFloat(heights.count)
        return averageHeight + 14
    }

    var body: some View {
        VStack(spacing: 0) {
            homeHeaderBar
                .zIndex(2)

            if !pairSession.statusMessage.isEmpty {
                Text(pairSession.statusMessage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(pairSession.statusMessage)
            }

            // Tabs sit above the pager so horizontal swipes here never fight the item grid.
            CategoryTabStrip(
                categories: ItemCategory.pages[categoryPage],
                isSelected: { $0 == (pageSelection[categoryPage] ?? ItemCategory.pages[categoryPage][0]) },
                onSelect: { selectCategory($0) }
            )
            .padding(.horizontal, 24)
            .padding(.top, Self.homeChromeGap)
            .padding(.bottom, Self.homeChromeGap)
            .contentShape(Rectangle())
            .gesture(categoryPageSwipeGesture)

            // List area: empty pages use a full-screen hit pad (same DragGesture as
            // the category strip). ScrollView alone does not receive blank-area swipes.
            itemList(for: pageSelection[categoryPage] ?? ItemCategory.pages[categoryPage][0])
                .id("cat-page-\(categoryPage)-\(pageSelection[categoryPage]?.rawValue ?? "x")")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            pageDots
                .padding(.bottom, 10)
        }
        .onChange(of: categoryPage) { _, page in
            let fallback: ItemCategory = {
                switch page {
                case 1: return .projects
                case 2: return .vegasTrip
                default: return .places
                }
            }()
            category = pageSelection[page] ?? fallback
            reorderDrag = nil
        }
        .background {
            AppCanvasBackground()
                .ignoresSafeArea()
        }
        .background(WindowCanvas(color: .clear))
        .tint(Palette.brandBlue(colorScheme))
        .fullScreenCover(isPresented: Binding(
            get: { selectedItem != nil },
            set: { if !$0 { selectedItem = nil } }
        )) {
            ItemPagerView(items: pagerItems, selectedItem: $selectedItem)
                .presentationBackground(.clear)
                .environment(CategoryNames.shared)
                .environment(HomeBase.shared)
        }
        .sheet(isPresented: $showAdd) {
            AddItemView(category: category)
                .environment(CategoryNames.shared)
        }
        .sheet(isPresented: $showPairing) {
            PairingView()
                .environment(PairSession.shared)
                .environment(CategoryNames.shared)
                .environment(HomeBase.shared)
        }
        .sheet(isPresented: $showHelp) {
            HelpView()
                .environment(CategoryNames.shared)
                .environment(HomeBase.shared)
        }
        .sheet(item: $pendingSaveInbound) { link in
            SaveInboundSheet(link: link)
                .environment(PairSession.shared)
        }
        .onAppear {
            ItemStore.migrateUnscopedItems(in: modelContext, to: pairSession.pairID)
            ItemStore.purgeBlankTitleGhosts(in: modelContext)
            ItemStore.deduplicate(in: modelContext)
            ItemStore.deduplicateContentTwins(in: modelContext)
            pairSession.persistLocal()
            importSharedDrafts()
            seedIfNeeded()
            repairSampleLinks()
            repairSauerkrautCategory()
            openPendingLinkedItem()
            normalizeStoredText()
            offerPairRestoreIfNeeded()
            Task { await refreshFromCloud() }
            startSyncPolling()
        }
        .onDisappear {
            syncPollTask?.cancel()
            syncPollTask = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                importSharedDrafts()
                offerPairRestoreIfNeeded()
                // Fresh pull on foreground — do not coalesce onto a stale busy flag.
                Task { await refreshFromCloud(coalesce: false) }
                startSyncPolling()
            } else {
                syncPollTask?.cancel()
                syncPollTask = nil
            }
        }
        .onChange(of: items.count) { _, _ in
            openPendingLinkedItem()
        }
        .onChange(of: pairSession.pairID) { _, _ in
            repairSauerkrautCategory()
            startSyncPolling()
        }
        .onOpenURL { url in
            handleInboundURL(url)
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            handleInboundURL(url)
        }
        .onReceive(NotificationCenter.default.publisher(for: .todo42OpenItem)) { note in
            guard let itemID = note.object as? UUID else { return }
            openLinkedItem(itemID)
        }
        .onReceive(NotificationCenter.default.publisher(for: .todo42CloudPush)) { _ in
            // AppDelegate already ran handleRemoteNotification (with record hints).
            // Re-syncing here raced the in-flight pull and used to drop those hints.
            Task { @MainActor in
                seedIfNeeded()
                repairSampleLinks()
                repairSauerkrautCategory()
                openPendingLinkedItem()
                if let cat = PairSession.shared.takeRevealCategory() {
                    selectCategory(cat)
                }
            }
        }
        .onChange(of: category) { _, _ in
            reorderDrag = nil
        }
    }

    private var homeHeaderBar: some View {
        let showPairChrome = isListEditing || !pairSession.isPaired
        return HStack(alignment: .center, spacing: 0) {
            HStack(spacing: 8) {
                ReliableIconButton(
                    systemName: isListEditing ? "checkmark" : "pencil",
                    tint: Palette.brandBlue(colorScheme),
                    side: Self.headerIconHit,
                    chromeDiameter: Self.headerGlyphPoint,
                    chromeLineWidth: Self.headerCircleLineWidth,
                    accessibilityLabel: isListEditing ? "Done editing" : "Edit list",
                    action: toggleListEditing
                )
                .frame(width: Self.headerIconHit, height: Self.headerIconHit)

                if showPairChrome {
                    ReliableIconButton(
                        systemName: "questionmark",
                        tint: Palette.brandBlue(colorScheme),
                        side: Self.headerIconHit,
                        chromeDiameter: Self.headerGlyphPoint,
                        chromeLineWidth: Self.headerCircleLineWidth,
                        accessibilityLabel: "Help",
                        action: { showHelp = true }
                    )
                    .frame(width: Self.headerIconHit, height: Self.headerIconHit)
                }
            }
            .frame(minWidth: Self.headerIconHit, alignment: .leading)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if pairSession.isPaired, !isListEditing {
                    PairHeadButton(
                        label: pairSession.myHeartLabel,
                        tint: Color(red: 0.20, green: 0.48, blue: 0.98),
                        isActive: true,
                        size: Self.headerHeadSize,
                        imageData: pairSession.headImageData(slot: .me)
                    ) {
                        if pairSession.hasMultiplePairs {
                            pairSession.switchToNextPair()
                            Task { await refreshFromCloud() }
                        } else {
                            showPairing = true
                        }
                    }
                    .accessibilityLabel(
                        pairSession.hasMultiplePairs
                            ? "Switch list. You are \(pairSession.myHeartLabel)"
                            : "You, \(pairSession.myHeartLabel)"
                    )
                }

                Image("TitleWordmark")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: TitleMark.wordmarkWidth, height: TitleMark.wordmarkHeight)
                    .layoutPriority(1)
                    .foregroundStyle(Palette.brandBlue(colorScheme))
                    .accessibilityLabel("Save 4 Two")
                    .allowsHitTesting(false)

                if pairSession.isPaired, !isListEditing {
                    PairHeadButton(
                        label: pairSession.partnerHeartLabel,
                        tint: Color(red: 0.22, green: 0.78, blue: 0.55),
                        isActive: true,
                        size: Self.headerHeadSize,
                        imageData: pairSession.headImageData(slot: .partner)
                    ) {
                        if pairSession.hasMultiplePairs {
                            pairSession.switchToNextPair()
                            Task { await refreshFromCloud() }
                        } else {
                            showPairing = true
                        }
                    }
                    .accessibilityLabel(
                        pairSession.hasMultiplePairs
                            ? "Switch list. Current partner \(pairSession.partnerHeartLabel)"
                            : "Partner \(pairSession.partnerHeartLabel)"
                    )
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                if showPairChrome {
                    Button { showPairing = true } label: {
                        PairHeartPlusIcon(
                            size: Self.headerGlyphPoint,
                            tint: Palette.brandBlue(colorScheme),
                            lineWidth: Self.headerCircleLineWidth
                        )
                        .frame(width: Self.headerIconHit, height: Self.headerIconHit)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Pair phones")
                }

                ReliableIconButton(
                    systemName: "plus",
                    tint: Palette.brandBlue(colorScheme),
                    side: Self.headerIconHit,
                    chromeDiameter: Self.headerGlyphPoint,
                    chromeLineWidth: Self.headerCircleLineWidth,
                    accessibilityLabel: "Add item",
                    action: { showAdd = true }
                )
                .frame(width: Self.headerIconHit, height: Self.headerIconHit)
            }
            .frame(minWidth: Self.headerIconHit, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 0)
    }

    private var pageDots: some View {
        HStack(spacing: 7) {
            ForEach(0..<ItemCategory.pages.count, id: \.self) { index in
                Circle()
                    .fill(index == categoryPage
                          ? Palette.brandBlue(colorScheme)
                          : Palette.brandBlue(colorScheme).opacity(0.28))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Category page \(categoryPage + 1) of \(ItemCategory.pages.count)")
    }

    private var categoryPageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy), abs(dx) > 40 else { return }
                let last = ItemCategory.pages.count - 1
                if dx < 0, categoryPage < last {
                    withAnimation(.easeInOut(duration: 0.2)) { categoryPage += 1 }
                } else if dx > 0, categoryPage > 0 {
                    withAnimation(.easeInOut(duration: 0.2)) { categoryPage -= 1 }
                }
            }
    }

    private func selectCategory(_ cat: ItemCategory) {
        category = cat
        withAnimation(.easeInOut(duration: 0.2)) {
            categoryPage = cat.pageIndex
        }
        pageSelection[cat.pageIndex] = cat
        reorderDrag = nil
    }

    /// Deleting the app clears pairing. Prompt Restore / re-join so iCloud items come back.
    private func offerPairRestoreIfNeeded() {
        guard !pairSession.isPaired, !didOfferPairRestore else { return }
        didOfferPairRestore = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            showPairing = true
        }
    }

    private func items(in cat: ItemCategory) -> [TodoItem] {
        ListAutoRank.ranked(pairScopedItems.filter { $0.belongs(to: cat) })
    }

    @ViewBuilder
    private func itemList(for cat: ItemCategory) -> some View {
        let rows = items(in: cat)
        let columns = [
            GridItem(.flexible(minimum: 120), spacing: 12),
            GridItem(.flexible(minimum: 120), spacing: 12),
        ]

        if rows.isEmpty {
            // Near-invisible fill + the same .gesture as the category row makes
            // blank-page swipes work. ScrollView enables pull-to-refresh sync.
            ScrollView(.vertical, showsIndicators: false) {
                Rectangle()
                    .fill(Color.primary.opacity(0.001))
                    .frame(maxWidth: .infinity, minHeight: 420)
                    .contentShape(Rectangle())
            }
            .refreshable { await refreshFromCloud() }
            .gesture(categoryPageSwipeGesture)
            .accessibilityLabel("No items. Swipe sideways for the next category page. Pull down to sync.")
        } else {
            GeometryReader { geo in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(rows, id: \.persistentModelID) { item in
                            Group {
                                if isListEditing {
                                    // No clip here — it blocked the hamburger reorder drag.
                                    ItemRowView(
                                        item: item,
                                        showsDragHandle: true,
                                        onDelete: { deleteItem(item) },
                                        onHandleDragChanged: { translation in
                                            handleReorderChanged(item: item, translation: translation)
                                        },
                                        onHandleDragEnded: {
                                            handleReorderEnded(item: item)
                                        }
                                    )
                                } else {
                                    Button {
                                        selectedItem = item
                                    } label: {
                                        ItemRowView(item: item)
                                            // Keep taps inside this card — without a shape,
                                            // the right column often stole the left card’s
                                            // right edge (especially over LockedText/UILabel).
                                            .contentShape(
                                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .clipShape(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    )
                                    .clipped()
                                }
                            }
                            .offset(y: reorderOffset(for: item))
                            .zIndex(reorderDrag?.id == item.id ? 1 : 0)
                            .scaleEffect(reorderDrag?.id == item.id ? 1.02 : 1)
                            .shadow(
                                color: reorderDrag?.id == item.id ? Color.black.opacity(0.18) : .clear,
                                radius: 12,
                                y: 6
                            )
                            .animation(
                                reorderDrag?.id == item.id
                                    ? nil
                                    : .interactiveSpring(response: 0.25, dampingFraction: 0.86),
                                value: reorderOffset(for: item)
                            )
                            .background {
                                GeometryReader { rowGeo in
                                    Color.clear.preference(
                                        key: RowHeightPreferenceKey.self,
                                        value: [item.id: rowGeo.size.height]
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onPreferenceChange(RowHeightPreferenceKey.self) { rowHeights = $0 }
                }
                .modifier(EditModeScrollPolicy(
                    isEditing: isListEditing,
                    isReordering: reorderDrag != nil,
                    onRefresh: { await refreshFromCloud() }
                ))
            }
            // Edit-mode hamburger drags must not compete with category swipes.
            .simultaneousGesture(
                categoryPageSwipeGesture,
                including: (isListEditing || reorderDrag != nil) ? .none : .all
            )
        }
    }

    private func toggleListEditing() {
        if isListEditing {
            reorderDrag = nil
            isListEditing = false
            UserDefaults.standard.set(true, forKey: Self.hasLeftListEditKey)
        } else {
            normalizeSortOrders()
            isListEditing = true
        }
    }

    private func deleteItem(_ item: TodoItem) {
        withAnimation(.easeIn(duration: 0.2)) {
            if selectedItem?.id == item.id { selectedItem = nil }
            ItemDeletion.perform(item, in: modelContext)
        }
    }

    private func refreshFromCloud(
        pushUserInfo: [AnyHashable: Any]? = nil,
        coalesce: Bool = true
    ) async {
        // Pull-only + hard 8s UI timeout. Full catch-up push belongs in Force sync;
        // awaiting it here left both phones spinning on refresh (Build 205).
        let work = Task { @MainActor in
            if let pushUserInfo {
                await CloudSync.shared.handleRemoteNotification(
                    modelContext: modelContext,
                    userInfo: pushUserInfo
                )
            } else {
                await CloudSync.shared.sync(
                    modelContext: modelContext,
                    coalesce: coalesce,
                    catchupPush: false
                )
            }
        }
        let deadline = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                _ = await work.result
            }
            group.addTask {
                _ = await deadline.result
            }
            _ = await group.next()
            group.cancelAll()
            deadline.cancel()
        }
        // Do not cancel `work`. The 8s limit only ends the pull-to-refresh
        // spinner. Cancelling the pull itself dropped partner updates, so the
        // list stayed stale until another manual refresh.
        seedIfNeeded()
        repairSampleLinks()
        repairSauerkrautCategory()
        openPendingLinkedItem()
        // Leave CloudKit sortOrder as pulled. The list ranks from hearts, done,
        // and created date. Rewriting sortOrder here made the next poll apply
        // the same reorder row again and banner "reordered the list".
        if let cat = PairSession.shared.takeRevealCategory() {
            selectCategory(cat)
        }
    }

    /// Push delivery is unreliable on the public DB. While the app is open and
    /// paired, pull every few seconds so a partner's edits show up without a
    /// pull-to-refresh. This awaits the light pull; it does not use the 8s
    /// spinner timeout, which was aborting the fetch before it could apply.
    private func startSyncPolling() {
        syncPollTask?.cancel()
        guard pairSession.isPaired else {
            syncPollTask = nil
            return
        }
        syncPollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { break }
                guard pairSession.isPaired, scenePhase == .active else { continue }
                if CloudSync.shared.isBusySyncing {
                    // Do not drop the tick — run a light pull when the busy sync ends
                    // so a partner's new item is not waiting on the next lucky poll.
                    CloudSync.shared.notePendingLightPull()
                    continue
                }
                await pullPartnerUpdates()
            }
        }
    }

    private func pullPartnerUpdates() async {
        await CloudSync.shared.sync(
            modelContext: modelContext,
            coalesce: true,
            catchupPush: false
        )
        seedIfNeeded()
        repairSampleLinks()
        repairSauerkrautCategory()
        openPendingLinkedItem()
        if let cat = PairSession.shared.takeRevealCategory() {
            selectCategory(cat)
        }
    }

    private func handleInboundURL(_ url: URL) {
        if let inbound = SaveInboundLink.parse(url) {
            pendingSaveInbound = inbound
            return
        }
        guard let itemID = ItemOpenLink.itemID(from: url) else { return }
        openLinkedItem(itemID)
    }

    /// Open the item named by a notification link. If it has not synced in yet,
    /// keep the id and try again after the next pull.
    private func openLinkedItem(_ id: UUID) {
        let match = pairScopedItems.first(where: { $0.id == id })
            ?? items.first(where: { $0.id == id })
        guard let match else {
            pairSession.pendingOpenItemID = id
            return
        }
        pairSession.pendingOpenItemID = nil
        if let cat = match.categories.first {
            selectCategory(cat)
        }
        selectedItem = match
    }

    private func openPendingLinkedItem() {
        guard let id = pairSession.pendingOpenItemID else { return }
        openLinkedItem(id)
    }

    private func normalizeSortOrders() {
        for cat in ItemCategory.allCases {
            let ordered = items
                .filter { $0.belongs(to: cat) }
                .sorted { lhs, rhs in
                    if lhs.sortOrder == rhs.sortOrder {
                        return lhs.createdAt > rhs.createdAt
                    }
                    return lhs.sortOrder < rhs.sortOrder
                }
            var seen = Set<Int>()
            let hasClash = ordered.contains { !seen.insert($0.sortOrder).inserted }
            guard hasClash else { continue }
            for (index, item) in ordered.enumerated() {
                item.sortOrder = ListReorder.rebalanced(ordered.count)[index]
            }
        }
    }

    private func nextSortOrder(for category: ItemCategory) -> Int {
        (pairScopedItems.filter { $0.belongs(to: category) }.map(\.sortOrder).min() ?? 0) - 1
    }

    private func normalizeStoredText() {
        for item in items {
            var title = item.title
            var notes = item.notes
            let link = item.urlString ?? ""
            if InstagramShareText.isInstagramURL(link) || InstagramShareText.needsCleanup(title: title, notes: notes) {
                let split = InstagramShareText.refine(title: title, notes: notes)
                if !split.title.isEmpty {
                    title = split.title
                    notes = split.notes.isEmpty ? notes : split.notes
                }
            } else if FacebookShareText.isFacebookURL(link) || title.lowercased().contains("on facebook") {
                let split = FacebookShareText.refine(title: title, notes: notes)
                if !split.title.isEmpty {
                    title = split.title
                    notes = split.notes.isEmpty ? notes : split.notes
                }
            } else if XShareText.isXURL(link) || XShareText.needsCleanup(title: title) {
                let split = XShareText.refine(title: title, notes: notes)
                if !split.title.isEmpty {
                    title = split.title
                    notes = split.notes.isEmpty ? notes : split.notes
                }
            } else if TikTokShareText.isTikTokURL(link) || TikTokShareText.needsCleanup(title: title) {
                let split = TikTokShareText.refine(title: title, notes: notes)
                if !split.title.isEmpty {
                    title = split.title
                    notes = split.notes.isEmpty ? notes : split.notes
                }
            }
            let cut = SharedText.cutTitle(title, notes: notes)
            let nextTitle = SharedText.normalized(cut.title)
            let nextNotes = SharedText.reflowNotes(cut.notes)
            let nextLink = OpenableURL.from(item.urlString)?.absoluteString ?? item.urlString
            guard item.title != nextTitle || item.notes != nextNotes || item.urlString != nextLink else { continue }
            item.title = nextTitle
            item.notes = nextNotes
            item.urlString = nextLink
            PairSession.shared.noteLocalEdit(item, kind: "edit")
        }
    }

    /// Older installs may have sample rows with a missing or share-tracking Airbnb URL.
    private func repairSampleLinks() {
        guard !pairSession.isPaired else { return }
        for item in items {
            guard let seed = SampleData.matching(title: item.title) else { continue }
            let current = OpenableURL.from(item.urlString)?.absoluteString
            let expected = OpenableURL.from(seed.urlString)?.absoluteString ?? seed.urlString
            if current == expected { continue }
            item.urlString = expected
            PairSession.shared.noteLocalEdit(item, kind: "edit")
        }
    }

    /// The sauerkraut preload belongs on Recipe 4 Two. Also runs while paired,
    /// so a copy already sitting on Table 4 Two moves after this build opens.
    /// Assign `categories` (not `category`) so Table 4 Two is replaced.
    private func repairSauerkrautCategory() {
        for item in pairScopedItems {
            guard let next = SampleData.misfiledSauerkrautCategories(
                title: item.title,
                categories: item.categories
            ) else { continue }
            item.categories = next
            PairSession.shared.noteLocalEdit(item, kind: "edit")
        }
    }

    private func reorderOffset(for item: TodoItem) -> CGFloat {
        guard let drag = reorderDrag,
              let from = filtered.firstIndex(where: { $0.id == drag.id }),
              let index = filtered.firstIndex(where: { $0.id == item.id })
        else { return 0 }

        if item.id == drag.id { return drag.translation }

        let to = targetIndex(from: from, translation: drag.translation)
        if from < to, index > from, index <= to { return -reorderRowStride }
        if from > to, index < from, index >= to { return reorderRowStride }
        return 0
    }

    private func targetIndex(from: Int, translation: CGFloat) -> Int {
        let last = max(filtered.count - 1, 0)
        return min(max(from + Int((translation / reorderRowStride).rounded()), 0), last)
    }

    private func handleReorderChanged(item: TodoItem, translation: CGFloat) {
        if reorderDrag == nil {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        reorderDrag = ReorderDrag(id: item.id, translation: translation)
    }

    private func handleReorderEnded(item: TodoItem) {
        guard let drag = reorderDrag, drag.id == item.id,
              let from = filtered.firstIndex(where: { $0.id == item.id })
        else {
            reorderDrag = nil
            return
        }

        let to = targetIndex(from: from, translation: drag.translation)
        var ordered = filtered
        if from != to {
            ordered.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            if from != to {
                // Always rewrite the whole category order and upload every row.
                // Slot-only updates left partners with mismatched lists when a
                // catch-up push or partial pull missed the single moved item.
                let orders = ListReorder.rebalanced(ordered.count)
                for (index, row) in ordered.enumerated() {
                    row.sortOrder = orders[index]
                }
                let moved = ordered[to]
                PairSession.shared.noteLocalReorder(
                    moved: moved,
                    others: ordered.filter { $0.id != moved.id }
                )
            }
            reorderDrag = nil
        }
    }

    private func seedIfNeeded() {
        ItemStore.deduplicateSampleCopies(in: modelContext)

        // Paired phones use the shared iCloud list. Samples are only for a
        // fresh local install so they can be shown in Simulator / App Store.
        if pairSession.isPaired { return }

        let stored = ItemStore.allItems(in: modelContext)
        let oldThree = Set([
            "Lake Escape 2",
            "Greek Seas Charter Sailing",
            "Keto recipe",
        ])
        let titles = Set(stored.map(\.title))

        if stored.isEmpty {
            for (index, seed) in SampleData.seeds.enumerated() {
                modelContext.insert(SampleData.makeItem(seed, sortOrder: index))
            }
            return
        }

        if titles.isSubset(of: oldThree) {
            for item in stored {
                modelContext.delete(item)
            }
            for (index, seed) in SampleData.seeds.enumerated() {
                modelContext.insert(SampleData.makeItem(seed, sortOrder: index))
            }
            return
        }

        // Do not top up deleted samples. That recreated the trawler after the
        // user removed it and made "add" look like it duplicated the item.
    }

    private func importSharedDrafts() {
        var nextOrders: [ItemCategory: Int] = [:]
        for (payload, imageData) in ShareInbox.consumeDrafts() {
            let rawLink = payload.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            let link = OpenableURL.from(rawLink)?.absoluteString ?? rawLink
            var rawTitle = payload.title
            var rawNotes = payload.notes
            if InstagramShareText.isInstagramURL(link) || InstagramShareText.needsCleanup(title: rawTitle, notes: rawNotes) {
                let split = InstagramShareText.refine(title: rawTitle, notes: rawNotes)
                if !split.title.isEmpty { rawTitle = split.title }
                rawNotes = split.notes
            }
            if FacebookShareText.isFacebookURL(link) || rawTitle.lowercased().contains("on facebook") {
                let split = FacebookShareText.refine(title: rawTitle, notes: rawNotes)
                if !split.title.isEmpty { rawTitle = split.title }
                rawNotes = split.notes
            }
            if XShareText.isXURL(link) || XShareText.needsCleanup(title: rawTitle) {
                let split = XShareText.refine(title: rawTitle, notes: rawNotes)
                if !split.title.isEmpty { rawTitle = split.title }
                rawNotes = split.notes
            }
            if TikTokShareText.isTikTokURL(link) || TikTokShareText.needsCleanup(title: rawTitle) {
                let split = TikTokShareText.refine(title: rawTitle, notes: rawNotes)
                if !split.title.isEmpty { rawTitle = split.title }
                rawNotes = split.notes
            }
            let cut = SharedText.cutTitle(rawTitle, notes: rawNotes)
            let title = SharedText.normalized(cut.title)
            guard !title.isEmpty else { continue }
            let chosen = ItemCategory.parse(payload.category)
            let category = chosen.first ?? .places
            let sortOrder = nextOrders[category] ?? nextSortOrder(for: category)
            nextOrders[category] = sortOrder - 1
            let item = TodoItem(
                title: title,
                category: category,
                categories: chosen,
                urlString: link.isEmpty ? nil : link,
                imageData: imageData,
                notes: SharedText.reflowNotes(cut.notes),
                sortOrder: sortOrder,
                pairID: PairSession.shared.pairID
            )
            modelContext.insert(item)
            PairSession.shared.noteLocalEdit(item, kind: "add")
        }
    }
}

private struct ReorderDrag {
    var id: UUID
    var translation: CGFloat
}

private struct RowHeightPreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGFloat] = [:]

    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct OptionalSwipeGesture<G: Gesture>: ViewModifier {
    var isEnabled: Bool
    var gesture: G

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.simultaneousGesture(gesture)
        } else {
            content
        }
    }
}

/// Browse mode: pull-to-refresh. Edit mode: no refresh, and lock scroll once a
/// tile reorder starts so the hamburger drag moves the card instead of the list.
private struct EditModeScrollPolicy: ViewModifier {
    var isEditing: Bool
    var isReordering: Bool
    var onRefresh: () async -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEditing {
            content.scrollDisabled(isReordering)
        } else {
            content
                .refreshable { await onRefresh() }
                .scrollDisabled(false)
        }
    }
}

private let deleteRevealWidth: CGFloat = 88

struct SwipeToDeleteRow<Content: View>: View {
    let itemID: UUID
    @Binding var swipingItemID: UUID?
    var isEnabled: Bool = true
    var onDelete: () -> Void
    @ViewBuilder var content: Content
    @State private var offset: CGFloat = 0
    @State private var rowWidth: CGFloat = 0

    var body: some View {
        content
            .offset(x: isEnabled ? offset : 0)
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { rowWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, width in
                            rowWidth = width
                        }
                }
            }
            .modifier(OptionalSwipeGesture(isEnabled: isEnabled, gesture: swipeGesture))
            .onChange(of: isEnabled) { _, enabled in
                guard !enabled, offset != 0 else { return }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    offset = 0
                }
            }
            .onChange(of: swipingItemID) { _, newValue in
                if newValue != itemID, offset != 0 {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        offset = 0
                    }
                }
            }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard isEnabled else { return }
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > abs(vertical) else { return }
                if swipingItemID != itemID {
                    swipingItemID = itemID
                }
                offset = min(0, horizontal)
            }
            .onEnded { value in
                guard isEnabled else {
                    offset = 0
                    return
                }
                let shouldDelete = value.translation.width < -120
                    || value.predictedEndTranslation.width < -200
                if shouldDelete {
                    withAnimation(.easeIn(duration: 0.18)) {
                        offset = -(rowWidth > 0 ? rowWidth : 400)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        onDelete()
                        if swipingItemID == itemID { swipingItemID = nil }
                    }
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        offset = 0
                    }
                    if swipingItemID == itemID { swipingItemID = nil }
                }
            }
    }
}

struct ItemRowView: View {
    @Environment(\.colorScheme) private var colorScheme
    let item: TodoItem
    var showsDragHandle: Bool = false
    var onDelete: (() -> Void)? = nil
    var onHandleDragChanged: ((CGFloat) -> Void)?
    var onHandleDragEnded: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                ItemPhotoView(item: item, cornerRadius: 14, placeholderIconSize: 28)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.red)
                            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                    .accessibilityLabel("Delete \(item.title)")
                }

                if item.chrisHearted || item.deenaHearted {
                    HStack(spacing: 3) {
                        if item.chrisHearted {
                            Image(systemName: "heart.fill")
                        }
                        if item.deenaHearted {
                            Image(systemName: "heart.fill")
                        }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(heartPink)
                    .padding(6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(8)
                    .accessibilityLabel("Hearted")
                    .allowsHitTesting(false)
                }
            }

            HStack(alignment: .top, spacing: 6) {
                LockedText(
                    text: item.title,
                    font: UIFont.systemFont(ofSize: 12, weight: .bold),
                    color: .label,
                    lines: 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .dynamicTypeSize(.large)

                if showsDragHandle {
                    Image(systemName: "line.3.horizontal")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                        // Long-press briefly, then drag — stops ScrollView / pull-to-refresh
                        // from stealing the first vertical movement.
                        .gesture(
                            LongPressGesture(minimumDuration: 0.12)
                                .sequenced(before: DragGesture(minimumDistance: 0))
                                .onChanged { value in
                                    switch value {
                                    case .first(true):
                                        onHandleDragChanged?(0)
                                    case .second(true, let drag):
                                        onHandleDragChanged?(drag?.translation.height ?? 0)
                                    default:
                                        break
                                    }
                                }
                                .onEnded { value in
                                    if case .second = value {
                                        onHandleDragEnded?()
                                    }
                                }
                        )
                        .accessibilityLabel("Reorder")
                        .accessibilityHint("Hold then drag to move")
                }
            }
        }
        .padding(10)
        .appCard(cornerRadius: 18, scheme: colorScheme)
        .opacity(item.isDone ? 0.7 : 1)
    }
}

private struct LockedText: UIViewRepresentable {
    var text: String
    var font: UIFont
    var color: UIColor
    var lines: Int
    var preserveNewlines: Bool = false

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = lines
        label.lineBreakMode = .byTruncatingTail
        label.adjustsFontForContentSizeCategory = false
        // UILabels participate in UIKit hit-testing and can steal taps from the
        // neighboring LazyVGrid card when the title sits near the column gap.
        label.isUserInteractionEnabled = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.text = preserveNewlines ? SharedText.normalizedMultiline(text) : SharedText.normalized(text)
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.preferredMaxLayoutWidth
        guard width.isFinite, width > 0 else {
            return uiView.intrinsicContentSize
        }
        uiView.preferredMaxLayoutWidth = width
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fitted.height))
    }
}

private enum ItemDeletion {
    @MainActor
    static func perform(_ item: TodoItem, in context: ModelContext) {
        let id = item.id
        let pairID = item.pairID.isEmpty ? PairSession.shared.pairID : item.pairID
        DeletedItemLedger.record(pairID: pairID, id: id, urlString: item.urlString)
        context.delete(item)
        Task { await CloudSync.shared.deleteRemote(id) }
    }
}

struct ItemPagerView: View {
    let items: [TodoItem]
    @Binding var selectedItem: TodoItem?
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedID: UUID
    @State private var isEditing = false
    @State private var browserPage: LinkBrowserPage?

    init(items: [TodoItem], selectedItem: Binding<TodoItem?>) {
        self.items = items
        self._selectedItem = selectedItem
        _selectedID = State(initialValue: selectedItem.wrappedValue?.id ?? items.first?.id ?? UUID())
    }

    var body: some View {
        TabView(selection: $selectedID) {
            ForEach(items, id: \.persistentModelID) { item in
                ItemDetailView(
                    item: item,
                    onEditingChange: { editing in
                        if item.id == selectedID {
                            isEditing = editing
                        }
                    },
                    onOpenLink: { url in
                        openLink(url)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .tag(item.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // Lock only the pager swipe. `.scrollDisabled` also freezes the item page itself.
        .background { PagingScrollLock(locked: isEditing) }
        .background {
            AppCanvasBackground()
                .ignoresSafeArea()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: selectedID) { _, newID in
            if let match = items.first(where: { $0.id == newID }) {
                selectedItem = match
            }
            isEditing = false
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        .accessibilityHint(items.count > 1 ? "Swipe left or right to see other items" : "")
        .fullScreenCover(item: $browserPage) { page in
            LinkBrowserSheet(page: page) {
                browserPage = nil
            }
        }
    }

    private func openLink(_ url: URL) {
        if OpenableURL.isAirbnb(url) {
            OpenableURL.presentInSafari(url)
        } else {
            OpenableURL.openExternally(url)
        }
    }
}

/// Disables a `TabView` page swipe without turning off nested `ScrollView`s.
private struct PagingScrollLock: UIViewRepresentable {
    var locked: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        let locked = locked
        DispatchQueue.main.async {
            var node: UIView? = uiView.superview
            while let view = node {
                let pagers = Self.pagingScrollViews(in: view)
                if !pagers.isEmpty {
                    for pager in pagers {
                        pager.isScrollEnabled = !locked
                    }
                    return
                }
                node = view.superview
            }
        }
    }

    private static func pagingScrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView, scroll.isPagingEnabled {
            found.append(scroll)
        }
        for child in view.subviews {
            found.append(contentsOf: pagingScrollViews(in: child))
        }
        return found
    }
}

struct ItemDetailView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PairSession.self) private var pairSession
    @Environment(HomeBase.self) private var homeBase
    @Environment(\.modelContext) private var modelContext
    @Bindable var item: TodoItem
    var onEditingChange: ((Bool) -> Void)? = nil
    var onOpenLink: ((URL) -> Void)? = nil
    @State private var isEditing = false
    @State private var didDelete = false
    @State private var confirmDelete = false
    @State private var draftTitle = ""
    @State private var draftLink = ""
    @State private var draftNotes = ""
    @State private var draftBookingURL = ""
    @State private var draftBookingLabel = ""
    @State private var lastAutoFilledBookingURL = ""
    @State private var bookingFillGeneration = 0
    @State private var photoItem: PhotosPickerItem?
    @State private var placeCaption: String?
    @State private var isApplyingPhoto = false
    /// Set before opening Maps/Safari; cleared when we become active again.
    @State private var awaitingReturnFromLink = false
    /// Remounts the page once after an external link so TabView height restores.
    @State private var layoutRefresh = 0
    @State private var calendarAlertMessage: String?
    /// TabView can deliver two taps for one press; the second would unlike.
    @State private var lastHeartTap = Date.distantPast

    private var isGuest: Bool { pairSession.role == .deena }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if isEditing { commitEdits() }
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.brandBlue(colorScheme))
                        .frame(width: 32, height: 32, alignment: .leading)
                }
                .accessibilityLabel("Back")

                Spacer()

                Button {
                    Task { await openInCalendar() }
                } label: {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Palette.brandBlue(colorScheme))
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Add to Calendar")

                if toolbarURL != nil {
                    Button {
                        openSavedLink()
                    } label: {
                        Image(systemName: "link")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Palette.brandBlue(colorScheme))
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Open link")
                }

                ReliableIconButton(
                    systemName: isEditing ? "checkmark" : "pencil",
                    tint: Palette.brandBlue(colorScheme),
                    side: 44,
                    chromeDiameter: 28,
                    chromeLineWidth: 28 * 0.054,
                    accessibilityLabel: isEditing ? "Done editing" : "Edit item",
                    action: {
                        if isEditing {
                            commitEdits()
                        } else {
                            beginEditing()
                        }
                    }
                )
                .frame(width: 44, height: 44)
                .disabled(isEditing && draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)

            // Title sits above the ScrollView so link taps aren't eaten by
            // pager/scroll gestures. Keep the edit field in the same place.
            if isEditing {
                labeledField("Title") {
                    TextField("Title", text: $draftTitle, axis: .vertical)
                        .font(.system(size: ItemTitleFont.size, weight: .semibold))
                        .lineLimit(1...6)
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .appCard(cornerRadius: 12, scheme: colorScheme)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            } else {
                titleView
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }

            // Hearts/Done (and location) sit above the ScrollView so the item
            // TabView pager cannot delay/swallow those taps the way it did for title/link.
            VStack(alignment: .leading, spacing: 12) {
                locationLine
                itemActionRow
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .onChange(of: item.isDone) { _, _ in
                guard !PairSession.shared.isApplyingRemote else { return }
                PairSession.shared.noteLocalEdit(item, kind: "edit")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    photosBlock

                    if isEditing {
                        CategoryPickerGrid(selection: categoriesBinding)
                            .accessibilityLabel("Category")

                        labeledField("Link") {
                            TextField("https://", text: $draftLink)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                                .padding(12)
                                .appCard(cornerRadius: 12, scheme: colorScheme)
                        }

                        TextField("Add a note", text: $draftNotes, axis: .vertical)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(3...20)
                            .padding(12)
                            .appCard(cornerRadius: 12, scheme: colorScheme)

                        labeledField("Booking / shop link (optional)") {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center, spacing: 8) {
                                    TextField("https://", text: $draftBookingURL)
                                        .textInputAutocapitalization(.never)
                                        .keyboardType(.URL)
                                        .autocorrectionDisabled()
                                    BookingLinkPreviewButton(urlString: draftBookingURL)
                                }
                                .padding(12)
                                .appCard(cornerRadius: 12, scheme: colorScheme)
                                BookingLabelPills(selection: $draftBookingLabel, onPillTap: { pill in
                                    Task { await fillBookingLink(pill: pill) }
                                })
                            }
                        }
                    } else if !item.notes.isEmpty {
                        LockedText(
                            text: item.notes,
                            font: UIFont.systemFont(ofSize: 16, weight: .semibold),
                            color: .label,
                            lines: 0,
                            preserveNewlines: true
                        )
                    }
                }
                .padding(20)
                .padding(.bottom, isEditing ? 180 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)

            if isEditing {
                Button {
                    confirmDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                        .font(.headline)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete item")
                .background(.ultraThinMaterial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            AppCanvasBackground()
                .ignoresSafeArea()
        }
        .id(layoutRefresh)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, awaitingReturnFromLink else { return }
            awaitingReturnFromLink = false
            // Returning from Maps/Safari can leave the page TabView half-height.
            layoutRefresh += 1
        }
        .onChange(of: photoItem) { _, newItem in
            Task { await applyPickedPhoto(newItem) }
        }
        .task(id: "\(item.id.uuidString)|\(item.urlString ?? "")|\(homeBase.latitude ?? 0)|\(homeBase.longitude ?? 0)") {
            await refreshPlaceLine()
        }
        .onDisappear {
            if isEditing, !didDelete { commitEdits() }
        }
        .onChange(of: isEditing) { _, editing in
            onEditingChange?(editing)
        }
        .alert("Delete this item?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { deleteThisItem() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will come off this phone and the shared list.")
        }
        .alert(
            "Calendar",
            isPresented: Binding(
                get: { calendarAlertMessage != nil },
                set: { if !$0 { calendarAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { calendarAlertMessage = nil }
        } message: {
            Text(calendarAlertMessage ?? "")
        }
    }

    private var savedURL: URL? {
        OpenableURL.from(item.urlString)
            ?? OpenableURL.from(item.notes)
            ?? OpenableURL.from(item.title)
            ?? OpenableURL.from(SampleData.matching(title: item.title)?.urlString)
    }

    /// Link for the toolbar — uses the draft while editing so new pastes work before Save.
    private var toolbarURL: URL? {
        if isEditing {
            return OpenableURL.from(draftLink) ?? savedURL
        }
        return savedURL
    }

    private var calendarTitle: String {
        if isEditing {
            return draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return item.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var calendarNotes: String {
        if isEditing { return draftNotes }
        return item.notes
    }

    private var calendarLocation: String? {
        let locality = item.placeLocality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !locality.isEmpty { return locality }
        // placeCaption is "City · 12 mi" — use the locality portion when cached.
        if let caption = placeCaption?.trimmingCharacters(in: .whitespacesAndNewlines),
           !caption.isEmpty {
            return caption.split(separator: "·").first.map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private func openSavedLink() {
        guard let url = toolbarURL else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if item.urlString == nil || OpenableURL.from(item.urlString)?.absoluteString != url.absoluteString {
            item.urlString = url.absoluteString
            PairSession.shared.noteLocalEdit(item, kind: "edit")
        }
        awaitingReturnFromLink = true
        if let onOpenLink {
            onOpenLink(url)
        } else {
            OpenableURL.presentInSafari(url)
        }
    }

    private func openInCalendar() async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let title = calendarTitle
        guard !title.isEmpty else {
            calendarAlertMessage = "Add a title first, then tap Calendar."
            return
        }
        if let message = await CalendarEventHandoff.present(
            draft: .init(
                title: title,
                notes: calendarNotes,
                url: toolbarURL,
                location: calendarLocation
            )
        ) {
            calendarAlertMessage = message
        }
    }

    @ViewBuilder
    private var itemActionRow: some View {
        // Hearts are bound to seats (primary field / partner field), not to
        // "left = this phone". Deena’s phone often still thinks it is primary,
        // so a me/partner layout put her headshot on a dead control.
        HStack(spacing: 16) {
            seatHeartCluster(
                name: hostHeartLabel,
                isOn: item.chrisHearted,
                tint: Color(red: 0.20, green: 0.48, blue: 0.98),
                imageData: hostHeadData,
                accessibilityName: hostHeartLabel
            ) {
                toggleSeatHeart(isPrimarySeat: true)
            }
            seatHeartCluster(
                name: guestHeartLabel,
                isOn: item.deenaHearted,
                tint: Color(red: 0.22, green: 0.78, blue: 0.55),
                imageData: guestHeadData,
                accessibilityName: guestHeartLabel
            ) {
                toggleSeatHeart(isPrimarySeat: false)
            }
            DoneCheckButton(isDone: $item.isDone, size: 18, name: "Done")
        }
        .frame(maxWidth: .infinity)
    }

    private var hostHeartLabel: String {
        let name = pairSession.hostName
        return name.isEmpty ? "Primary" : name
    }

    private var guestHeartLabel: String {
        let name = pairSession.guestName
        return name.isEmpty ? "Partner" : name
    }

    private var hostHeadData: Data? {
        pairSession.role == .deena
            ? pairSession.headImageData(slot: .partner)
            : pairSession.headImageData(slot: .me)
    }

    private var guestHeadData: Data? {
        pairSession.role == .deena
            ? pairSession.headImageData(slot: .me)
            : pairSession.headImageData(slot: .partner)
    }

    @ViewBuilder
    private func seatHeartCluster(
        name: String,
        isOn: Bool,
        tint: Color,
        imageData: Data?,
        accessibilityName: String,
        onToggle: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            PartnerHeartButton(name: name, isOn: isOn, size: 18, onTap: onToggle)
            if pairSession.isPaired {
                // Display only — pair switching stays on the home header heads.
                PairHeadAvatar(
                    label: name,
                    tint: tint,
                    size: 52,
                    imageData: imageData
                )
                .accessibilityLabel(accessibilityName)
                .accessibilityAddTraits(.isImage)
            }
        }
    }

    private func toggleSeatHeart(isPrimarySeat: Bool) {
        let now = Date()
        guard now.timeIntervalSince(lastHeartTap) > 0.4 else { return }
        lastHeartTap = now
        if isPrimarySeat {
            item.chrisHearted.toggle()
        } else {
            item.deenaHearted.toggle()
        }
        item.updatedAt = Date()
        try? modelContext.save()
        PairSession.shared.noteLocalEdit(
            item,
            kind: "heart",
            heartSeat: isPrimarySeat ? .chris : .deena
        )
    }

    @ViewBuilder
    private var titleView: some View {
        let titleText = Text(verbatim: SharedText.normalized(item.title))
            .font(.system(size: ItemTitleFont.size, weight: .semibold))
            .underline(savedURL != nil)
            .multilineTextAlignment(.leading)

        if savedURL != nil {
            Button(action: openSavedLink) {
                VStack(alignment: .leading, spacing: 4) {
                    titleText
                        .foregroundStyle(Palette.brandBlue(colorScheme))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(savedURL?.host?.replacingOccurrences(of: "www.", with: "") ?? "Open link")
                        .font(.caption)
                        .foregroundStyle(Palette.brandBlue(colorScheme).opacity(0.8))
                }
                .padding(.top, 4)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Open \(SharedText.normalized(item.title))")
            .accessibilityHint(savedURL?.absoluteString ?? "")
        } else {
            titleText
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var locationLine: some View {
        if let text = placeCaption {
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.brandBlue(colorScheme))
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .accessibilityLabel(text)
        }
    }

    private func refreshPlaceLine() async {
        let source = "\(item.urlString ?? "")|\(item.title)"
        let cached: ItemPlace.Fix?
        if item.placeSource == source, let lat = item.placeLatitude, let lon = item.placeLongitude {
            cached = ItemPlace.Fix(latitude: lat, longitude: lon, locality: item.placeLocality)
        } else {
            cached = nil
        }
        let fix = await ItemPlace.resolve(
            urlString: item.urlString,
            title: item.title,
            cached: cached,
            cacheKey: cached == nil ? nil : source
        )
        guard let fix else {
            placeCaption = nil
            return
        }
        if item.placeSource != source
            || item.placeLatitude != fix.latitude
            || item.placeLongitude != fix.longitude
            || item.placeLocality != fix.locality {
            item.placeLatitude = fix.latitude
            item.placeLongitude = fix.longitude
            item.placeLocality = fix.locality
            item.placeSource = source
        }
        let miles = homeBase.miles(to: fix.latitude, longitude: fix.longitude)
        placeCaption = ItemPlace.line(locality: fix.locality, miles: miles)
    }

    private var categoriesBinding: Binding<Set<ItemCategory>> {
        Binding(
            get: { Set(item.categories) },
            set: { newValue in
                var next = item.categories.filter { newValue.contains($0) }
                for cat in ItemCategory.allCases where newValue.contains(cat) && !next.contains(cat) {
                    next.append(cat)
                }
                item.categories = next
                PairSession.shared.noteLocalEdit(item, kind: "edit")
            }
        )
    }

    @ViewBuilder
    private var photosBlock: some View {
        VStack(spacing: 14) {
            if item.hasPhoto {
                stackedPhotoCard(deleteLabel: "Delete photo", onDelete: clearPhoto) {
                    Group {
                        if !isEditing, savedURL != nil {
                            Button(action: openSavedLink) {
                                ItemPhotoView(item: item, cornerRadius: 18, placeholderIconSize: 48)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 280)
                                    .clipped()
                                    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open link")
                            .accessibilityHint(savedURL?.absoluteString ?? "")
                        } else {
                            ItemPhotoView(item: item, cornerRadius: 18, placeholderIconSize: 48)
                                .frame(maxWidth: .infinity)
                                .frame(height: 280)
                                .clipped()
                        }
                    }
                }
            }
            // Keep Make public with Add photo, above Memories. Extra photos
            // are tall; putting these after them hid the controls on edit.
            if isEditing {
                MakePublicButton(isPublic: item.isPublic) {
                    CloudSync.shared.setItemPublic(item, isPublic: !item.isPublic)
                }
            }
            if isEditing, item.photoCount < ItemPhotos.maxCount {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 22, weight: .semibold))
                        Text(item.photoCount == 0 ? "Add photo" : "Add another photo")
                            .font(.headline)
                    }
                    .foregroundStyle(Palette.brandBlue(colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .appCard(cornerRadius: 12, scheme: colorScheme)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.photoCount == 0 ? "Add photo" : "Add another photo")
            }
            if item.hasAnyExtraPhotos {
                MemoriesHeading()
            }
            ForEach(1...ItemPhotos.maxExtraSlots, id: \.self) { slot in
                if let data = item.extraSlotData(slot), let image = UIImage(data: data) {
                    stackedBitmap(
                        image,
                        deleteLabel: "Delete photo \(slot + 1)",
                        onDelete: { clearExtraPhoto(slot: slot) }
                    )
                }
            }
        }
    }

    private func stackedBitmap(_ image: UIImage, deleteLabel: String, onDelete: @escaping () -> Void) -> some View {
        stackedPhotoCard(deleteLabel: deleteLabel, onDelete: onDelete) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(image.size, contentMode: .fit)
                .frame(maxWidth: .infinity)
        }
    }

    private func stackedPhotoCard<Content: View>(
        deleteLabel: String,
        onDelete: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack(alignment: .topTrailing) {
            content()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if isEditing {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.55))
                        .font(.system(size: 28, weight: .semibold))
                }
                .buttonStyle(.plain)
                .padding(14)
                .accessibilityLabel(deleteLabel)
            }
        }
    }

    private func clearPhoto() {
        item.imageData = nil
        item.imageAssetName = nil
        item.imageURLString = nil
        photoItem = nil
        PairSession.shared.noteLocalEdit(item, kind: "edit")
    }

    private func applyPickedPhoto(_ picked: PhotosPickerItem?) async {
        guard let picked else { return }
        guard !isApplyingPhoto else { return }
        isApplyingPhoto = true
        defer {
            isApplyingPhoto = false
            // Always clear the picker — including when at the 10-photo cap — so a
            // rejected pick cannot re-fire and hang the edit page.
            photoItem = nil
        }
        guard item.photoCount < ItemPhotos.maxCount else { return }
        guard let data = try? await picked.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = PhotoJPEG.compressed(image) else { return }
        guard item.appendPhotoData(jpeg) else { return }
        PairSession.shared.noteLocalEdit(item, kind: "edit")
    }

    private func clearExtraPhoto(slot: Int) {
        item.setExtraSlotData(slot, nil)
        PairSession.shared.noteLocalEdit(item, kind: "edit")
    }

    @ViewBuilder
    private func labeledField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func beginEditing() {
        draftTitle = item.title
        draftLink = item.urlString ?? ""
        draftNotes = item.notes
        draftBookingURL = item.bookingURL
        draftBookingLabel = item.bookingLabel
        let storedBooking = item.bookingURL.trimmingCharacters(in: .whitespacesAndNewlines)
        lastAutoFilledBookingURL = storedBooking.isEmpty ? "" : (
            BookingLinkBuilder.isAppGenerated(storedBooking)
                || BookingLinkBuilder.shouldReplace(
                    current: storedBooking,
                    lastGenerated: "",
                    originalLink: item.urlString ?? ""
                )
            ? storedBooking : ""
        )
        withAnimation(.easeInOut(duration: 0.2)) {
            isEditing = true
        }
        onEditingChange?(true)
    }

    private func commitEdits() {
        let trimmedTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            let cut = SharedText.cutTitle(SharedText.normalized(trimmedTitle), notes: SharedText.normalizedMultiline(draftNotes))
            item.title = cut.title
            item.notes = cut.notes
        } else {
            item.notes = SharedText.normalizedMultiline(draftNotes)
        }
        let trimmedLink = draftLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedLink.isEmpty {
            item.urlString = nil
        } else {
            item.urlString = OpenableURL.from(trimmedLink)?.absoluteString ?? trimmedLink
        }
        let booking = draftBookingURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if booking.isEmpty {
            item.bookingURL = ""
        } else {
            item.bookingURL = OpenableURL.from(booking)?.absoluteString ?? booking
        }
        item.bookingLabel = draftBookingLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        bookingFillGeneration += 1
        PairSession.shared.noteLocalEdit(item, kind: "edit")
        withAnimation(.easeInOut(duration: 0.2)) {
            isEditing = false
        }
        onEditingChange?(false)
    }

    private func deleteThisItem() {
        didDelete = true
        isEditing = false
        onEditingChange?(false)
        ItemDeletion.perform(item, in: modelContext)
        dismiss()
    }

    @MainActor
    private func fillBookingLink(pill: String) async {
        bookingFillGeneration += 1
        let generation = bookingFillGeneration
        let original = draftLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let linkChanged = !BookingLinkBuilder.urlsEqual(original, item.urlString ?? "")
        let cached: ItemPlace.Fix?
        if !linkChanged, let lat = item.placeLatitude, let lon = item.placeLongitude {
            cached = ItemPlace.Fix(latitude: lat, longitude: lon, locality: item.placeLocality)
        } else {
            cached = nil
        }
        let immediate = BookingLinkFill.snapshotPlace(title: title, link: original, cached: cached)
        guard applyBookingFill(pill: pill, title: title, original: original, place: immediate) else { return }
        if pill.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        if cached != nil { return }
        let filledURL = lastAutoFilledBookingURL
        let fix = await ItemPlace.resolve(
            urlString: original.isEmpty ? nil : original,
            title: title,
            cached: nil,
            cacheKey: nil
        )
        guard generation == bookingFillGeneration else { return }
        guard isEditing else { return }
        guard BookingCTA.isSelected(draftBookingLabel, option: pill) else { return }
        guard BookingLinkBuilder.urlsEqual(draftBookingURL, filledURL) else { return }
        let refined = BookingLinkFill.fromFix(fix)
        _ = applyBookingFill(pill: pill, title: title, original: original, place: refined)
    }

    @MainActor
    private func applyBookingFill(
        pill: String,
        title: String,
        original: String,
        place: BookingLinkBuilder.Place
    ) -> Bool {
        guard let result = BookingLinkBuilder.applyPill(
            pill,
            currentURL: draftBookingURL,
            lastGenerated: lastAutoFilledBookingURL,
            title: title,
            originalLink: original,
            place: place,
            stay22AID: pairSession.stay22AID,
            amazonTag: pairSession.amazonTag,
            creatorHandle: pairSession.creatorHandle
        ) else { return false }
        draftBookingURL = result.url
        lastAutoFilledBookingURL = result.lastGenerated
        return true
    }
}

enum PhotoJPEG {
    static func compressed(_ image: UIImage, maxSide: CGFloat = 1600, quality: CGFloat = 0.82) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scaled: UIImage
        if longest > maxSide {
            let scale = maxSide / longest
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: size)
            scaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        } else {
            scaled = image
        }
        return scaled.jpegData(compressionQuality: quality)
    }
}

struct DoneCheckButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isDone: Bool
    var size: CGFloat = 34
    var name: String? = nil

    var body: some View {
        Button {
            withAnimation(.spring(duration: 0.28)) {
                isDone.toggle()
            }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(isDone ? Palette.brandBlue(colorScheme) : Color.secondary.opacity(0.55))
                    .scaleEffect(isDone ? 1.06 : 1)
                if let name {
                    Text(name)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: name == nil ? size + 8 : 48, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Done")
        .accessibilityAddTraits(isDone ? .isSelected : [])
    }
}

struct PartnerHeartButton: View {
    let name: String
    var isOn: Bool
    var interactive: Bool = true
    var size: CGFloat = 34
    var onTap: (() -> Void)? = nil

    var body: some View {
        Group {
            if interactive {
                Button {
                    withAnimation(.spring(duration: 0.28)) {
                        onTap?()
                    }
                } label: {
                    heartMark
                }
                .buttonStyle(.borderless)
            } else {
                heartMark
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("\(name) heart")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var heartMark: some View {
        VStack(spacing: 1) {
            Image(systemName: isOn ? "heart.fill" : "heart")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isOn ? heartPink : Color.secondary.opacity(0.55))
                .scaleEffect(isOn ? 1.06 : 1)
            Text(name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 48, minHeight: 44)
        .contentShape(Rectangle())
    }
}

struct AddItemView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(PairSession.self) private var pairSession
    @Query private var items: [TodoItem]
    var category: ItemCategory

    @State private var title = ""
    @State private var urlString = ""
    @State private var notes = ""
    @State private var bookingURL = ""
    @State private var bookingLabel = ""
    @State private var lastAutoFilledBookingURL = ""
    @State private var bookingFillGeneration = 0
    @State private var selectedCategories: Set<ItemCategory> = [.places]
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var makePublic = false
    @State private var isLoadingMeta = false
    @State private var isSaving = false
    @State private var lastFetchedLink = ""
    @State private var showDesktopInbox = false
    @State private var pendingDesktopItem: DesktopInboxItem?
    @Bindable private var desktopInbox = DesktopInboxStore.shared

    private var resolvedLink: String? {
        OpenableURL.from(urlString)?.absoluteString
            ?? OpenableURL.from(title)?.absoluteString
            ?? OpenableURL.from(notes)?.absoluteString
    }

    private var canSave: Bool {
        !isLoadingMeta && !isSaving && (
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || resolvedLink != nil
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if desktopInbox.pendingCount > 0 {
                    Section {
                        Button {
                            showDesktopInbox = true
                        } label: {
                            HStack {
                                Label(
                                    "From desktop (\(desktopInbox.pendingCount))",
                                    systemImage: "desktopcomputer"
                                )
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .accessibilityLabel("From desktop, \(desktopInbox.pendingCount) pending")
                    }
                }

                Section {
                    NavigationLink {
                        FindIdeasView(
                            startingCategories: selectedCategories.isEmpty ? [category] : selectedCategories,
                            items: items
                        ) { preview in
                            applyFindIdeasPreview(preview)
                        }
                    } label: {
                        Label("Find Ideas", systemImage: "magnifyingglass")
                    }
                }

                Section {
                    TextField("https://", text: $urlString)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit {
                            Task { await prepareAndSave() }
                        }
                    if isLoadingMeta {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Getting title, photo, and notes…")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Or Paste a link")
                        .font(.system(size: 12))
                }

                Section {
                    MakePublicButton(isPublic: makePublic) {
                        makePublic.toggle()
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        if let photoData, let uiImage = UIImage(data: photoData) {
                            HStack(spacing: 12) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Photo added")
                                        .foregroundStyle(.primary)
                                    Text("Tap to change")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        } else {
                            Label("Add photo", systemImage: "photo.badge.plus")
                        }
                    }
                    .accessibilityLabel(photoData == nil ? "Add photo" : "Change photo")

                    if photoData != nil {
                        Button("Remove photo", role: .destructive) {
                            photoItem = nil
                            photoData = nil
                        }
                    }

                    TextField("Title", text: $title, axis: .vertical)
                        .lineLimit(1...4)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 8) {
                            TextField("Booking / shop link (optional)", text: $bookingURL)
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                .autocorrectionDisabled()
                            BookingLinkPreviewButton(urlString: bookingURL)
                        }
                        BookingLabelPills(selection: $bookingLabel, onPillTap: { pill in
                            Task { await fillBookingLink(pill: pill) }
                        })
                    }
                    CategoryPickerGrid(selection: $selectedCategories, compact: true)
                } header: {
                    Text("Details")
                        .font(.system(size: 12))
                }
            }
            .font(.system(size: 15.5))
            .navigationTitle("Add item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Add item")
                        .font(.system(size: 25.5, weight: .bold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 16))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await prepareAndSave() }
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showDesktopInbox) {
                DesktopInboxView { item in
                    showDesktopInbox = false
                    pendingDesktopItem = item
                    urlString = item.url
                    if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        title = item.title
                    }
                }
            }
            .task {
                await desktopInbox.refresh(pairID: pairSession.pairID)
            }
            .onAppear { selectedCategories = [category] }
            .onDisappear { bookingFillGeneration += 1 }
            .onChange(of: photoItem) { _, newItem in
                Task { await loadPickedPhoto(newItem) }
            }
            .onChange(of: urlString) { _, _ in
                guard let link = resolvedLink, link != lastFetchedLink else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    guard resolvedLink == link else { return }
                    await enrichFromPage(saveIfReady: false)
                }
            }
        }
        .tint(Palette.brandBlue(colorScheme))
    }

    @MainActor
    private func applyFindIdeasPreview(_ preview: FindIdeasPagePreview) {
        let link = OpenableURL.from(preview.urlString)?.absoluteString ?? preview.urlString
        urlString = link
        lastFetchedLink = link
        if let pageTitle = preview.title?.trimmingCharacters(in: .whitespacesAndNewlines), !pageTitle.isEmpty {
            title = pageTitle
            selectedCategories.insert(ItemCategory.guessed(urlString: link, title: pageTitle))
        }
        if let pageNotes = preview.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !pageNotes.isEmpty {
            notes = pageNotes
        }
        if let jpeg = preview.imageJPEG {
            photoData = jpeg
        }
        if XShareText.isXURL(link) || XShareText.needsCleanup(title: title) {
            let split = XShareText.refine(title: title, notes: notes)
            if !split.title.isEmpty { title = split.title }
            notes = split.notes
        }
        if TikTokShareText.isTikTokURL(link) || TikTokShareText.needsCleanup(title: title) {
            let split = TikTokShareText.refine(title: title, notes: notes)
            if !split.title.isEmpty { title = split.title }
            notes = split.notes
        }
        let cut = SharedText.cutTitle(title, notes: notes)
        title = cut.title
        notes = cut.notes
        // If the browser capture missed the photo, fall back to a normal fetch.
        if photoData == nil {
            Task { await enrichFromPage(saveIfReady: false) }
        }
    }

    private func loadPickedPhoto(_ picked: PhotosPickerItem?) async {
        guard let picked else { return }
        guard let data = try? await picked.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = PhotoJPEG.compressed(image) else { return }
        photoData = jpeg
    }

    @MainActor
    private func prepareAndSave() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        if let link = resolvedLink {
            urlString = link
        }

        if resolvedLink != nil {
            await enrichFromPage(saveIfReady: false)
        }
        saveOnce()
    }

    @MainActor
    private func enrichFromPage(saveIfReady: Bool) async {
        guard let link = resolvedLink else {
            if saveIfReady { saveOnce() }
            return
        }
        urlString = link
        // Always re-fetch when photo is still missing — title-only success used to
        // short-circuit and leave X/link previews without an image.
        if lastFetchedLink == link,
           !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           photoData != nil {
            if saveIfReady { saveOnce() }
            return
        }
        isLoadingMeta = true
        lastFetchedLink = link
        let meta = await PageMetadata.fetch(from: link)
        if InstagramShareText.isInstagramURL(link) {
            let split = InstagramShareText.split(from: [
                title,
                notes,
                meta.title ?? "",
                meta.description ?? "",
            ])
            if !split.title.isEmpty {
                title = split.title
                selectedCategories.insert(ItemCategory.guessed(urlString: link, title: split.title + " " + split.notes))
            }
            notes = split.notes
        } else if FacebookShareText.isFacebookURL(link) {
            if PageMetadata.isPlaceholderTitle(title), let pageTitle = meta.title, !pageTitle.isEmpty {
                title = pageTitle
            }
            let split = FacebookShareText.split(from: [
                title,
                notes,
                meta.title ?? "",
                meta.description ?? "",
            ])
            if !split.title.isEmpty {
                title = split.title
                selectedCategories.insert(ItemCategory.guessed(urlString: link, title: split.title + " " + split.notes))
            }
            notes = split.notes
        } else if XShareText.isXURL(link) || XShareText.needsCleanup(title: title) {
            let split = XShareText.split(from: [
                title,
                notes,
                meta.title ?? "",
                meta.description ?? "",
            ])
            if !split.title.isEmpty {
                title = split.title
                selectedCategories.insert(ItemCategory.guessed(urlString: link, title: split.title + " " + split.notes))
            }
            notes = split.notes
        } else if TikTokShareText.isTikTokURL(link) || TikTokShareText.needsCleanup(title: title) {
            let split = TikTokShareText.split(from: [
                title,
                notes,
                meta.title ?? "",
                meta.description ?? "",
            ])
            if !split.title.isEmpty {
                title = split.title
                selectedCategories.insert(ItemCategory.guessed(urlString: link, title: split.title + " " + split.notes))
            }
            notes = split.notes
        } else {
            if PageMetadata.isPlaceholderTitle(title), let pageTitle = meta.title, !pageTitle.isEmpty {
                title = pageTitle
                selectedCategories.insert(ItemCategory.guessed(urlString: link, title: pageTitle))
            }
            if notes.isEmpty, let description = meta.description, !description.isEmpty {
                notes = description
            }
        }
        let cut = SharedText.cutTitle(title, notes: notes)
        title = cut.title
        notes = cut.notes
        // Keep the clean link even if metadata parsing touched other fields.
        urlString = link
        if photoData == nil, let image = meta.image, let jpeg = PhotoJPEG.compressed(image) {
            photoData = jpeg
        }
        isLoadingMeta = false
        if saveIfReady {
            saveOnce()
        }
    }

    @MainActor
    private func saveOnce() {
        var trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var trimmedLink = resolvedLink ?? ""

        if let extracted = OpenableURL.firstRawHTTPURL(in: trimmedTitle) {
            trimmedTitle = trimmedTitle.replacingOccurrences(of: extracted, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLink.isEmpty {
                trimmedLink = OpenableURL.from(extracted)?.absoluteString ?? extracted
            }
        }
        if let clean = OpenableURL.from(trimmedLink) {
            trimmedLink = clean.absoluteString
        }
        if trimmedTitle.isEmpty, let url = URL(string: trimmedLink) {
            trimmedTitle = url.host?.replacingOccurrences(of: "www.", with: "") ?? "Saved link"
        }
        guard !trimmedTitle.isEmpty else { return }

        let cut = SharedText.cutTitle(SharedText.normalized(trimmedTitle), notes: SharedText.reflowNotes(notes))
        let chosen = selectedCategories.isEmpty ? [category] : ItemCategory.allCases.filter { selectedCategories.contains($0) }
        let primary = chosen.first ?? category
        let nextSortOrder = (items.filter {
            ($0.pairID == PairSession.shared.pairID || $0.pairID.isEmpty || PairSession.shared.pairID == nil)
                && $0.belongs(to: primary)
        }.map(\.sortOrder).min() ?? 0) - 1
        let item = TodoItem(
            title: cut.title,
            category: primary,
            categories: chosen,
            urlString: trimmedLink.lowercased().hasPrefix("http") ? trimmedLink : nil,
            imageData: photoData,
            notes: cut.notes,
            sortOrder: nextSortOrder,
            pairID: PairSession.shared.pairID
        )
        let booking = bookingURL.trimmingCharacters(in: .whitespacesAndNewlines)
        item.bookingURL = booking.isEmpty ? "" : (OpenableURL.from(booking)?.absoluteString ?? booking)
        item.bookingLabel = bookingLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        item.isPublic = makePublic
        if makePublic, let pairID = PairSession.shared.pairID {
            item.publicItemID = PublicPairIdentity.cloneItemID(
                original: item.id,
                privatePairID: pairID
            ).uuidString
        }
        modelContext.insert(item)
        PairSession.shared.noteLocalEdit(item, kind: "add")
        if let desktop = pendingDesktopItem {
            let pairID = PairSession.shared.pairID
            Task { await DesktopInboxStore.shared.consume(desktop, pairID: pairID) }
            pendingDesktopItem = nil
        }
        dismiss()
    }

    @MainActor
    private func fillBookingLink(pill: String) async {
        bookingFillGeneration += 1
        let generation = bookingFillGeneration
        let original = (resolvedLink ?? urlString).trimmingCharacters(in: .whitespacesAndNewlines)
        let itemTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let immediate = BookingLinkFill.snapshotPlace(title: itemTitle, link: original, cached: nil)
        guard applyBookingFill(pill: pill, title: itemTitle, original: original, place: immediate) else { return }
        if pill.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        let filledURL = lastAutoFilledBookingURL
        let fix = await ItemPlace.resolve(
            urlString: original.isEmpty ? nil : original,
            title: itemTitle,
            cached: nil,
            cacheKey: nil
        )
        guard generation == bookingFillGeneration else { return }
        guard BookingCTA.isSelected(bookingLabel, option: pill) else { return }
        guard BookingLinkBuilder.urlsEqual(bookingURL, filledURL) else { return }
        let refined = BookingLinkFill.fromFix(fix)
        _ = applyBookingFill(pill: pill, title: itemTitle, original: original, place: refined)
    }

    @MainActor
    private func applyBookingFill(
        pill: String,
        title: String,
        original: String,
        place: BookingLinkBuilder.Place
    ) -> Bool {
        guard let result = BookingLinkBuilder.applyPill(
            pill,
            currentURL: bookingURL,
            lastGenerated: lastAutoFilledBookingURL,
            title: title,
            originalLink: original,
            place: place,
            stay22AID: pairSession.stay22AID,
            amazonTag: pairSession.amazonTag,
            creatorHandle: pairSession.creatorHandle
        ) else { return false }
        bookingURL = result.url
        lastAutoFilledBookingURL = result.lastGenerated
        return true
    }
}

struct ItemPhotoView: View {
    @Environment(\.colorScheme) private var colorScheme
    let item: TodoItem
    var cornerRadius: CGFloat = 12
    var placeholderIconSize: CGFloat = 22

    var body: some View {
        Group {
            if let data = item.imageData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else if let name = item.imageAssetName, !name.isEmpty {
                Image(name)
                    .resizable()
                    .scaledToFill()
            } else if let s = item.imageURLString, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        ZStack {
                            Palette.canvas(colorScheme)
                            ProgressView()
                        }
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .center)
        .clipped()
        .background(Palette.canvas(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            Palette.canvas(colorScheme)
            Image(systemName: item.category.systemImage)
                .font(.system(size: placeholderIconSize))
                .foregroundStyle(item.category.iconColor)
        }
    }
}

private struct WindowCanvas: UIViewRepresentable {
    var color: UIColor

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            uiView.window?.backgroundColor = color
            uiView.window?.rootViewController?.view.backgroundColor = color
        }
    }
}

#Preview("Light") {
    ContentView()
        .modelContainer(for: TodoItem.self, inMemory: true)
}

#Preview("Dark") {
    ContentView()
        .modelContainer(for: TodoItem.self, inMemory: true)
        .preferredColorScheme(.dark)
}
