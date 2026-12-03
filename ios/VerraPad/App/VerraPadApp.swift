import SwiftUI
import VerraCore

@main
struct VerraPadApp: App {
    @State private var library = HostLibrary(store: KeychainHostStore())
    @State private var activeHost: PairedHost?
    @State private var pendingLinkCode: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let host = activeHost {
                    SessionView(
                        host: host,
                        initialLinkCode: pendingLinkCode,
                        library: library,
                        onDisconnect: {
                            pendingLinkCode = nil
                            activeHost = nil
                        }
                    )
                    .ignoresSafeArea()
                    .statusBarHidden(true)
                } else {
                    HostListView(
                        library: library,
                        onConnect: { host, linkCode in
                            pendingLinkCode = linkCode
                            activeHost = host
                        }
                    )
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
