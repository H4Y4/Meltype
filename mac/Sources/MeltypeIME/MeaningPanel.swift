// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

import AppKit

/// fork: 選んでいる候補の意味を、候補の窓の横に出すパネル (macOS 標準の日本語入力が辞書の意味を出すのと同じ位置)。
/// 候補を選ぶとすぐ出し、選び直すたびに中身を入れ替える。見出し (はし【橋】)・切らない意味・出典の 3 段。
/// 候補の窓はすべての入力欄で共有するので、このパネルも 1 つだけ。
final class MeaningPanel {
    static let shared = MeaningPanel()

    /// パネルの幅 (意味は 2 つまで、1 つは 1〜3 行程度)。
    static let width: CGFloat = 280
    /// 候補の窓との間。
    static let gap: CGFloat = 4
    private static let padding: CGFloat = 10
    private static let fontSize: CGFloat = 13

    private var panel: NSPanel?
    private var label: NSTextField?

    private init() {}

    /// 国語辞典と同じ書き方の見出し (はし【橋】)。読みが無ければ語だけ (メール)、語も無ければ nil。
    static func title(word: String?, reading: String?) -> String? {
        guard let word, !word.isEmpty else { return nil }
        guard let reading, !reading.isEmpty, reading != word else { return word }
        return "\(reading)【\(word)】"
    }

    /// パネルの文: 太字の見出し、意味 (① ② …)、小さく出典。
    static func text(_ detail: MeaningDetail) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let heading = NSMutableParagraphStyle()
        heading.paragraphSpacing = 6
        heading.lineBreakMode = .byWordWrapping
        if let title = title(word: detail.word, reading: detail.reading) {
            text.append(NSAttributedString(string: title + "\n", attributes: [
                .font: NSFont.boldSystemFont(ofSize: fontSize + 2), .foregroundColor: NSColor.labelColor, .paragraphStyle: heading]))
        }
        let body = NSMutableParagraphStyle()
        body.paragraphSpacing = 3
        body.lineBreakMode = .byWordWrapping
        text.append(NSAttributedString(string: detail.full, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: body]))
        if !detail.source.isEmpty {
            let caption = NSMutableParagraphStyle()
            caption.paragraphSpacingBefore = 6
            text.append(NSAttributedString(string: "\n" + detail.source, attributes: [
                .font: NSFont.systemFont(ofSize: fontSize - 2), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: caption]))
        }
        return text
    }

    /// パネルの枠。candidates (候補の窓の枠、画面の座標) の右に出し、右に入らなければ左に出す。
    /// 高さは文の高さで、候補の窓より低ければ候補の窓と同じにする。候補の窓が入力位置の上にあるとき (growsUp) は下端を、
    /// 下にあるときは上端を候補の窓にそろえ、入力している行に重ならないようにする。
    static func frame(textHeight: CGFloat, beside candidates: NSRect, growsUp: Bool, visible: NSRect) -> NSRect {
        let height = min(max(textHeight + padding * 2, candidates.height), visible.height)
        var x = candidates.maxX + gap
        if x + width > visible.maxX { x = candidates.minX - gap - width }
        x = max(visible.minX, min(x, visible.maxX - width))
        let y = growsUp ? candidates.minY : candidates.maxY - height
        return NSRect(x: x, y: max(visible.minY, min(y, visible.maxY - height)), width: width, height: height)
    }

    func show(_ detail: MeaningDetail, beside candidates: NSRect, growsUp: Bool, level: NSWindow.Level) {
        guard !detail.full.isEmpty, candidates.width > 0, candidates.height > 0,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(candidates) }) ?? NSScreen.main else {
            hide()
            return
        }
        let (panel, label) = makePanel()
        label.attributedStringValue = Self.text(detail)
        let textWidth = Self.width - Self.padding * 2
        let textHeight = ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth, height: .greatestFiniteMagnitude)).height ?? 0)
        let frame = Self.frame(textHeight: textHeight, beside: candidates, growsUp: growsUp, visible: screen.visibleFrame)
        let shownHeight = min(textHeight, frame.height - Self.padding * 2)
        label.frame = NSRect(x: Self.padding, y: frame.height - Self.padding - shownHeight, width: textWidth, height: shownHeight)
        panel.level = level
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        panel.contentView?.setAccessibilityLabel(label.attributedStringValue.string)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> (NSPanel, NSTextField) {
        if let panel, let label { return (panel, label) }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 60),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // 候補の窓 (CompositionPanel) と同じ、角の丸いすりガラスの地と影
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // 打っている入力欄からフォーカスもクリックも奪わない
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        let content = CompositionPanel.makeBackground()
        content.setAccessibilityElement(true)
        content.setAccessibilityRole(.staticText)
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: Self.fontSize)
        label.textColor = .labelColor
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0
        label.isSelectable = false
        label.setAccessibilityElement(false)
        content.addSubview(label)
        panel.contentView = content
        self.panel = panel
        self.label = label
        return (panel, label)
    }
}
