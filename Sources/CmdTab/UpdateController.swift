import Sparkle

@MainActor
final class UpdateController {
    static let shared = UpdateController()

    private let updaterController: SPUStandardUpdaterController

    private init() {
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }

    @objc func checkForUpdates() {
        updaterController.checkForUpdates(nil)
    }
}
