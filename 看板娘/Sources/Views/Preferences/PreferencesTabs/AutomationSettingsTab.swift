//
//  AutomationSettingsTab.swift
//  桌面宠物应用
//
//  自动化流程设置页
//

import AppKit
import SwiftUI

struct AutomaticExecutionSettingsTab: View {
    @ObservedObject var store: AutomationStore
    @ObservedObject var triggerStore: TriggerStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedWorkspace: Workspace = .schedules

    private enum Workspace: String, CaseIterable, Identifiable {
        case schedules = "计划任务"
        case triggers = "自定义工具"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignSpacing.xl) {
                VStack(alignment: .leading, spacing: DesignSpacing.xs) {
                    Text("自动执行")
                        .font(.title2.weight(.semibold))
                    Text("按计划运行提示词，或配置 Agent 可调用的动作。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("自动执行区域", selection: $selectedWorkspace) {
                    ForEach(Workspace.allCases) { workspace in
                        Text(workspace.rawValue).tag(workspace)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            .padding(.horizontal, DesignSpacing.xl)
            .padding(.vertical, DesignSpacing.lg)

            Divider()

            Group {
                switch selectedWorkspace {
                case .schedules:
                    AutomationSettingsTab(store: store, triggerStore: triggerStore)
                case .triggers:
                    TriggerSettingsTab(store: triggerStore)
                }
            }
            .id(selectedWorkspace)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.99)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : DesignAnimation.spring, value: selectedWorkspace)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("自动执行设置")
    }
}

struct AutomationSettingsTab: View {
    @ObservedObject var store: AutomationStore
    @ObservedObject var triggerStore: TriggerStore

    @State private var draft = AutomationDraft()
    @FocusState private var isPromptFocused: Bool
    @State private var invocationOptions: [AgentInvocationOption] = []
    @State private var invocationSelection = 0
    @State private var invocationPickerSuppressed = false

    private var selectedAutomation: AutomationFlow? {
        store.automations.first { $0.id == draft.automationID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacing.xl) {
                header

                if store.automations.isEmpty {
                    emptyState
                } else {
                    automationList
                    editor
                }
            }
            .padding(LayoutConstants.horizontalPadding)
        }
        .onAppear {
            draft.synchronize(with: store.automations)
            refreshInvocationOptions()
        }
        .onChange(of: store.automations) { previous, current in
            draft.synchronize(with: current, previous: previous)
        }
        .onChange(of: draft.prompt) { oldValue, newValue in
            guard oldValue != newValue else { return }
            invocationSelection = 0
            invocationPickerSuppressed = false
            if AgentInvocationParser.query(in: newValue) != nil {
                refreshInvocationOptions()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("计划任务设置")
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("计划任务")
                .font(DesignFonts.title)

            Spacer()

            Button(action: addAutomation) {
                Label("添加", systemImage: "plus")
            }
            .enhancedButtonStyle()
        }
    }

    private var emptyState: some View {
        VStack(spacing: DesignSpacing.lg) {
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 42))
                .foregroundColor(DesignColors.primary)

            Text("暂无自动化流程")
                .font(DesignFonts.headline)

            Button(action: addAutomation) {
                Label("添加自动化", systemImage: "plus.circle.fill")
            }
            .enhancedButtonStyle()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, DesignSpacing.xl)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(DesignColors.surfaceLight)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(DesignColors.border.opacity(0.7), lineWidth: 1)
        )
    }

    private var automationList: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.md) {
            HStack {
                Text("流程列表")
                    .font(DesignFonts.headline)
                Spacer()
                Text("\(store.automations.filter(\.isEnabled).count) 个启用")
                    .font(DesignFonts.caption)
                    .foregroundColor(DesignColors.textSecondary)
            }

            ForEach(store.automations) { automation in
                AutomationRow(
                    automation: automation,
                    triggerTitle: triggerTitle(for: automation.triggerId),
                    isSelected: automation.id == selectedAutomation?.id,
                    onSelect: {
                        guard draft.automationID != automation.id else { return }
                        draft = AutomationDraft(automation: automation)
                    },
                    onToggle: { enabled in
                        store.setEnabled(automation, enabled: enabled)
                    },
                    onDelete: {
                        store.deleteAutomation(automation)
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        if let automation = selectedAutomation {
            VStack(alignment: .leading, spacing: DesignSpacing.lg) {
                HStack {
                    Text("编辑流程")
                        .font(DesignFonts.headline)
                    Spacer()
                    Text(automation.isEnabled ? "启用中" : "已停用")
                        .font(DesignFonts.caption)
                        .foregroundColor(automation.isEnabled ? DesignColors.success : DesignColors.textSecondary)
                }

                VStack(alignment: .leading, spacing: DesignSpacing.sm) {
                    Text("名称")
                        .font(DesignFonts.caption)
                        .foregroundColor(DesignColors.textSecondary)
                    TextField("自动化名称", text: $draft.title)
                        .textFieldStyle(.plain)
                        .enhancedTextFieldStyle()
                }

                VStack(alignment: .leading, spacing: DesignSpacing.sm) {
                    Text("运行内容")
                        .font(DesignFonts.caption)
                        .foregroundColor(DesignColors.textSecondary)

                    Picker("运行内容", selection: $draft.runMode) {
                        Text("发送提示词").tag(AutomationRunMode.prompt)
                        Text("运行自定义工具").tag(AutomationRunMode.trigger)
                    }
                    .pickerStyle(.segmented)

                    if draft.runMode == .prompt {
                        TextEditor(text: $draft.prompt)
                            .font(DesignFonts.input)
                            .frame(minHeight: 96)
                            .padding(DesignSpacing.sm)
                            .scrollContentBackground(.hidden)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(DesignColors.surfaceLight)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(DesignColors.border.opacity(0.7), lineWidth: 1)
                            )
                            .focused($isPromptFocused)
                            .onMoveCommand { direction in
                                switch direction {
                                case .up: moveInvocationSelection(-1)
                                case .down: moveInvocationSelection(1)
                                default: break
                                }
                            }
                            .onExitCommand {
                                if activeInvocationQuery != nil {
                                    invocationPickerSuppressed = true
                                }
                            }
                            .onKeyPress(keys: [.return, .tab]) { _ in
                                guard activeInvocationQuery != nil,
                                      !isComposingPrompt,
                                      filteredInvocationOptions.indices.contains(invocationSelection) else {
                                    return .ignored
                                }
                                selectInvocation(filteredInvocationOptions[invocationSelection])
                                return .handled
                            }
                            .overlay(alignment: .topLeading) {
                                if let query = activeInvocationQuery {
                                    let pickerHeight = AgentInvocationPicker.preferredHeight(
                                        optionCount: filteredInvocationOptions.count
                                    )
                                    AgentInvocationPicker(
                                        kind: query.kind,
                                        options: filteredInvocationOptions,
                                        selectedIndex: $invocationSelection,
                                        compact: false,
                                        onSelect: selectInvocation
                                    )
                                    .frame(height: pickerHeight)
                                    .frame(maxWidth: .infinity)
                                    .offset(y: -pickerHeight - DesignSpacing.sm)
                                }
                            }
                            .zIndex(1)
                    } else {
                        if runnableTriggers.isEmpty {
                            Text("暂无已启用且配置完整的触发器")
                                .font(DesignFonts.caption)
                                .foregroundColor(DesignColors.warning)
                                .padding(DesignSpacing.md)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(DesignColors.surfaceLight)
                                )
                        } else {
                            Picker("自定义工具", selection: $draft.triggerIDString) {
                                Text("选择触发器").tag("")
                                ForEach(runnableTriggers) { trigger in
                                    Text(trigger.normalizedTitle).tag(trigger.id.uuidString)
                                }
                            }
                            .pickerStyle(.menu)
                            .padding(DesignSpacing.md)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(DesignColors.surfaceLight)
                            )
                        }
                    }
                }

                FrequencyEditor(
                    kind: $draft.frequencyKind,
                    dayInterval: $draft.dayInterval,
                    scheduledAt: $draft.scheduledAt
                )

                HStack {
                    Button {
                        draft = AutomationDraft(automation: automation)
                    } label: {
                        Label("还原", systemImage: "arrow.counterclockwise")
                            .frame(minHeight: 40)
                            .padding(.horizontal, DesignSpacing.sm)
                    }
                    .enhancedButtonStyle(isPrimary: false)

                    Spacer()

                    Button(action: saveDraft) {
                        Label("保存", systemImage: "checkmark")
                            .frame(minHeight: 40)
                            .padding(.horizontal, DesignSpacing.sm)
                    }
                    .enhancedButtonStyle(isPrimary: true, isDisabled: !draft.canSave)
                    .disabled(!draft.canSave)
                }
            }
            .padding(DesignSpacing.xl)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(DesignColors.surfaceMedium)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(DesignColors.border.opacity(0.7), lineWidth: 1)
            )
        }
    }

    private func addAutomation() {
        store.addAutomation()
        if let automation = store.automations.first {
            draft = AutomationDraft(automation: automation)
        }
    }

    private func saveDraft() {
        guard var automation = selectedAutomation else { return }
        automation.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        automation.prompt = draft.runMode == .prompt ? draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        automation.triggerId = draft.runMode == .trigger ? UUID(uuidString: draft.triggerIDString) : nil
        automation.frequency = AutomationFrequency.from(kind: draft.frequencyKind, dayInterval: draft.dayInterval)
        automation.scheduledAt = draft.scheduledAt
        store.updateAutomation(automation)
        draft = AutomationDraft(automation: automation)
    }

    private var activeInvocationQuery: AgentInvocationQuery? {
        guard isPromptFocused, !invocationPickerSuppressed else { return nil }
        return AgentInvocationParser.query(in: draft.prompt)
    }

    private var isComposingPrompt: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private var filteredInvocationOptions: [AgentInvocationOption] {
        guard let query = activeInvocationQuery else { return [] }
        return AgentInvocationParser.filteredOptions(for: query, in: invocationOptions)
    }

    private func refreshInvocationOptions() {
        invocationOptions = AgentInvocationCatalog.options()
    }

    private func moveInvocationSelection(_ delta: Int) {
        let count = filteredInvocationOptions.count
        guard count > 0 else { return }
        invocationSelection = (invocationSelection + delta + count) % count
    }

    private func selectInvocation(_ option: AgentInvocationOption) {
        draft.prompt = AgentInvocationParser.replacingQuery(in: draft.prompt, with: option)
        invocationPickerSuppressed = false
        isPromptFocused = true
    }

    private var runnableTriggers: [TriggerDefinition] {
        triggerStore.triggers.filter { $0.isEnabled && $0.hasRunnableAction }
    }

    private func triggerTitle(for triggerId: UUID?) -> String? {
        guard let triggerId else { return nil }
        return triggerStore.trigger(id: triggerId)?.normalizedTitle
    }
}

private struct AutomationRow: View {
    let automation: AutomationFlow
    let triggerTitle: String?
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggle: @MainActor @Sendable (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: DesignSpacing.md) {
                VStack(alignment: .leading, spacing: DesignSpacing.xs) {
                    HStack(spacing: DesignSpacing.sm) {
                        Text(automation.normalizedTitle)
                            .font(DesignFonts.body.weight(.semibold))
                            .lineLimit(1)

                        Text(automation.frequency.title)
                            .font(DesignFonts.caption)
                            .foregroundColor(DesignColors.primary)
                            .padding(.horizontal, DesignSpacing.sm)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DesignColors.primary.opacity(0.12))
                            )
                    }

                    Text(statusText)
                        .font(DesignFonts.caption)
                        .foregroundColor(DesignColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { automation.isEnabled },
                    set: { enabled in
                        Task { @MainActor in
                            onToggle(enabled)
                        }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .help(automation.isEnabled ? "停用自动化" : "启用自动化")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
                .help("删除自动化")
            }
            .padding(DesignSpacing.lg)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isSelected ? DesignColors.primary.opacity(0.12) : DesignColors.surfaceLight)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(isSelected ? DesignColors.primary.opacity(0.45) : DesignColors.border.opacity(0.6), lineWidth: 1)
        )
    }

    private var statusText: String {
        if !automation.isEnabled {
            return "已停用"
        }

        if automation.triggerId != nil, triggerTitle == nil {
            return "请选择已启用触发器"
        }

        if let triggerTitle {
            if let nextRunAt = automation.nextRunAt {
                return "运行自定义工具：\(triggerTitle) · \(nextRunAt.formatted(date: .abbreviated, time: .shortened))"
            }
            return "运行自定义工具：\(triggerTitle)"
        }

        if automation.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请输入提示词后开始运行"
        }

        if let nextRunAt = automation.nextRunAt {
            return "下次运行：\(nextRunAt.formatted(date: .abbreviated, time: .shortened))"
        }

        return "等待调度"
    }
}

private struct FrequencyEditor: View {
    @Binding var kind: AutomationFrequency.Kind
    @Binding var dayInterval: Int
    @Binding var scheduledAt: Date
    @State private var isTimeWheelPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.md) {
            HStack(spacing: DesignSpacing.md) {
                Picker("频率", selection: $kind) {
                    ForEach(AutomationFrequency.Kind.allCases) { option in
                        Text(title(for: option)).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)

                if kind == .everyNDays {
                    HStack(spacing: DesignSpacing.sm) {
                        Button {
                            dayInterval = max(2, dayInterval - 1)
                        } label: {
                            Image(systemName: "minus")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(ScheduleStepButtonStyle())
                        .disabled(dayInterval <= 2)
                        .accessibilityLabel("减少间隔天数")

                        Text("\(dayInterval) 天")
                            .font(DesignFonts.body.weight(.semibold))
                            .monospacedDigit()
                            .frame(minWidth: 50)

                        Button {
                            dayInterval = min(7, dayInterval + 1)
                        } label: {
                            Image(systemName: "plus")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(ScheduleStepButtonStyle())
                        .disabled(dayInterval >= 7)
                        .accessibilityLabel("增加间隔天数")
                    }
                    .padding(.horizontal, DesignSpacing.sm)
                    .frame(minHeight: 52)
                    .background(DesignColors.surfaceLight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("每 \(dayInterval) 天")
                }
            }

            HStack(spacing: DesignSpacing.md) {
                DatePicker(kind == .runOnce ? "运行日期" : "开始日期", selection: dateBinding, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.horizontal, DesignSpacing.md)
                    .background(DesignColors.surfaceLight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button {
                    isTimeWheelPresented.toggle()
                } label: {
                    HStack(spacing: DesignSpacing.sm) {
                        Text(kind == .runOnce ? "运行时间" : "开始时间")
                            .foregroundStyle(DesignColors.textSecondary)
                        Spacer(minLength: DesignSpacing.sm)
                        Text(scheduledAt.formatted(date: .omitted, time: .shortened))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DesignColors.textSecondary)
                    }
                    .font(DesignFonts.body)
                    .padding(.horizontal, DesignSpacing.md)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(DesignColors.surfaceLight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $isTimeWheelPresented, arrowEdge: .bottom) {
                    timeWheel
                }
            }
        }
    }

    private var timeWheel: some View {
        VStack(spacing: DesignSpacing.md) {
            HStack(spacing: DesignSpacing.sm) {
                ScheduleWheelColumn(
                    title: "小时",
                    values: uses12HourClock ? Array(1...12) : Array(0...23),
                    selection: hourBinding
                )
                ScheduleWheelColumn(title: "分钟", values: Array(0...59), selection: minuteBinding)

                if uses12HourClock {
                    ScheduleWheelColumn(title: "时段", values: [0, 1], selection: periodBinding, isPeriod: true)
                }
            }

            Button {
                isTimeWheelPresented = false
            } label: {
                Text("完成")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(DesignSpacing.lg)
    }

    private var uses12HourClock: Bool {
        DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true
    }

    private var hourBinding: Binding<Int> {
        Binding(
            get: {
                let hour = Calendar.current.component(.hour, from: scheduledAt)
                return uses12HourClock ? (hour + 11) % 12 + 1 : hour
            },
            set: { selectedHour in
                let hour = uses12HourClock
                    ? selectedHour % 12 + (Calendar.current.component(.hour, from: scheduledAt) < 12 ? 0 : 12)
                    : selectedHour
                setTime(hour: hour, minute: Calendar.current.component(.minute, from: scheduledAt))
            }
        )
    }

    private var minuteBinding: Binding<Int> {
        Binding(
            get: { Calendar.current.component(.minute, from: scheduledAt) },
            set: { setTime(hour: Calendar.current.component(.hour, from: scheduledAt), minute: $0) }
        )
    }

    private var periodBinding: Binding<Int> {
        Binding(
            get: { Calendar.current.component(.hour, from: scheduledAt) < 12 ? 0 : 1 },
            set: { period in
                let hour = Calendar.current.component(.hour, from: scheduledAt) % 12 + period * 12
                setTime(hour: hour, minute: Calendar.current.component(.minute, from: scheduledAt))
            }
        )
    }

    private func setTime(hour: Int, minute: Int) {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledAt)
        components.hour = hour
        components.minute = minute
        scheduledAt = calendar.date(from: components) ?? scheduledAt
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { scheduledAt },
            set: { newDate in
                let calendar = Calendar.current
                var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledAt)
                let selected = calendar.dateComponents([.year, .month, .day], from: newDate)
                components.year = selected.year
                components.month = selected.month
                components.day = selected.day
                scheduledAt = calendar.date(from: components) ?? newDate
            }
        )
    }

    private func title(for kind: AutomationFrequency.Kind) -> String {
        switch kind {
        case .runOnce: return "仅运行一次"
        case .every15Minutes: return "每15分钟"
        case .hourly: return "每小时"
        case .daily: return "每天"
        case .everyNDays: return "每N天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }
}

private struct ScheduleWheelColumn: View {
    let title: String
    let values: [Int]
    @Binding var selection: Int
    var isPeriod = false

    @State private var centeredValue: Int?

    private let rowHeight: CGFloat = 40

    var body: some View {
        VStack(spacing: DesignSpacing.xs) {
            Text(title)
                .font(DesignFonts.caption)
                .foregroundStyle(DesignColors.textSecondary)

            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(values, id: \.self) { value in
                        Button {
                            selection = value
                            centeredValue = value
                        } label: {
                            Text(displayValue(value))
                                .font(.system(size: 17, weight: value == selection ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(value == selection ? DesignColors.textPrimary : DesignColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: rowHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(title) \(displayValue(value))")
                        .id(value)
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, rowHeight * 2)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollPosition(id: $centeredValue, anchor: .center)
            .frame(height: rowHeight * 5)
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DesignColors.primary.opacity(0.10))
                    .frame(height: rowHeight)
                    .allowsHitTesting(false)
            }
            .onAppear { centeredValue = selection }
            .onChange(of: centeredValue) { _, value in
                guard let value, values.contains(value), selection != value else { return }
                selection = value
            }
            .onChange(of: selection) { _, value in
                if centeredValue != value { centeredValue = value }
            }
        }
        .frame(width: isPeriod ? 72 : 78)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func displayValue(_ value: Int) -> String {
        if isPeriod { return value == 0 ? "上午" : "下午" }
        return String(format: "%02d", value)
    }
}

private struct ScheduleStepButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isEnabled ? DesignColors.primary : DesignColors.textSecondary)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DesignColors.primary.opacity(configuration.isPressed ? 0.18 : 0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

enum AutomationRunMode: String, CaseIterable, Identifiable {
    case prompt
    case trigger

    var id: String { rawValue }
}

struct AutomationDraft: Equatable {
    private(set) var automationID: UUID?
    var title: String = ""
    var prompt: String = ""
    var runMode: AutomationRunMode = .prompt
    var triggerIDString: String = ""
    var frequencyKind: AutomationFrequency.Kind = .daily
    var dayInterval: Int = 2
    var scheduledAt: Date = Date()

    init() {}

    init(automation: AutomationFlow) {
        automationID = automation.id
        title = automation.title
        prompt = automation.prompt
        if let triggerId = automation.triggerId {
            runMode = .trigger
            triggerIDString = triggerId.uuidString
        } else {
            runMode = .prompt
            triggerIDString = ""
        }
        frequencyKind = automation.frequency.kind
        scheduledAt = automation.scheduledAt
        if case let .everyNDays(interval) = automation.frequency {
            dayInterval = AutomationFrequency.clampedDayInterval(interval)
        }
    }

    mutating func synchronize(with current: [AutomationFlow], previous: [AutomationFlow] = []) {
        guard let selected = current.first(where: { $0.id == automationID }) else {
            self = current.first.map(AutomationDraft.init(automation:)) ?? AutomationDraft()
            return
        }
        if let original = previous.first(where: { $0.id == automationID }),
           self == AutomationDraft(automation: original) {
            self = AutomationDraft(automation: selected)
        }
    }

    var canSave: Bool {
        switch runMode {
        case .prompt:
            return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .trigger:
            return UUID(uuidString: triggerIDString) != nil
        }
    }
}
