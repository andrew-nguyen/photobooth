import SwiftUI

@main
struct PhotoboothApp: App {
    @State private var services: AppServices
    @State private var router: AppRouter

    init() {
        // Unit tests are hosted by the app; don't start the camera/Keychain-backed services for them.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let services = isTesting ? AppServices.fakes() : AppServices.live()
        _services = State(initialValue: services)
        _router = State(initialValue: AppRouter(services: services))
    }

    var body: some Scene {
        WindowGroup {
            RootView(router: router)
                .environment(services)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
