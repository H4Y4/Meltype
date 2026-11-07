// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 H4Y4

import XCTest
@testable import MeltypeIME

/// 候補の一覧に「中身の語の候補 + 助詞」を足すときの、助詞の見つけ方 (語の区切りは azooKey が実際に返したもの)。
final class AttachedParticlesTests: XCTestCase {
    private func words(_ pairs: [(String, String)]) -> [(word: String, reading: String)] {
        pairs.map { (word: $0.0, reading: $0.1) }
    }

    func testParticleAfterWord() {
        let splits = [words([("底", "てい"), ("で", "で")]), words([("帝", "てい"), ("で", "で")])]
        XCTAssertEqual(MeltypeConverter.attachedParticles(reading: "ていで", best: "底で", splits: splits), "で")
    }

    /// 1 位は文節ごと 1 語 (皮を) なので、2 位の区切り (川|を) を使う
    func testUsesLaterCandidateWhenBestIsOneWord() {
        let splits = [words([("皮を", "かわを")]), words([("川", "かわ"), ("を", "を")])]
        XCTAssertEqual(MeltypeConverter.attachedParticles(reading: "かわを", best: "皮を", splits: splits), "を")
    }

    func testTwoCharacterParticle() {
        let splits = [words([("底から", "ていから")]), words([("帝", "てい"), ("から", "から")])]
        XCTAssertEqual(MeltypeConverter.attachedParticles(reading: "ていから", best: "底から", splits: splits), "から")
    }

    /// 続けて付いた助詞 (に|は) はまとめて外す
    func testConsecutiveParticles() {
        let splits = [words([("川", "かわ"), ("に", "に"), ("は", "は")])]
        XCTAssertEqual(MeltypeConverter.attachedParticles(reading: "かわには", best: "川には", splits: splits), "には")
    }

    /// 1 位がその助詞で終わらない (きかい → 機械) なら、下位の候補の区切り (木|かい) を使わない
    func testIgnoresSplitThatBestDoesNotEndWith() {
        let splits = [words([("機械", "きかい")]), words([("木", "き"), ("かい", "かい")])]
        XCTAssertNil(MeltypeConverter.attachedParticles(reading: "きかい", best: "機械", splits: splits))
    }

    /// 2 語以上の最初の候補 (他|ベル) に助詞が無ければ、その先 (他|べる) は見ない (送りがなの べる を外さない)
    func testStopsAtFirstMultiWordCandidate() {
        let splits = [words([("食べる", "たべる")]), words([("他", "た"), ("ベル", "べる")]), words([("他", "た"), ("べる", "べる")])]
        XCTAssertNil(MeltypeConverter.attachedParticles(reading: "たべる", best: "食べる", splits: splits))
    }

    func testNoParticle() {
        let splits = [words([("世間体", "せけんてい")]), words([("世間", "せけん"), ("邸", "てい")])]
        XCTAssertNil(MeltypeConverter.attachedParticles(reading: "せけんてい", best: "世間体", splits: splits))
    }

    /// 全部ひらがなの候補 (かわを) でも、最初の語は中身の語として残す
    func testKeepsFirstWord() {
        let splits = [words([("かわ", "かわ"), ("を", "を")])]
        XCTAssertEqual(MeltypeConverter.attachedParticles(reading: "かわを", best: "かわを", splits: splits), "を")
        XCTAssertNil(MeltypeConverter.attachedParticles(reading: "を", best: "を", splits: [words([("を", "を")])]))
    }
}
