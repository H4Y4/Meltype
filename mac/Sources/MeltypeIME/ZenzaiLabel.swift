// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

/// fork: 候補の窓に「Zenzai」と出さない。本体は Zenzai の答えの候補に注記「Zenzai」を付け、
/// 出している文節に Zenzai の答えがあると案内の頭に「Zenzai · 」を足す (issue #1152)。Mac ではどちらも見せない。
enum ZenzaiLabel {
    static let name = "Zenzai"
    /// 本体が案内の部分をつなぐ区切り (ViewParts.JoinHints・PrependContextHint)
    static let separator = " · "

    /// 案内から「Zenzai」の部分を除く。ほかの部分はそのまま残す。
    static func hint(_ hint: String) -> String {
        hint.components(separatedBy: separator).filter { $0 != name }.joined(separator: separator)
    }

    /// 候補の注記から「Zenzai」を除く (半角・全角・英訳などは残す)。
    static func notes(_ notes: [String?]) -> [String?] {
        notes.map { $0 == name ? nil : $0 }
    }

    static func list(_ list: CandidateList?) -> CandidateList? {
        guard let list, list.notes.contains(name) else { return list }
        return CandidateList(items: list.items, notes: notes(list.notes), colors: list.colors, numbered: list.numbered,
                             selected: list.selected, selectedMeaning: list.selectedMeaning,
                             meaningDelayMs: list.meaningDelayMs, selectedMeaningDetail: list.selectedMeaningDetail)
    }
}
