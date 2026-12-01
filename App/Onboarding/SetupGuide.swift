import AVKit
import SwiftUI

/// The five setup steps as a looping silent video. It plays inside the keyboard setup screen,
/// and when the user leaves for iOS Settings it carries on in Picture in Picture, floating
/// over Settings. The app cannot see what the user does there, so the steps advance on a timer.
@MainActor
final class SetupGuide: NSObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var pip: AVPictureInPictureController?

    override init() {
        super.init()
        guard let url = Bundle.main.url(forResource: "setup-guide", withExtension: "mp4") else { return }
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.allowsExternalPlayback = false
    }

    /// Called once the video's layer is on screen.
    func attach(_ layer: AVPlayerLayer) {
        guard pip == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        // Leaving the app for Settings while the guide is playing starts it floating.
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        pip = controller
    }

    func play() {
        // Picture in Picture needs a playback audio session, even for a silent video. Mixing
        // leaves the user's music alone.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        player.seek(to: .zero)
        player.play()
    }

    /// Back in the app: the floating guide is no longer needed.
    func stop() {
        pip?.stopPictureInPicture()
        player.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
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
