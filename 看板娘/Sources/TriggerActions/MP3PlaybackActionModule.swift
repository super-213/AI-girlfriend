import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class MP3PlaybackActionModule: TriggerActionModule {
    let type: TriggerActionType = .playAudio
    let title = "播放音频"
    let symbolName = "music.note"
    let supportsStop = true
    let exclusivityGroup: String? = "audio"
    let missingConfigurationMessage = "需要选择 MP3 文件"

    private let player: LocalMP3PlayerService

    init(player: LocalMP3PlayerService = .shared) {
        self.player = player
    }

    func makeDefaultConfiguration() -> TriggerActionConfiguration { .defaultMP3 }

    func isConfigured(_ configuration: TriggerActionConfiguration) -> Bool {
        configuration.type == type && configuration.audioBookmarkData != nil
    }

    func editor(configuration: Binding<TriggerActionConfiguration>) -> AnyView {
        AnyView(MP3PlaybackActionEditor(configuration: configuration))
    }

    func execute(
        configuration: TriggerActionConfiguration,
        triggerID: UUID,
        runID: UUID,
        onCompletion: @escaping @MainActor (Result<Void, Error>) -> Void
    ) throws -> TriggerActionExecution {
        try player.play(bookmarkData: configuration.audioBookmarkData, triggerId: triggerID) { _, error in
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .petAudioDidFinish, object: runID)
                if let error {
                    onCompletion(.failure(error))
                } else {
                    onCompletion(.success(()))
                }
            }
        }
        NotificationCenter.default.post(name: .petAudioDidStart, object: runID)
        return .running
    }

    func stop(triggerID: UUID, runID: UUID?) {
        guard player.activeTriggerID == triggerID else { return }
        player.stop()
        if let runID {
            NotificationCenter.default.post(name: .petAudioDidFinish, object: runID)
        }
    }
}

private struct MP3PlaybackActionEditor: View {
    @Binding var configuration: TriggerActionConfiguration
    @State private var fileErrorMessage = ""
    @State private var isShowingFileError = false

    var body: some View {
        HStack(spacing: DesignSpacing.md) {
            Image(systemName: configuration.audioFileName == nil ? "waveform.badge.exclamationmark" : "waveform")
                .font(.title3)
                .foregroundColor(configuration.audioFileName == nil ? DesignColors.warning : DesignColors.primary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: DesignSpacing.xs) {
                Text("播放音频")
                    .font(DesignFonts.body.weight(.semibold))
                Text(configuration.audioFileName ?? "尚未选择 MP3 文件")
                    .font(DesignFonts.caption)
                    .foregroundColor(configuration.audioFileName == nil ? DesignColors.warning : DesignColors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button {
                chooseMP3File()
            } label: {
                Label(configuration.audioFileName == nil ? "选择" : "更换", systemImage: "folder")
            }
            .buttonStyle(.bordered)
        }
        .alert("无法使用所选文件", isPresented: $isShowingFileError) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(fileErrorMessage)
        }
    }

    private func chooseMP3File() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType(filenameExtension: "mp3") ?? .audio]
        panel.message = "选择要由工具播放的 MP3 文件"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                configuration.audioBookmarkData = try url.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                configuration.audioFileName = url.lastPathComponent
                configuration.audioFilePath = url.path
            } catch {
                fileErrorMessage = error.localizedDescription
                isShowingFileError = true
            }
        }
    }
}
