import RainyModel
import Testing
@testable import RainyModel
@testable import RainyScreens

struct BilingualLineTests {
    @Test(arguments: [
        ("君の名前を呼んだ 我呼唤了你的名字", "君の名前を呼んだ", "我呼唤了你的名字"),
        ("사랑해 我爱你", "사랑해", "我爱你"),
        ("Good morning, little cloud 早上好，小云朵", "Good morning, little cloud", "早上好，小云朵"),
        ("夢 を見た 做了 一个梦", "夢 を見た", "做了 一个梦"),
        ("Route 66 66号公路", "Route 66", "66号公路"),
        ("La la la ♪ 啦啦啦", "La la la ♪", "啦啦啦"),
        ("白いTシャツを着て　出かけよう 穿上白色T恤出发吧", "白いTシャツを着て 出かけよう", "穿上白色T恤出发吧"),
        ("사랑해我爱你", "사랑해", "我爱你"),
        ("窓をあけておくよ「我会开着窗 等雨停下」", "窓をあけておくよ", "我会开着窗 等雨停下"),
        ("The rain came back at nine「雨在九点又来了」", "The rain came back at nine", "雨在九点又来了"),
        ("「さよなら」と言った『说了再见』", "「さよなら」と言った", "说了再见"),
        ("Hold me tight (抱紧我)", "Hold me tight", "抱紧我"),
    ])
    func splits(line: String, original: String, translation: String) {
        let found = BilingualLine(line)
        #expect(found?.original == original)
        #expect(found?.translation == translation)
    }

    @Test(arguments: [
        "我们的 love story", "我坐着 bus 去买我的CD机", "他还没写完他的ABC", "君の声が聞こえた我听见了你的声音",
        "Song - 某某 (ソング)", "【Singer】", "「我爱你」", "君に言った「愛してる」", "Stay with me (oh yeah)",
        "我们的歌（副歌）", "待って「」", "Baby 我爱你 baby", "作词：某某", "雨の音が 雨の音が", "Just an English line",
        "Café au lait", "你好 世界", "", "♪",
    ])
    func leavesAlone(line: String) {
        #expect(BilingualLine(line) == nil)
    }
}

struct LyricSheetTests {
    private func lyrics(_ lines: [(Int64, String)], synced: Bool = true) -> Lyrics {
        var lyrics = Lyrics()
        lyrics.synced = synced
        lyrics.lines = lines.map { Lyrics.Line(start: $0.0, text: $0.1) }
        return lyrics
    }

    @Test func linesWithTheSameTimeAreOneLineInTwoLanguages() {
        let sheet = LyricSheet(lyrics([
            (1000, "Hold my hand"), (1000, "牵着我的手"), (2000, ""), (3000, "Chorus"), (3000, "Chorus"),
        ]))
        #expect(sheet.lines.map(\.text) == ["Hold my hand", "", "Chorus"])
        #expect(sheet.lines.map(\.translations) == [["牵着我的手"], [], []])
        #expect(sheet.lines.map(\.start) == [1, 2, 3])
        #expect(sheet.hasTranslations)
    }

    @Test func linesAreSplitWhenMostHoldBothLanguages() {
        let sheet = LyricSheet(lyrics([
            (-1, "Hold my hand 牵着我的手"), (-1, "Never let go 永不放开"), (-1, ""), (-1, "Oh oh oh"),
        ], synced: false))
        #expect(sheet.lines.map(\.text) == ["Hold my hand", "Never let go", "", "Oh oh oh"])
        #expect(sheet.lines.map(\.translations) == [["牵着我的手"], ["永不放开"], [], []])
        #expect(sheet.lines.allSatisfy { $0.start == nil })
    }

    @Test func aSongInOneLanguageStaysAsItIs() {
        let repeated = LyricSheet(lyrics([(-1, "Same"), (-1, "Same")], synced: false))
        #expect(repeated.lines.count == 2)
        let japanese = LyricSheet(lyrics([(0, "愛してる 永遠"), (1000, "君と歩いた道"), (2000, "忘れないで")]))
        #expect(!japanese.hasTranslations)
    }

    @Test func aSegmentHasTheLinesOfItsPart() {
        let segment = TrackSegment(position: 2, startMs: 60_000, endMs: 120_000)
        let whole = [(Int64(10_000), "Before"), (59_000, "Early"), (70_000, "Inside"), (120_000, "After")]
        let sheet = LyricSheet(lyrics(whole), segment: segment)
        #expect(sheet.lines.map(\.text) == ["Early", "Inside"])
        #expect(sheet.lines.map(\.start) == [0, 10])
        #expect(LyricSheet(lyrics(whole, synced: false), segment: segment).isEmpty)
    }

    @Test func theLineThatIsSung() {
        let sheet = LyricSheet(lyrics([(1000, "One"), (2500, "Two")]))
        #expect(sheet.activeLine(at: 0.5) == nil)
        #expect(sheet.activeLine(at: 1)?.text == "One")
        #expect(sheet.activeLine(at: 2.4)?.text == "One")
        #expect(sheet.activeLine(at: 100)?.text == "Two")
        #expect(sheet.nextStart(after: 1) == 2.5)
        #expect(sheet.nextStart(after: 2.5) == nil)
    }

    @Test(arguments: [("君の名前", "ja"), ("사랑해", "ko"), ("你的名字", "zh"), ("Hello", nil), ("我们的 love", nil)])
    func theLanguageToDrawIn(text: String, language: String?) {
        #expect(LyricSheet.Line.language(of: text) == language)
    }
}
