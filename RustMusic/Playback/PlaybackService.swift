import AVFoundation
import MediaPlayer
import UIKit

/// La lecture en arrière-plan, côté système : session audio (interruptions, casque débranché),
/// centre « À l'écoute » (écran verrouillé, Centre de contrôle, CarPlay, montre) et ses commandes,
/// et le point de reprise gardé quand l'app passe en arrière-plan.
///
/// Les commandes du système passent par le lecteur, donc vont à la sortie qui joue : pendant
/// l'écoute sur un appareil du réseau, « lecture » le pilote lui, au lieu de relancer aussi l'iPhone.
final class PlaybackService {
    private unowned let player: Player
    private var tokens: [NSObjectProtocol] = []
    /// L'iPhone jouait quand une interruption (appel, alarme) a commencé.
    private var resumeAfterInterruption = false

    /// La pochette affichée, et celle qu'on est en train de charger (par chemin).
    private var artworkPath: String?
    private var artwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?
    /// Côté de la pochette décodée, en pixels : l'écran verrouillé en grand.
    private static let artworkPixels = 1024

    init(player: Player) {
        self.player = player
        configureSession()
        observeSession()
        registerCommands()
    }

    // MARK: Session audio

    /// Musique : lecture en arrière-plan, écran verrouillé, AirPlay.
    private func configureSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
    }

    /// Juste avant de lancer la lecture sur l'iPhone.
    func activate() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func observeSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        tokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = (info[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            MainActor.assumeIsolated { self?.interruption(type, options: options) }
        })
        tokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            MainActor.assumeIsolated { self?.routeChanged(reason) }
        })
        tokens.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.configureSession() }
        })
        // Le point de reprise, gardé tout de suite : l'app peut être fermée en arrière-plan
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.player.saveResumePointNow() }
            })
        }
    }

    private func interruption(_ type: AVAudioSession.InterruptionType?, options: AVAudioSession.InterruptionOptions) {
        switch type {
        case .began:
            // Le système a déjà coupé le son : on note seulement s'il faudra reprendre
            resumeAfterInterruption = player.isPlayingHere
            player.pauseHere()
        case .ended:
            if resumeAfterInterruption, options.contains(.shouldResume) { player.resumePlayback() }
            resumeAfterInterruption = false
        default:
            break
        }
    }

    /// Casque débranché (ou Bluetooth perdu) : pause, comme partout.
    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        if reason == .oldDeviceUnavailable { player.pauseHere() }
    }

    // MARK: Commandes du système

    private func registerCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.resumePlayback() }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.pausePlayback() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.togglePlay() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.previous() }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let seconds = e.positionTime
            MainActor.assumeIsolated { self?.player.seek(to: seconds) }
            return .success
        }
        for unused in [c.skipForwardCommand, c.skipBackwardCommand, c.seekForwardCommand, c.seekBackwardCommand,
                       c.likeCommand, c.dislikeCommand, c.bookmarkCommand, c.changeRepeatModeCommand, c.changeShuffleModeCommand] {
            unused.isEnabled = false
        }
    }

    /// Ce qu'on peut faire depuis l'écran verrouillé, selon la file.
    private func updateCommands() {
        let c = MPRemoteCommandCenter.shared()
        let loaded = player.current != nil
        c.playCommand.isEnabled = loaded
        c.pauseCommand.isEnabled = loaded
        c.togglePlayPauseCommand.isEnabled = loaded
        c.nextTrackCommand.isEnabled = player.hasNext
        c.previousTrackCommand.isEnabled = loaded
        c.changePlaybackPositionCommand.isEnabled = loaded && player.duration > 0
    }

    // MARK: À l'écoute

    /// Le morceau, la durée, la position et la vitesse (le système fait avancer la position seul).
    func update() {
        updateCommands()
        let center = MPNowPlayingInfoCenter.default()
        guard let track = player.current else {
            center.nowPlayingInfo = nil
            artworkTask?.cancel()
            artworkTask = nil
            artworkPath = nil
            artwork = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.clock.position,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: player.index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: player.queue.count,
        ]
        if let artist = track.artist { info[MPMediaItemPropertyArtist] = artist }
        if let album = track.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if let albumArtist = track.albumArtist { info[MPMediaItemPropertyAlbumArtist] = albumArtist }
        if player.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = player.duration }
        if track.thumbnailPath == artworkPath, let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = info
        loadArtwork(for: track)
    }

    /// La pochette en grand, chargée une fois par morceau. Par le pipeline des images : en-têtes de
    /// session et jeton renouvelé, cache disque partagé avec l'app et le widget, et décodage hors
    /// du fil principal, réduit à ce qu'affichent l'écran verrouillé et CarPlay.
    private func loadArtwork(for track: Track) {
        guard track.thumbnailPath != artworkPath else { return }
        artworkTask?.cancel()
        artworkPath = track.thumbnailPath
        artwork = nil
        guard let url = player.client.coverURL(track.thumbnailPath, full: true) else { return }
        let client = player.client
        let path = track.thumbnailPath
        artworkTask = Task { [weak self] in
            guard let image = try? await ImagePipeline.shared.image(url, pixels: Self.artworkPixels, client: client),
                  let self, !Task.isCancelled, self.artworkPath == path
            else { return }
            self.artwork = Self.makeArtwork(image)
            self.update()
        }
    }

    /// Hors du fil principal : le système demande l'image depuis le fil qu'il veut.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
