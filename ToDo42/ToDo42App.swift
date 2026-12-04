import SwiftUI
import SwiftData
import UIKit
import UserNotifications

@main
struct ToDo42App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let modelContainer: ModelContainer = {
        // Keep lists on the phone. Pairing uses CloudKit by itself; SwiftData
        // must not switch to an empty iCloud store when that entitlement is on.
        let config = ModelConfiguration(cloudKitDatabase: .none)
        let container = try! ModelContainer(for: TodoItem.self, configurations: config)
        ItemStore.purgeBlankTitleGhosts(in: container.mainContext)
        ItemStore.deduplicate(in: container.mainContext)
        ItemStore.deduplicateContentTwins(in: container.mainContext)
        AppDelegate.sharedModelContainer = container
        return container
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .background(PaletteHost())
                .environment(PairSession.shared)
                .environment(CategoryNames.shared)
                .environment(HomeBase.shared)
                // Always use the dark look — light mode washes out the canvas/photos.
                .preferredColorScheme(.dark)
        }
        .modelContainer(modelContainer)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set from `ToDo42App` so background pushes can sync before the fetch budget ends.
    static var sharedModelContainer: ModelContainer?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        if let remote = launchOptions?[.remoteNotification] as? [AnyHashable: Any],
           let itemID = ItemOpenLink.itemID(from: remote) {
            Task { @MainActor in
                PairSession.shared.pendingOpenItemID = itemID
            }
        }
        // Visible in Xcode console — proves which binary launched.
        print(">>> Save4Two AppBuild \(AppBuild.number) SRC <<<")
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let itemID = ItemOpenLink.itemID(from: info) else { return }
        await MainActor.run {
            PairSession.shared.pendingOpenItemID = itemID
            NotificationCenter.default.post(name: .todo42OpenItem, object: itemID)
        }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        NotificationCenter.default.post(name: .todo42CloudPush, object: userInfo)
        guard let container = AppDelegate.sharedModelContainer else {
            completionHandler(.noData)
            return
        }
        Task { @MainActor in
            await CloudSync.shared.handleRemoteNotification(
                modelContext: container.mainContext,
                userInfo: userInfo
            )
            if let itemID = PairSession.shared.pendingOpenItemID {
                NotificationCenter.default.post(name: .todo42OpenItem, object: itemID)
            }
            completionHandler(.newData)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Avoid a double banner while the app is open: CloudKit already
        // delivered this push, and the fetch posts a local notice next.
        if notification.request.trigger is UNPushNotificationTrigger,
           UIApplication.shared.applicationState == .active {
            return []
        }
        return [.banner, .sound]
    }
}

extension Notification.Name {
    static let todo42CloudPush = Notification.Name("todo42CloudPush")
    static let todo42OpenItem = Notification.Name("todo42OpenItem")
}

private struct PaletteHost: View {
    var body: some View {
        AppCanvasBackground()
            .ignoresSafeArea()
    }
}
