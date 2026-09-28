//
//  PreferencesView.swift
//  桌面宠物应用
//
//  偏好设置视图，提供风格、模型、布局和角色绑定设置
//

import SwiftUI
import UniformTypeIdentifiers

/// 偏好设置主视图
/// 使用NavigationSplitView提供侧边栏导航和详情视图
struct PreferencesView: View {
    @ObservedObject var petViewBackend: PetViewBackend
    @StateObject private var backend: PreferencesViewBackend
    @StateObject private var automationStore = AutomationStore.shared
    @StateObject private var triggerStore = TriggerStore.shared
    
    @State private var apiKey = ""
    @AppStorage("aiModel") private var aiModel = "glm-4v-flash"
    @AppStorage("systemPrompt") private var systemPrompt = "你的名字叫布偶熊·觅语，用80%可爱和20%傲娇的风格回答问题，在回答问题前都要说：指挥官，你好。"
    @AppStorage("apiUrl") private var apiUrl = "https://open.bigmodel.cn/api/paas/v4/chat/completions"
    @AppStorage("provider") private var provider = "zhipu"
    @AppStorage("overlapRatio") private var overlapRatio: Double = 0.3
    @AppStorage(PetHorizontalPosition.storageKey) private var petHorizontalPosition = PetHorizontalPosition.defaultValue
    @AppStorage("petSleepMinutes") private var sleepMinutes: Double = 6
    @AppStorage("bubbleAutoHideDuration") private var bubbleAutoHideDuration: Double = 15
    @AppStorage(PetConversationRetention.storageKey) private var petConversationRetentionMinutes = PetConversationRetention.defaultMinutes

    @State private var petContentScale = Double(PetWindowController.shared.contentScale)
    @State private var originalPetContentScale = Double(PetWindowController.shared.contentScale)
    
    @Environment(\.presentationMode) var presentationMode
    @State private var modelConfigurations: [ModelConfiguration] = []
    @State private var originalModelConfigurations: [ModelConfiguration] = []
    @State private var selectedModelConfigurationID = ""
    @State private var activeModelConfigurationID = ""
    @State private var originalActiveModelConfigurationID = ""
    @State private var selectedStyleCharacterID = ""
    @State private var styleDraftProfiles: [String: PetConversationStyle] = [:]
    @State private var originalStyleProfiles: [String: PetConversationStyle] = [:]
    @FocusState private var focusedField: FocusableField?
    
    /// 可聚焦字段枚举
    enum FocusableField: Hashable {
        case systemPrompt
        case provider
        case model
        case apiUrl
        case apiKey
    }
    
    init(petViewBackend: PetViewBackend) {
        self.petViewBackend = petViewBackend
        _backend = StateObject(wrappedValue: PreferencesViewBackend(petViewBackend: petViewBackend))
    }

    var body: some View {
        ZStack(alignment: .top) {
            NavigationSplitView {
                sidebar
            } detail: {
                detailContent
            }
            .tint(DesignColors.primary)
            .navigationSplitViewStyle(.balanced)
            .frame(minWidth: 760, idealWidth: 860, maxWidth: 1_020, minHeight: 480, idealHeight: 560, maxHeight: 720)
            .onAppear(perform: handleAppear)
            .onReceive(NotificationCenter.default.publisher(for: .openPetPreferenceSection)) { notification in
                guard let rawValue = notification.object as? String,
                      let section = PreferencesViewBackend.PreferenceSection(rawValue: rawValue) else { return }
                backend.selectedSection = section
            }
            .onChange(of: systemPrompt) { _, _ in
                checkChanges()
            }
            .onChange(of: petContentScale) { _, newValue in
                PetWindowController.shared.setContentScale(CGFloat(newValue), persist: false)
            }
            .task(id: layoutAutoSaveToken) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                autoSaveLayoutSettings()
            }
            .onChange(of: selectedStyleCharacterID) { _, _ in
                focusedField = nil
            }
            
            if backend.showSuccessMessage {
                EnhancedSuccessBanner(message: "设置已成功保存")
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .alert("保存失败", isPresented: $backend.showErrorAlert) {
            Button("确定", role: .cancel) { }
        } message: {
            Text(backend.errorAlertMessage)
        }
        .alert("技能文件操作失败", isPresented: $backend.showSkillFileError) {
            Button("确定", role: .cancel) { }
        } message: {
            Text(backend.skillFileErrorMessage)
        }
        .alert("旧角色需要重新导入", isPresented: $backend.legacyCharactersNeedReimport) {
            Button("知道了", role: .cancel) { }
        } message: {
            Text("旧版角色索引已按当前设置清除，原素材文件仍保留在应用支持目录。请使用新格式重新导入。")
        }
    }
}

// MARK: - 子视图

extension PreferencesView {
    private var sidebar: some View {
        List(selection: $backend.selectedSection) {
            ForEach(Array(PreferencesViewBackend.PreferenceSection.sidebarGroups.enumerated()), id: \.offset) { groupIndex, sections in
                if groupIndex > 0 {
                    Color.clear
                        .frame(height: DesignSpacing.lg)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .accessibilityHidden(true)
                }

                ForEach(sections) { section in
                    NavigationLink(value: section) {
                        Label(section.rawValue, systemImage: section.icon)
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 176, max: 192)
        .listStyle(.sidebar)
        .toolbar(removing: .sidebarToggle)
    }
    
    private var detailContent: some View {
        Group {
            if let section = backend.selectedSection {
                detailView(for: section)
                    .frame(minWidth: 400, minHeight: 350)
                    .toolbar {
                        ToolbarItem(placement: .navigation) {
                            Button(action: toggleSidebar) {
                                Image(systemName: "sidebar.left")
                            }
                            .help("切换侧边栏")
                        }
                    }
            } else {
                emptyDetailView
            }
        }
    }
    
    private var emptyDetailView: some View {
        Text("请选择一个设置项")
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button(action: toggleSidebar) {
                        Image(systemName: "sidebar.left")
                    }
                    .help("切换侧边栏")
                }
            }
    }
}

// MARK: - 详情视图路由

extension PreferencesView {
    @ViewBuilder
    private func detailView(for section: PreferencesViewBackend.PreferenceSection) -> some View {
        switch section {
        case .character:
            CharacterBindingTab(
                allCharacters: allCharacters,
                customCharacters: backend.customCharacters,
                builtInCharactersCount: availableCharacters.count,
                currentCharacterID: petViewBackend.currentCharacter.id,
                selectedCharacterID: $selectedStyleCharacterID,
                systemPrompt: selectedStyleSystemPrompt,
                inputPlaceholder: selectedStyleInputPlaceholder,
                staticMessages: selectedStyleStaticMessages,
                focusedField: $focusedField,
                onSaveStyle: saveStyleSettings,
                onCancelStyle: restoreStyleDraft,
                styleHasUnsavedChanges: styleHasUnsavedChanges,
                onCharacterChange: handleCharacterChange,
                onImport: { idleURL, interactionURL, name in
                    backend.importGIF(normalGif: idleURL, clickGif: interactionURL, name: name)
                },
                onDelete: deleteCustomCharacter,
                onAddAsset: { index, state in showStateAssetPanel(characterIndex: index, state: state) },
                onRemoveAsset: { index, state, assetID in
                    backend.removeStateAsset(fromCharacterAt: index, state: state, assetID: assetID)
                },
                onReplaceAsset: { characterID, state, assetID in
                    showAssetReplacementPanel(characterID: characterID, state: state, assetID: assetID)
                },
                onRestoreBuiltInAsset: { characterID, assetID in
                    backend.restoreBuiltInAsset(characterID: characterID, assetID: assetID)
                },
                overriddenAssetIDs: Set(backend.builtInAssetOverrides.keys),
                showImportError: $backend.showImportError,
                importErrorMessage: $backend.importErrorMessage
            )
            
        case .model:
            ModelSettingsTab(
                configurations: $modelConfigurations,
                selectedConfigurationID: $selectedModelConfigurationID,
                activeConfigurationID: $activeModelConfigurationID,
                focusedField: $focusedField,
                onAutoSave: autoSaveModelSettings
            )

        case .securityPrivacy:
            CommandPermissionsSettingsTab()
            
        case .desktopInteraction:
            LayoutSettingsTab(
                overlapRatio: $overlapRatio,
                petHorizontalPosition: $petHorizontalPosition,
                petContentScale: $petContentScale,
                sleepMinutes: $sleepMinutes,
                petConversationRetentionMinutes: $petConversationRetentionMinutes,
                bubbleAutoHideDuration: $bubbleAutoHideDuration,
                character: petViewBackend.currentCharacter
            )

        case .knowledgeBases:
            KnowledgeBaseSettingsTab()
            
        case .skills:
            SkillsSettingsTab(
                agentFile: backend.agentFile,
                skillFiles: backend.skillFiles,
                onImportAgent: showAgentImportDialog,
                onGenerateAgent: {
                    backend.generateDefaultAgentFile() ? backend.agentFile : nil
                },
                onRemoveAgent: backend.removeAgentFile,
                onImportSkills: showSkillImportDialog,
                onDeleteSkill: backend.deleteSkillFile(at:),
                onSetSkillEnabled: backend.setSkillEnabled(id:isEnabled:),
                onReadFile: backend.readMarkdownFile(at:),
                onSaveAgent: backend.saveAgentFileContent(_:),
                onSaveSkill: backend.saveSkillFileContent(id:content:),
                onCreateSkill: backend.createSkillFile(named:)
            )

        case .automaticExecution:
            AutomaticExecutionSettingsTab(store: automationStore, triggerStore: triggerStore)
            
        case .about:
            AboutTab(
                currentCharacterName: petViewBackend.currentCharacter.name,
                onClose: { presentationMode.wrappedValue.dismiss() }
            )
        }
    }
    
    private var allCharacters: [PetCharacter] {
        var characters = availableCharacters
        characters.append(contentsOf: backend.customCharacters)
        return characters
    }
}

// MARK: - 辅助方法

extension PreferencesView {
    private func toggleSidebar() {
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
    }
    
    private func saveStyleSettings() {
        focusedField = nil
        PetConversationStyleStore.save(styleDraftProfiles)
        originalStyleProfiles = styleDraftProfiles

        let activeStyle = styleDraftProfiles[petViewBackend.currentCharacter.id]
            ?? PetConversationStyleStore.style(for: petViewBackend.currentCharacter.id)
        // 同步旧的全局键，保证旧版控制接口及升级路径仍能读取当前桌宠风格。
        systemPrompt = activeStyle.systemPrompt
        backend.staticMessages = activeStyle.staticMessages
        saveSettings(dismissAfterSave: false)
    }

    private func restoreStyleDraft() {
        focusedField = nil
        styleDraftProfiles = originalStyleProfiles
    }

    private func saveSettings(dismissAfterSave: Bool) {
        PetWindowController.shared.setContentScale(CGFloat(petContentScale), persist: true)
        originalPetContentScale = petContentScale

        _ = backend.saveSettings(
            apiKey: apiKey,
            apiUrl: apiUrl,
            aiModel: aiModel,
            provider: provider,
            dismissAfterSave: dismissAfterSave,
            onSuccess: {
                backend.loadTemporaryValues(
                    apiKey: apiKey,
                    aiModel: aiModel,
                    systemPrompt: systemPrompt,
                    apiUrl: apiUrl,
                    provider: provider,
                    overlapRatio: overlapRatio,
                    petHorizontalPosition: petHorizontalPosition,
                    petConversationRetentionMinutes: petConversationRetentionMinutes
                )
            },
            onDismiss: {
                presentationMode.wrappedValue.dismiss()
            }
        )
    }

    private func autoSaveModelSettings() {
        guard modelConfigurationsHaveUnsavedChanges,
              !modelConfigurations.isEmpty,
              modelConfigurations.allSatisfy(\.isValid) else { return }

        let normalizedConfigurations = modelConfigurations.map { $0.normalized() }
        guard let activeConfiguration = normalizedConfigurations.first(where: { $0.id == activeModelConfigurationID }) else {
            return
        }

        let library = ModelConfigurationLibrary(
            configurations: normalizedConfigurations,
            activeConfigurationID: activeModelConfigurationID
        )
        do {
            try library.save()
        } catch {
            backend.errorAlertMessage = SensitiveDataRedactor.redact(error.localizedDescription)
            backend.showErrorAlert = true
            return
        }

        modelConfigurations = normalizedConfigurations
        originalModelConfigurations = normalizedConfigurations
        originalActiveModelConfigurationID = activeModelConfigurationID

        provider = activeConfiguration.provider
        aiModel = activeConfiguration.aiModel
        apiUrl = activeConfiguration.apiUrl
        apiKey = activeConfiguration.apiKey

        refreshSavedSettingsSnapshot()
        NotificationCenter.default.post(
            name: NSNotification.Name("SettingsChanged"),
            object: nil
        )
    }

    private func autoSaveLayoutSettings() {
        PetWindowController.shared.setContentScale(CGFloat(petContentScale), persist: true)
        originalPetContentScale = petContentScale
        refreshSavedSettingsSnapshot()
        NotificationCenter.default.post(
            name: NSNotification.Name("SettingsChanged"),
            object: nil
        )
    }

    private func refreshSavedSettingsSnapshot() {
        backend.loadTemporaryValues(
            apiKey: apiKey,
            aiModel: aiModel,
            systemPrompt: systemPrompt,
            apiUrl: apiUrl,
            provider: provider,
            overlapRatio: overlapRatio,
            petHorizontalPosition: petHorizontalPosition,
            petConversationRetentionMinutes: petConversationRetentionMinutes
        )
        backend.hasUnsavedChanges = false
    }
    
    private func handleAppear() {
        backend.selectedSection = AppWindowRouter.shared.pendingPreferenceSection
        petHorizontalPosition = PetHorizontalPosition.clamped(petHorizontalPosition)
        petConversationRetentionMinutes = PetConversationRetention.normalized(petConversationRetentionMinutes)
        let currentContentScale = Double(PetWindowController.shared.contentScale)
        petContentScale = currentContentScale
        originalPetContentScale = currentContentScale

        let defaults = UserDefaults.standard
        let legacyConfiguration = ModelConfiguration.migratedLegacy(
            provider: provider,
            aiModel: aiModel,
            apiUrl: apiUrl,
            apiKey: defaults.string(forKey: "apiKey") ?? ""
        )
        let library: ModelConfigurationLibrary
        do {
            library = try ModelConfigurationLibrary.load(legacyConfiguration: legacyConfiguration)
        } catch {
            backend.errorAlertMessage = SensitiveDataRedactor.redact(error.localizedDescription)
            backend.showErrorAlert = true
            return
        }
        modelConfigurations = library.configurations
        originalModelConfigurations = library.configurations
        activeModelConfigurationID = library.activeConfigurationID
        originalActiveModelConfigurationID = library.activeConfigurationID
        selectedModelConfigurationID = library.activeConfigurationID
        apiKey = library.configurations.first(where: { $0.id == library.activeConfigurationID })?.apiKey ?? ""

        backend.loadTemporaryValues(
            apiKey: apiKey,
            aiModel: aiModel,
            systemPrompt: systemPrompt,
            apiUrl: apiUrl,
            provider: provider,
            overlapRatio: overlapRatio,
            petHorizontalPosition: petHorizontalPosition,
            petConversationRetentionMinutes: petConversationRetentionMinutes
        )
        let characterIDs = allCharacters.map(\.id)
        let styles = PetConversationStyleStore.styles(for: characterIDs)
        styleDraftProfiles = styles
        originalStyleProfiles = styles
        selectedStyleCharacterID = characterIDs.contains(petViewBackend.currentCharacter.id)
            ? petViewBackend.currentCharacter.id
            : characterIDs.first ?? ""
    }
    
    private func checkChanges() {
        backend.checkUnsavedChanges(
            apiKey: apiKey,
            aiModel: aiModel,
            systemPrompt: systemPrompt,
            apiUrl: apiUrl,
            provider: provider,
            overlapRatio: overlapRatio,
            petHorizontalPosition: petHorizontalPosition,
            petConversationRetentionMinutes: petConversationRetentionMinutes
        )
    }
    
    private var modelConfigurationsHaveUnsavedChanges: Bool {
        modelConfigurations != originalModelConfigurations
            || activeModelConfigurationID != originalActiveModelConfigurationID
    }

    private var styleHasUnsavedChanges: Bool {
        styleDraftProfiles != originalStyleProfiles
    }

    private var layoutAutoSaveToken: [String] {
        [
            String(overlapRatio),
            String(petHorizontalPosition),
            String(petContentScale),
            String(sleepMinutes),
            String(petConversationRetentionMinutes),
            String(bubbleAutoHideDuration)
        ]
    }
    
    private func handleCharacterChange(_ newIndex: Int) {
        backend.switchCharacter(to: newIndex)
    }

    private func deleteCustomCharacter(at index: Int) {
        guard backend.customCharacters.indices.contains(index) else { return }
        let characterID = backend.customCharacters[index].id
        backend.deleteCustomCharacter(at: index)
        PetConversationStyleStore.removeStyle(for: characterID)
        styleDraftProfiles.removeValue(forKey: characterID)
        originalStyleProfiles.removeValue(forKey: characterID)
        if selectedStyleCharacterID == characterID {
            selectedStyleCharacterID = petViewBackend.currentCharacter.id
        }
    }
}

// MARK: - 风格草稿绑定

extension PreferencesView {
    private var selectedStyleSystemPrompt: Binding<String> {
        styleBinding(for: \.systemPrompt)
    }

    private var selectedStyleInputPlaceholder: Binding<String> {
        styleBinding(for: \.inputPlaceholder)
    }

    private var selectedStyleStaticMessages: Binding<[String]> {
        styleBinding(for: \.staticMessages)
    }

    private func styleBinding<Value>(
        for keyPath: WritableKeyPath<PetConversationStyle, Value>
    ) -> Binding<Value> {
        Binding(
            get: {
                let style = styleDraftProfiles[selectedStyleCharacterID]
                    ?? PetConversationStyleStore.style(for: selectedStyleCharacterID)
                return style[keyPath: keyPath]
            },
            set: { newValue in
                var style = styleDraftProfiles[selectedStyleCharacterID]
                    ?? PetConversationStyleStore.style(for: selectedStyleCharacterID)
                style[keyPath: keyPath] = newValue
                styleDraftProfiles[selectedStyleCharacterID] = style
            }
        )
    }
}

// MARK: - 角色状态素材

extension PreferencesView {
    private func showAssetReplacementPanel(characterID: String, state: PetActivityState?, assetID: String) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.gif, .animatedPNG, .png, .jpeg]
        panel.message = "为“\(state?.displayName ?? "互动动作")”选择替换素材"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            _ = backend.replaceCharacterAsset(
                characterID: characterID,
                state: state,
                assetID: assetID,
                sourceURL: url
            )
        }
    }

    private func showStateAssetPanel(characterIndex: Int, state: PetActivityState) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.gif, .animatedPNG, .png, .jpeg]
        panel.message = "为“\(state.displayName)”选择 GIF、APNG、PNG 或 JPEG 素材"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            _ = backend.addStateAsset(toCharacterAt: characterIndex, state: state, sourceURL: url)
        }
    }
}

// MARK: - Agent/Skill 导入对话框

extension PreferencesView {
    private func showAgentImportDialog() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.markdown]
        panel.message = "选择 agent.md 文件"
        
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            _ = backend.importAgentFile(from: url)
        }
    }
    
    private func showSkillImportDialog() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.folder, .markdown]
        panel.message = "选择一个或多个技能目录（根层级包含 SKILL.md），也兼容单个 .md 文件"
        
        panel.begin { response in
            guard response == .OK else { return }
            _ = backend.importSkillFiles(from: panel.urls)
        }
    }
}

// MARK: - UTType Extension

extension UTType {
    static var gif: UTType {
        if let type = UTType(filenameExtension: "gif") {
            return type
        }
        return .data
    }

    static var animatedPNG: UTType {
        if let type = UTType(filenameExtension: "apng") {
            return type
        }
        return .png
    }
    
    static var markdown: UTType {
        if let type = UTType(filenameExtension: "md") {
            return type
        }
        return .text
    }
}
