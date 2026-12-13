// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

import Cocoa
import Carbon.HIToolbox

/// fork: パスワード欄 (Secure Event Input) で macOS が Meltype から ABC などのキー配列に切り替えたら、欄を出たときに Meltype に戻す。
/// 標準の日本語入力は自分の英字モードに移って欄を出ると戻るが、Meltype は日本語のモードしか持たないので、macOS は別の入力ソース (ABC) に切り替え、
/// そのまま戻さない (本家 #1932 は、ブラウザのパスワード欄から出たときの入力ソースの復帰を対象外にしている)。
final class SecureInputSourceRestore: NSObject {
    enum Decision: Equatable {
        /// まだパスワード欄にいる
        case wait
        /// 欄を出たので Meltype を選び直す
        case restore
        /// ほかの入力ソースが選ばれた (ユーザーが選んだ・macOS が戻した)。戻さない
        case stop
    }

    static let meltypeSourceID = InputSourceRegistration.identifier + ".Japanese"

    /// 切り替わった先がキー配列 (ABC・US など) か
    static func isKeyboardLayout(_ id: String?) -> Bool { id?.hasPrefix("com.apple.keylayout.") == true }

    /// 入力ソースが切り替わったときに、戻すために追い始めるか。Meltype からキー配列に、Secure Event Input の間に切り替わったときだけ
    static func shouldTrack(previous: String?, current: String?, secureEventInput: Bool) -> Bool {
        previous == meltypeSourceID && isKeyboardLayout(current) && secureEventInput
    }

    /// 追っている間の判断。layout は切り替わった先のキー配列。
    /// secureOnly なら、フォーカスのある欄の判定は使わず Secure Event Input が切れるのを待つ (戻してもすぐ切り替えられたとき)
    static func decide(current: String?, layout: String, secureEventInput: Bool, focusedFieldIsSecure: Bool?, secureOnly: Bool) -> Decision {
        if current != layout { return .stop }
        if !secureEventInput { return .restore }
        // ほかのアプリ (裏の Bitwarden・Chrome など) が Secure Event Input を持ったままのこともあるので、今の欄がパスワード欄でないと分かれば戻す
        if !secureOnly, focusedFieldIsSecure == false { return .restore }
        return .wait
    }

    static let shared = SecureInputSourceRestore()

    private var lastSource: String? = ModeServices.currentInputSourceID()
    private var layout: String?
    private var timer: Timer?
    private var startedAt = Date()
    private var restoredAt: Date?
    private var secureOnly = false

    // 追うのは長くても 30 分 (パスワード欄に入ったまま離れたとき)
    private static let maxTracking: TimeInterval = 30 * 60
    // 戻してからこの時間のうちにまた切り替えられたら、まだパスワード欄にいる
    private static let bounceWindow: TimeInterval = 2

    func start() {
        // Meltype は裏で動くアプリなので、通知を溜めずにすぐ受け取る
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(sourceChanged), name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func sourceChanged() {
        let current = ModeServices.currentInputSourceID()
        defer { lastSource = current }
        guard current != lastSource,
              Self.shouldTrack(previous: lastSource, current: current, secureEventInput: IsSecureEventInputEnabled()), let current else { return }
        secureOnly = restoredAt.map { Date().timeIntervalSince($0) < Self.bounceWindow } ?? false
        layout = current
        startedAt = Date()
        NSLog("Meltype: パスワード欄で入力ソースが切り替わりました。欄を出たら Meltype に戻します%@", secureOnly ? " (Secure Event Input が切れたら)" : "")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        guard let layout else { return finish() }
        if Date().timeIntervalSince(startedAt) > Self.maxTracking { return finish() }
        let focused = secureOnly || !AXIsProcessTrusted() ? nil : MeltypeInputController.frontmostFieldIsSecure()
        switch Self.decide(current: ModeServices.currentInputSourceID(), layout: layout, secureEventInput: IsSecureEventInputEnabled(),
                           focusedFieldIsSecure: focused, secureOnly: secureOnly) {
        case .wait: return
        case .stop: finish()
        case .restore:
            finish()
            if Self.select(Self.meltypeSourceID) {
                restoredAt = Date()
                NSLog("Meltype: パスワード欄を出たので、入力ソースを Meltype に戻しました")
            }
        }
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        layout = nil
    }

    private static func select(_ id: String) -> Bool {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first else { return false }
        return TISSelectInputSource(source) == noErr
    }
}
