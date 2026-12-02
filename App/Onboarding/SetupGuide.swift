import AVKit
import SwiftUI

/// The five setup steps as a looping silent video. It plays inside the keyboard setup screen,
/// and when the user leaves for iOS Settings it carries on in Picture in Picture, floating
/// over Settings. The app cannot see what the user does there, so the steps advance on a timer.
@MainActor
final class SetupGuide: NSObject, AVPictureInPictureControllerDelegate {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var pip: AVPictureInPictureController?
    /// Which of the two videos is loaded: Ink (dark) or Paper (light).
    private var loadedDark: Bool?
    /// True between play() and stop(): the guide's screen is up and the video should run.
    private var active = false

    /// Called once the video's layer is on screen.
    func attach(_ layer: AVPlayerLayer) {
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        // No skip or scrub buttons: it's a guide, not a video to watch. iOS still shows its
        // own close and return buttons briefly, then fades them until the window is tapped.
        controller?.requiresLinearPlayback = true
        controller?.delegate = self
        // play() may have run before the layer was on screen.
        controller?.canStartPictureInPictureAutomaticallyFromInline = active
        pip = controller
    }

    /// Starts the video in the screen's appearance. The video is chosen here and nowhere else:
    /// iOS flips the appearance while it snapshots an app going to the background, and swapping
    /// the video then would close the floating window it had just opened.
    func play(dark: Bool) {
        load(dark: dark)
        active = true
        // Picture in Picture needs a playback audio session, even for a silent video. Mixing
        // leaves the user's music alone.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        // Only while this screen is showing does leaving the app start the floating guide.
        pip?.canStartPictureInPictureAutomaticallyFromInline = true
        player.seek(to: .zero)
        player.play()
    }

    /// Back in the app, or past this step: the floating guide closes and can't start again.
    func stop() {
        active = false
        pip?.canStartPictureInPictureAutomaticallyFromInline = false
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        player.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    var isFloating: Bool { pip?.isPictureInPictureActive == true }

    private func load(dark: Bool) {
        guard loadedDark != dark,
            let url = Bundle.main.url(forResource: dark ? "setup-guide-dark" : "setup-guide-light", withExtension: "mp4")
        else { return }
        loadedDark = dark
        looper?.disableLooping()
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.allowsExternalPlayback = false
    }

    /// Tapping the window's return button brings the user back to the setup screen.
    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void
    ) {
        completion(true)
    }
}

/// Shows the guide's video in a SwiftUI screen.
struct SetupGuidePlayer: UIViewRepresentable {
    let guide: SetupGuide

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = guide.player
        view.playerLayer.videoGravity = .resizeAspect
        guide.attach(view.playerLayer)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {}

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
