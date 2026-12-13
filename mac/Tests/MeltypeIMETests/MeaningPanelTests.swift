// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

import XCTest
@testable import MeltypeIME

final class MeaningPanelTests: XCTestCase {
    func testTitleIsLikeAJapaneseDictionary() {
        XCTAssertEqual(MeaningPanel.title(word: "橋", reading: "はし"), "はし【橋】")
        XCTAssertEqual(MeaningPanel.title(word: "メール", reading: nil), "メール", "読みが無ければ語だけ")
        XCTAssertEqual(MeaningPanel.title(word: "さくら", reading: "さくら"), "さくら", "読みと語が同じなら語だけ")
        XCTAssertNil(MeaningPanel.title(word: nil, reading: "はし"))
    }

    func testTextHasHeadingMeaningAndSource() {
        let text = MeaningPanel.text(MeaningDetail(word: "橋", reading: "はし", full: "① 渡るもの。\n② 仲立ち。", source: "ウィクショナリー日本語版"))
        XCTAssertEqual(text.string, "はし【橋】\n① 渡るもの。\n② 仲立ち。\nウィクショナリー日本語版")
    }

    func testFrameSitsBesideTheCandidateWindow() {
        let visible = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let candidates = NSRect(x: 100, y: 300, width: 200, height: 150)
        let below = MeaningPanel.frame(textHeight: 40, beside: candidates, growsUp: false, visible: visible)
        XCTAssertEqual(below.minX, candidates.maxX + MeaningPanel.gap, "右に出す")
        XCTAssertEqual(below.maxY, candidates.maxY, "入力位置の下の窓とは上端をそろえる")
        XCTAssertEqual(below.height, candidates.height, "文が短ければ候補の窓と同じ高さ")
        let above = MeaningPanel.frame(textHeight: 400, beside: candidates, growsUp: true, visible: visible)
        XCTAssertEqual(above.minY, candidates.minY, "入力位置の上の窓とは下端をそろえ、上に伸ばす")
        XCTAssertGreaterThan(above.height, candidates.height)
        let right = MeaningPanel.frame(textHeight: 40, beside: NSRect(x: 800, y: 300, width: 150, height: 150), growsUp: false, visible: visible)
        XCTAssertEqual(right.maxX, 800 - MeaningPanel.gap, "右に入らなければ左に出す")
    }

    func testDecodesDetailFromTheCore() throws {
        let json = #"{"items":["橋","箸"],"notes":[null,null],"numbered":true,"selected":0,"selectedMeaning":"渡る…","meaningDelayMs":1500,"#
            + #""selectedMeaningDetail":{"word":"橋","reading":"はし","full":"渡るもの。","source":"JMdict"}}"#
        let list = try JSONDecoder().decode(CandidateList.self, from: Data(json.utf8))
        XCTAssertEqual(list.selectedMeaningDetail, MeaningDetail(word: "橋", reading: "はし", full: "渡るもの。", source: "JMdict"))
    }
}
