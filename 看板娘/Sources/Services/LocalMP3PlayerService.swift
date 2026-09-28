//
//  LocalMP3PlayerService.swift
//  看板娘
//
//  本地 MP3 文件播放服务
//

import AVFoundation
import Foundation

enum LocalMP3PlayerError: LocalizedError {
    case missingBookmark
    case bookmarkStale
    case fileNotFound
    case unreadableFile
    case unsupportedFile
    case playerOpenFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingBookmark:
            return "尚未选择 MP3 文件"
        case .bookmarkStale:
            return "MP3 文件授权已失效，请重新选择文件"
        case .fileNotFound:
            return "MP3 文件不存在"
        case .unreadableFile:
            return "MP3 文件不可读或无访问权限"
        case .unsupportedFile:
            return "请选择 .mp3 文件"
        case let .playerOpenFailed(reason):
            return "MP3 文件打开失败：\(reason)"
        }
    }
}

@MainActor
final class LocalMP3PlayerService: NSObject, AVAudioPlayerDelegate {
    static let shared = LocalMP3PlayerService()

    private var player: AVAudioPlayer?
    private var scopedURL: URL?
    private var activeTriggerId: UUID?
    private var onFinish: ((UUID, Error?) -> Void)?

    var isPlaying: Bool { player?.isPlaying == true }
    var activeTriggerID: UUID? { activeTriggerId }

    func play(
        bookmarkData: Data?,
        triggerId: UUID,
        onFinish: @escaping (UUID, Error?) -> Void
    ) throws {
        stop()

        guard let bookmarkData else {
            throw LocalMP3PlayerError.missingBookmark
        }

        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )

        guard !isStale else {
            throw LocalMP3PlayerError.bookmarkStale
        }

        guard url.pathExtension.lowercased() == "mp3" else {
            throw LocalMP3PlayerError.unsupportedFile
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LocalMP3PlayerError.fileNotFound
        }

        guard url.startAccessingSecurityScopedResource() else {
            throw LocalMP3PlayerError.unreadableFile
        }

        guard FileManager.default.isReadableFile(atPath: url.path) else {
            url.stopAccessingSecurityScopedResource()
            throw LocalMP3PlayerError.unreadableFile
        }

        scopedURL = url

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = UserDefaults.standard.bool(forKey: "petMuted") ? 0 : 1
            player.currentTime = 0
            player.prepareToPlay()

            self.player = player
            self.activeTriggerId = triggerId
            self.onFinish = onFinish

            guard player.play() else {
                cleanupScopedResource()
                throw LocalMP3PlayerError.unreadableFile
            }
        } catch {
            cleanupScopedResource()
            throw LocalMP3PlayerError.playerOpenFailed(error.localizedDescription)
        }
    }

    func stop() {
        player?.stop()
        cleanupScopedResource()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.handlePlaybackFinished(error: flag ? nil : LocalMP3PlayerError.unreadableFile)
        }
    }

    private func handlePlaybackFinished(error: Error?) {
        guard let activeTriggerId else {
            cleanupScopedResource()
            return
        }

        let finish = onFinish
        cleanupScopedResource()
        finish?(activeTriggerId, error)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            self?.handlePlaybackFinished(error: error ?? LocalMP3PlayerError.unreadableFile)
        }
    }

    private func cleanupScopedResource() {
        player?.delegate = nil
        player = nil
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        activeTriggerId = nil
        onFinish = nil
    }
}
