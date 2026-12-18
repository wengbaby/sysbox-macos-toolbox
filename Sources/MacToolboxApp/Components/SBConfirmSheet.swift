// SBConfirmSheet.swift — 通用确认 Sheet / 提权预确认（DESIGN-SYSTEM §6.10；MOTION-SPEC §4.11）

import SwiftUI
import AppKit

struct SBImpactItem: Identifiable {
    let id = UUID()
    var label: String
    var value: String
}

struct SBConfirmRequest: Identifiable {
    let id = UUID()
    var kind: SBStatusKind = .warning
    var systemImage: String = "exclamationmark.triangle.fill"
    var title: String
    var message: String
    var impacts: [SBImpactItem] = []
    var requiresAdmin: Bool = false
    var confirmCheckTitle: String? = nil
    var confirmTitle: String
    var cancelTitle: String = "取消"
    var destructive: Bool = false
    var footnote: String? = nil
    /// 执行完成后是否自动关闭（失败时由 onConfirm 返回错误文案并保留 Sheet）。
    var onConfirm: (() async -> String?)?

    init(kind: SBStatusKind = .warning,
         systemImage: String = "exclamationmark.triangle.fill",
         title: String,
         message: String,
         impacts: [SBImpactItem] = [],
         requiresAdmin: Bool = false,
         confirmCheckTitle: String? = nil,
         confirmTitle: String,
         cancelTitle: String = "取消",
         destructive: Bool = false,
         footnote: String? = nil,
         onConfirm: (() async -> String?)? = nil) {
        self.kind = kind
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.impacts = impacts
        self.requiresAdmin = requiresAdmin
        self.confirmCheckTitle = confirmCheckTitle
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.destructive = destructive
        self.footnote = footnote
        self.onConfirm = onConfirm
    }
}

struct SBConfirmSheet: View {
    let request: SBConfirmRequest
    /// 宿主可通过 Binding 控制关闭；Sheet 内部成功后也会调用 dismiss。
    var onCancel: (() -> Void)? = nil
    var onConfirmed: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var checked = false
    @State private var busy = false
    @State private var errorText: String?
    @FocusState private var cancelFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            HStack(alignment: .top, spacing: SBSpace.s2_5) {
                Image(systemName: request.systemImage)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(request.kind == .danger ? SBColor.status.danger.text : (request.kind == .info ? SBColor.status.info.text : (request.kind == .warning ? SBColor.status.warning.text : SBColor.accent.text)))
                    .frame(width: 24, height: 24)
                Text(request.title)
                    .font(SBFont.dialogTitle)
                    .foregroundStyle(SBColor.text.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: SBSpace.s2)
                if request.requiresAdmin {
                    SBStatusBadge(text: "需要管理员权限", kind: .warning, systemImage: "lock.shield")
                }
            }

            Text(request.message)
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            if !request.impacts.isEmpty {
                impactList
            }

            if request.requiresAdmin {
                Label("将调用 macOS 管理员认证（Touch ID 或密码）。SysBox 不会保存你的密码。", systemImage: "lock.shield")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let footnote = request.footnote, !footnote.isEmpty {
                Text(footnote)
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let checkTitle = request.confirmCheckTitle {
                SBCheckbox(title: checkTitle, isOn: checked) { checked = $0 }
            }

            if let errorText, !errorText.isEmpty {
                Label(errorText, systemImage: "xmark.octagon.fill")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.status.danger.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, SBSpace.s2_5)
                    .padding(.vertical, SBSpace.s2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SBColor.status.danger.bg, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.status.danger.border, lineWidth: 1))
            }

            HStack(spacing: SBSpace.s2) {
                Spacer()
                SBButton(title: request.cancelTitle, kind: .secondary) {
                    cancel()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(busy)

                if request.destructive {
                    SBButton(title: busy ? "正在执行…" : request.confirmTitle, systemImage: request.kind == .info ? nil : nil, kind: .destructive, isLoading: busy, isEnabled: canConfirm) {
                        confirm()
                    }
                } else {
                    SBButton(title: busy ? "正在执行…" : request.confirmTitle, kind: .primary, isLoading: busy, isEnabled: canConfirm) {
                        confirm()
                    }
                }
            }
            .padding(.top, SBSpace.s1)
        }
        .padding(SBSpace.s6)
        .frame(width: 520)
        .background(SBColor.bg.elevated)
        .onAppear { checked = request.confirmCheckTitle == nil }
    }

    private var canConfirm: Bool {
        request.confirmCheckTitle == nil || checked
    }

    private var impactList: some View {
        VStack(alignment: .leading, spacing: 0) {
            SBOverlineText(text: "影响清单")
                .padding(.bottom, SBSpace.s2)
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                ForEach(request.impacts) { item in
                    HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                        Text(item.label)
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                            .frame(width: 84, alignment: .leading)
                        Text(item.value)
                            .font(SBFont.monoM)
                            .foregroundStyle(SBColor.text.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(SBSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }

    private func cancel() {
        onCancel?()
        dismiss()
    }

    private func confirm() {
        guard let action = request.onConfirm else {
            onConfirmed?()
            dismiss()
            return
        }
        busy = true
        errorText = nil
        Task { @MainActor in
            let error = await action()
            busy = false
            if let error, !error.isEmpty {
                errorText = error
            } else {
                onConfirmed?()
                dismiss()
            }
        }
    }
}

/// 只读文本 Sheet（导出预览 / 差异查看 / 日志预览）。
struct SBTextPreviewSheet: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String = "doc.text"
    let text: String
    var copyLabel: String = "复制全部"
    var primaryTitle: String? = nil
    var primaryAction: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(SBColor.accent.text)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(SBFont.dialogTitle).foregroundStyle(SBColor.text.primary)
                    if let subtitle { Text(subtitle).font(SBFont.callout).foregroundStyle(SBColor.text.secondary) }
                }
                Spacer()
            }
            ScrollView {
                Text(text.isEmpty ? "（空）" : text)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(SBSpace.s3)
            }
            .frame(minHeight: 200, maxHeight: 420)
            .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))

            HStack(spacing: SBSpace.s2) {
                Spacer()
                SBButton(title: copied ? "已复制" : copyLabel, systemImage: "doc.on.doc", kind: .secondary, size: .regular) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                }
                if let primaryTitle, let primaryAction {
                    SBButton(title: primaryTitle, kind: .primary) {
                        primaryAction()
                        dismiss()
                    }
                }
                SBButton(title: "关闭", kind: .secondary) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(SBSpace.s6)
        .frame(width: 620)
        .background(SBColor.bg.elevated)
        .onDisappear { copied = false }
    }
}
