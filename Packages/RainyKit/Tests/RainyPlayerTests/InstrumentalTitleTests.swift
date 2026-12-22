import Testing
@testable import RainyPlayer

/// The titles of the web player's own test.
struct InstrumentalTitleTests {
    @Test(arguments: [
        "Song (Instrumental)", "Song (instrumental ver.)", "Song [Inst.]", "Song (Inst)", "Song (TV Size Inst.)",
        "Song (Off Vocal Ver.)", "Song (off-vocal)", "Song -Instrumental-", "Song ~off vocal~", "Song 〜Off Vocal〜",
        "Song – Instrumental", "Song - Karaoke Version", "Song / off vocal", "Song (Original Karaoke)",
        "Song (Backing Track)", "Song (No Vocals)", "Song (Without Vocal)", "Song (Vocal Off)", "Song (MR)",
        "Song (Remastered) [Instrumental]", "Song (TV Size) - Instrumental", "Ｓｏｎｇ（Ｉｎｓｔｒｕｍｅｎｔａｌ）",
        "歌名 (伴奏)", "歌名（伴奏版）", "歌名【纯伴奏】", "歌名 - 伴奏", "歌名伴奏", "歌名 伴奏版", "歌名 (无人声版)",
        "歌名 (卡拉OK)", "曲名 (オリジナル・カラオケ)", "曲名 -off vocal-", "曲名 (オフボーカル)",
        "曲名 (インストゥルメンタル)", "曲名カラオケ版", "曲名 インスト ver.", "노래 (반주)", "Song Off Vocal",
        "Song Instrumental Ver.", "Song (Inst. [TV Size])", "Song [Off Vocal (Short)]", "Song (Instrumental Ver. 2)",
        "Song (Karaoke, Remastered)", "歌名 (完整版instrumental)",
    ])
    func aVersionMarkerCounts(title: String) {
        #expect(InstrumentalTitle.matches(title))
    }

    @Test(arguments: [
        "", "Song", "Instrumental", "(Instrumental)", "伴奏", "Instrumental (Live)", "Karaoke (feat. Someone)",
        "Song Instrumental", "Example Karaoke", "Song (Instant Mix)", "Song (Acoustic)", "Song (TV Size)",
        "Song (Remix)", "Song (A Cappella)", "Mr. Example (Remix)", "Song (Mr. Edit)", "X-Ray - Y", "无伴奏合唱",
        "歌名 (无伴奏)", "纯音乐", "歌名 (纯音乐版)", "曲名カラオケ", "ひとりカラオケ", "曲名インストゥルメンタル",
        "Song (feat. Karaoke Kid)", "Song (with The Instrumentals)", "Song (Live) - Instrumental Hall",
    ])
    func aTitleThatOnlyLooksSimilarDoesNot(title: String) {
        #expect(!InstrumentalTitle.matches(title))
    }
}
