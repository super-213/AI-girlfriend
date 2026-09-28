//
//  TriggerModels.swift
//  桌面宠物应用
//
//  触发器配置、运行记录和运行状态模型
//

import Foundation

struct TriggerActionType: RawRepresentable, Codable, Hashable, Identifiable {
    let rawValue: String

    init(rawValue: String) { self.rawValue = rawValue }

    static let playAudio = TriggerActionType(rawValue: "playAudio")

    var id: String { rawValue }

    @MainActor var title: String {
        TriggerActionRegistry.shared.module(for: self)?.title ?? "未安装的动作"
    }

    init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

enum TriggerMatchType: String, Codable {
    case start
    case stop
}

enum TriggerRuntimeStatus: String, Codable, CaseIterable {
    case disabled
    case idle
    case triggered
    case executing
    case succeeded
    case failed
    case terminated

    var title: String {
        switch self {
        case .disabled: return "未启用"
        case .idle: return "待触发"
        case .triggered: return "已触发"
        case .executing: return "执行中"
        case .succeeded: return "执行成功"
        case .failed: return "执行失败"
        case .terminated: return "已终止"
        }
    }
}

struct TriggerActionConfiguration: Codable, Equatable {
    var type: TriggerActionType
    var audioBookmarkData: Data?
    var audioFileName: String?
    var audioFilePath: String?
    /// Opaque Codable payload owned by the selected module. The MP3 fields
    /// remain for configurations saved before the module system existed.
    var payload: Data?

    init(
        type: TriggerActionType,
        audioBookmarkData: Data? = nil,
        audioFileName: String? = nil,
        audioFilePath: String? = nil,
        payload: Data? = nil
    ) {
        self.type = type
        self.audioBookmarkData = audioBookmarkData
        self.audioFileName = audioFileName
        self.audioFilePath = audioFilePath
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey {
        case type, audioBookmarkData, audioFileName, audioFilePath, payload
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(TriggerActionType.self, forKey: .type)
        audioBookmarkData = try container.decodeIfPresent(Data.self, forKey: .audioBookmarkData)
        audioFileName = try container.decodeIfPresent(String.self, forKey: .audioFileName)
        audioFilePath = try container.decodeIfPresent(String.self, forKey: .audioFilePath)
        payload = try container.decodeIfPresent(Data.self, forKey: .payload)
    }

    static let defaultMP3 = TriggerActionConfiguration(
        type: .playAudio,
        audioBookmarkData: nil,
        audioFileName: nil,
        audioFilePath: nil
    )
}

struct TriggerDefinition: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var isEnabled: Bool
    var inputDescription: String
    var action: TriggerActionConfiguration
    var stopInputDescription: String
    var createdAt: Date
    var updatedAt: Date

    var normalizedTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名触发器" : trimmed
    }

    @MainActor var hasRunnableAction: Bool {
        TriggerActionRegistry.shared.module(for: action.type)?.isConfigured(action) == true
    }

    static func makeDefault(now: Date = Date()) -> TriggerDefinition {
        let id = UUID()
        return TriggerDefinition(
            id: id,
            title: "新的触发器",
            isEnabled: true,
            inputDescription: "",
            action: .defaultMP3,
            stopInputDescription: "识别用户是否想暂停、停止、终止、取消当前音频播放。",
            createdAt: now,
            updatedAt: now
        )
    }
}

struct TriggerRun: Codable, Identifiable, Equatable {
    var id: UUID
    var triggerId: UUID
    var type: TriggerMatchType
    var startedAt: Date
    var endedAt: Date?
    var status: TriggerRuntimeStatus
    var errorMessage: String?
}

struct TriggerRuntimeState: Codable, Equatable {
    var triggerId: UUID
    var status: TriggerRuntimeStatus
    var currentRunId: UUID?
    var startedAt: Date?
    var endedAt: Date?
    var lastErrorMessage: String?

    static func idle(triggerId: UUID, isEnabled: Bool) -> TriggerRuntimeState {
        TriggerRuntimeState(
            triggerId: triggerId,
            status: isEnabled ? .idle : .disabled,
            currentRunId: nil,
            startedAt: nil,
            endedAt: nil,
            lastErrorMessage: nil
        )
    }
}

enum TriggerStorageKeys {
    static let definitions = "triggerDefinitions"
}
