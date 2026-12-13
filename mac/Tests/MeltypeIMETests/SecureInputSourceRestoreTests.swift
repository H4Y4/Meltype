// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

import XCTest
@testable import MeltypeIME

final class SecureInputSourceRestoreTests: XCTestCase {
    private let meltype = SecureInputSourceRestore.meltypeSourceID
    private let abc = "com.apple.keylayout.ABC"

    func testTracksOnlyMeltypeToLayoutDuringSecureInput() {
        XCTAssertTrue(SecureInputSourceRestore.shouldTrack(previous: meltype, current: abc, secureEventInput: true))
        XCTAssertFalse(SecureInputSourceRestore.shouldTrack(previous: meltype, current: abc, secureEventInput: false), "ユーザーが自分で ABC にした")
        XCTAssertFalse(SecureInputSourceRestore.shouldTrack(previous: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", current: abc, secureEventInput: true))
        XCTAssertFalse(SecureInputSourceRestore.shouldTrack(previous: meltype, current: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", secureEventInput: true))
    }

    func testRestoresWhenLeavingThePasswordField() {
        func decide(_ current: String?, secure: Bool, field: Bool?, secureOnly: Bool = false) -> SecureInputSourceRestore.Decision {
            SecureInputSourceRestore.decide(current: current, layout: abc, secureEventInput: secure, focusedFieldIsSecure: field, secureOnly: secureOnly)
        }
        XCTAssertEqual(decide(abc, secure: true, field: true), .wait, "まだパスワード欄")
        XCTAssertEqual(decide(abc, secure: true, field: nil), .wait, "欄が分からない間は Secure Event Input を待つ")
        XCTAssertEqual(decide(abc, secure: false, field: nil), .restore, "Secure Event Input が切れた")
        XCTAssertEqual(decide(abc, secure: true, field: false), .restore, "裏のアプリが Secure Event Input を持ったままでも、今の欄はパスワード欄でない")
        XCTAssertEqual(decide(abc, secure: true, field: false, secureOnly: true), .wait, "戻してもすぐ切り替えられたら、欄の判定は使わない")
        XCTAssertEqual(decide(meltype, secure: true, field: true), .stop, "macOS が戻した")
        XCTAssertEqual(decide("com.apple.keylayout.US", secure: false, field: nil), .stop, "ユーザーがほかを選んだ")
    }
}
