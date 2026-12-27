import AVFoundation
import Foundation

final class SoundPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = SoundPlayer()

    private var player: AVAudioPlayer?
    private var queue: [URL] = []

    func play(files: [String], in folder: URL) {
        stop()
        queue = files.compactMap { filename in
            guard let url = mediaURL(filename, in: folder) else { return nil }
            return url
        }
        playNext()
    }

    func play(file: String, in folder: URL) {
        play(files: [file], in: folder)
    }

    func stop() {
        player?.stop()
        player = nil
        queue.removeAll()
    }

    private func playNext() {
        guard !queue.isEmpty else { return }
        let url = queue.removeFirst()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            next.prepareToPlay()
            player = next
            next.play()
        } catch {
            playNext()
        }
    }

    private func mediaURL(_ filename: String, in folder: URL) -> URL? {
        let name = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("..") else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        playNext()
    }
}
