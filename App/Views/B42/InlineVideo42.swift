import SwiftUI
import AVKit
import UIKit

// Build 42 (owner IMG_9211: the inline player had no full-screen button): every inline clip player is the system
// player controller (AVPlayerViewController) embedded in place — its own full-screen button, AirPlay, the scrubber —
// instead of SwiftUI's VideoPlayer. Going full screen allows landscape (it turns with the phone); closing it returns
// the app to portrait. The same AVPlayer carries on, so the playback position is kept.

extension Notification.Name {
    static let i24VideoFullScreenEnded = Notification.Name("i24VideoFullScreenEnded")
}

/// Which orientations the app allows right now (read by the app delegate).
@MainActor
enum OrientationGate {
    /// True while a video is full screen.
    static var videoFullScreen = false
    static var mask: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }   // iPad / Mac: every orientation, Split View
        return videoFullScreen ? .allButUpsideDown : .portrait
    }

    static func update(fullScreen: Bool) {
        videoFullScreen = fullScreen
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if !fullScreen { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in } }
        }
        if !fullScreen { NotificationCenter.default.post(name: .i24VideoFullScreenEnded, object: nil) }
    }
}

struct InlineSystemPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.showsPlaybackControls = true
        vc.videoGravity = .resizeAspect
        vc.allowsPictureInPicturePlayback = true
        vc.entersFullScreenWhenPlaybackBegins = false
        vc.exitsFullScreenWhenPlaybackEnds = true
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
    }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            MainActor.assumeIsolated { OrientationGate.update(fullScreen: true) }
        }
        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            // Keep playing inline after the full-screen view closes (same player, same position).
            let wasPlaying = playerViewController.player?.timeControlStatus == .playing
            coordinator.animate(alongsideTransition: nil) { _ in
                MainActor.assumeIsolated {
                    OrientationGate.update(fullScreen: false)
                    if wasPlaying { playerViewController.player?.play() }
                }
            }
        }
    }
}

/// The full-screen system player presented on its own (pushed goal videos): landscape allowed while it is open.
final class RotatingPlayerController: AVPlayerViewController {
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        OrientationGate.update(fullScreen: true)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { OrientationGate.update(fullScreen: false) }
    }
}
