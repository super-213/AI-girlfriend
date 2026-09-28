//
//  SystemPromptEditor.swift
//  桌面宠物应用
//
//  系统提示词编辑器组件
//

import SwiftUI

/// 系统提示词编辑器组件
/// 支持多行编辑和重置功能
struct SystemPromptEditor: View {
    @Binding var text: String
    @State private var isEditingPrompt = false
    @State private var isHoveringEditButton = false
    let defaultPrompt: String
    var focusedField: FocusState<PreferencesView.FocusableField?>.Binding

    private let editorCornerRadius: CGFloat = 8
    
    var body: some View {
        VStack(alignment: .leading, spacing: LayoutConstants.fieldSpacing) {
            Text("角色指令")
                .font(.subheadline.weight(.semibold))

            Button {
                isEditingPrompt = true
            } label: {
                VStack(alignment: .leading, spacing: DesignSpacing.sm) {
                    Text(text.isEmpty ? "描述角色的身份、语气和回答方式…" : text)
                        .font(.body)
                        .foregroundStyle(text.isEmpty ? .tertiary : .primary)
                        .lineLimit(7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    HStack {
                        Spacer()
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(DesignColors.primary)
                            .frame(width: 48, height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(DesignColors.primary.opacity(isHoveringEditButton ? 0.18 : 0.07))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(DesignColors.primary.opacity(isHoveringEditButton ? 0.45 : 0))
                            )
                            .onHover { isHoveringEditButton = $0 }
                            .help("编辑角色指令")
                    }
                }
                .padding(DesignSpacing.md)
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .background(
                    RoundedRectangle(cornerRadius: editorCornerRadius, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: editorCornerRadius, style: .continuous)
                        .stroke(DesignColors.border)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("编辑角色指令")
            .accessibilityValue(text)
            
            HStack {
                Spacer()

                Button("恢复默认", action: resetToDefault)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .disabled(text == defaultPrompt)
            }
            .accessibilityLabel("重置系统提示词为默认值")
            .accessibilityHint("将系统提示词恢复为默认设置")
        }
        .sheet(isPresented: $isEditingPrompt) {
            promptEditingSheet
        }
    }

    private var promptEditingSheet: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.lg) {
            Text("编辑角色指令")
                .font(.title3.weight(.semibold))

            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 280)
                .focused(focusedField, equals: .systemPrompt)
                .accessibilityLabel("角色指令文本编辑器")

            HStack {
                Button("恢复默认", action: resetToDefault)
                    .disabled(text == defaultPrompt)
                Spacer()
                Button("完成") {
                    isEditingPrompt = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DesignSpacing.xl)
        .frame(minWidth: 560, minHeight: 400)
    }
    
    func resetToDefault() {
        text = defaultPrompt
    }
}
