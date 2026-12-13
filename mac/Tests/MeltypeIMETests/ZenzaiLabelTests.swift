// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

import XCTest
@testable import MeltypeIME

final class ZenzaiLabelTests: XCTestCase {
    func testHintDropsOnlyZenzai() {
        let guide = "←→ 文節　Space/↓ 候補　Enter 確定"
        XCTAssertEqual(ZenzaiLabel.hint("Zenzai · " + guide), guide)
        XCTAssertEqual(ZenzaiLabel.hint("リアルタイム敬語変換 ON · Zenzai · " + guide), "リアルタイム敬語変換 ON · " + guide)
        XCTAssertEqual(ZenzaiLabel.hint("Zenzai"), "", "案内を出さない設定では文脈の案内だけが来る")
        XCTAssertEqual(ZenzaiLabel.hint(guide), guide)
    }

    func testNotesDropOnlyZenzai() {
        XCTAssertEqual(ZenzaiLabel.notes(["Zenzai", nil, "全角", "英訳"]), [nil, nil, "全角", "英訳"])
    }

    func testListKeepsEverythingElse() {
        let list = CandidateList(items: ["橋", "箸"], notes: ["Zenzai", "半角"], numbered: true, selected: 1,
                                 selectedMeaning: "m", meaningDelayMs: 1500)
        let shown = ZenzaiLabel.list(list)
        XCTAssertEqual(shown?.items, ["橋", "箸"])
        XCTAssertEqual(shown?.notes, [nil, "半角"])
        XCTAssertEqual(shown?.selected, 1)
        XCTAssertEqual(shown?.selectedMeaning, "m")
        XCTAssertNil(ZenzaiLabel.list(nil))
    }
}
