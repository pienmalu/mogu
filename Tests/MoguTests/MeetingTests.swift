import XCTest

final class MeetingTests: XCTestCase {
    // MARK: - speech.cpp の出力

    func testParsesSpeechEvents() {
        XCTAssertEqual(Transcriber.parse(#"{"type":"input_audio_buffer.speech_started","audio_start_ms":9972,"item_id":"a"}"#),
                       .started(id: "a", ms: 9972))
        XCTAssertEqual(Transcriber.parse(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"a","delta":"それでは"}"#),
                       .delta(id: "a", text: "それでは"))
        XCTAssertEqual(Transcriber.parse(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"それでは始めます。"}"#),
                       .completed(id: "a", text: "それでは始めます。"))
        XCTAssertNil(Transcriber.parse(#"{"type":"input_audio_buffer.committed","item_id":"a"}"#))
        XCTAssertNil(Transcriber.parse("reading 16-bit PCM"))
    }

    /// 録っている間の様子を、1行にする。音が届いていない、speech.cpp が読んでいない、文字が返らない、を見分けられる。
    func testDescribesAudioHealth() {
        let fine = MeetingAudio.Health(seconds: 30, peak: 0.62, transcriber: Transcriber.Stats(pendingBytes: 0, droppedBytes: 0, events: 12))
        let me = MeetingAudio.Health(seconds: 30, peak: 0.41, transcriber: Transcriber.Stats(events: 3))
        XCTAssertEqual(MeetingAudio.describe(other: fine, me: me),
                       "相手: 音 30.0 秒・最大 0.62・待ち 0.0 秒・返り 12 行 ／ 自分: 音 30.0 秒・最大 0.41・待ち 0.0 秒・返り 3 行")
        // speech.cpp が音を読んでいない（待ちが増える）、終わっている（捨てた）
        let stuck = MeetingAudio.Health(seconds: 30, peak: 0.5, transcriber: Transcriber.Stats(pendingBytes: 32000 * 45, droppedBytes: 32000 * 3, events: 0))
        XCTAssertTrue(MeetingAudio.describe(other: stuck, me: me).hasPrefix("相手: 音 30.0 秒・最大 0.50・待ち 45.0 秒・捨てた 3.0 秒・返り 0 行 ／"))
        // まだ相手の声が聞こえていない、Mac の音を取れていない
        let quiet = MeetingAudio.Health(seconds: 30, peak: 0.05, transcriber: nil)
        XCTAssertTrue(MeetingAudio.describe(other: quiet, me: me).hasPrefix("相手: 音 30.0 秒・最大 0.05・文字起こしは始めていない ／"))
        XCTAssertTrue(MeetingAudio.describe(other: nil, me: me).hasPrefix("相手: Mac の音を取っていない ／ 自分: "))
    }

    // MARK: - 文字起こしの形

    func testClock() {
        XCTAssertEqual(MeetingTranscript.clock(0), "00:00")
        XCTAssertEqual(MeetingTranscript.clock(307.9), "05:07")
        XCTAssertEqual(MeetingTranscript.clock(3907), "1:05:07")
    }

    func testInPersonMeetingHasNoSpeakerLabels() {
        let items = [Utterance(start: 0, speaker: .me, text: "始めます。"), Utterance(start: 4, speaker: .me, text: "議題は2つです。")]
        XCTAssertEqual(MeetingTranscript.markdown(items), "`00:00` 始めます。議題は2つです。")
    }

    func testOnlineMeetingLabelsSpeakersAndSortsByTime() {
        let items = [Utterance(start: 12, speaker: .me, text: "はい。"),
                     Utterance(start: 3, speaker: .other, text: "聞こえますか。"),
                     Utterance(start: 70, speaker: .other, text: "では次へ。")]
        XCTAssertEqual(MeetingTranscript.markdown(items),
                       "`00:03` **相手** 聞こえますか。\n\n`00:12` **自分** はい。\n\n`01:10` **相手** では次へ。")
        XCTAssertEqual(MeetingTranscript.plain(items), "[00:03] 相手: 聞こえますか。\n[00:12] 自分: はい。\n[01:10] 相手: では次へ。")
    }

    func testLongSpeechIsSplitIntoParagraphs() {
        let items = (0..<6).map { Utterance(start: Double($0) * 10, speaker: .me, text: String(repeating: "あ", count: 50)) }
        let paragraphs = MeetingTranscript.paragraphs(items, limit: 160)
        XCTAssertEqual(paragraphs.map(\.start), [0, 40])
        XCTAssertEqual(paragraphs.map(\.text.count), [203, 101])  // 間に「、」が入る
    }

    /// 文字起こしは句読点を付けないことが多い。つなぐときに、切れ目が分かるように区切りを入れる。
    func testUnpunctuatedUtterancesAreJoinedWithSeparators() {
        let items = ["ありがとうございます。", "職歴にも触れていただいたかと思うんですけれども", "詳しくお伺いしていきたいとおもいます",
                     "ご説明いただいてもよろしいでしょうか"].enumerated().map { Utterance(start: Double($0.offset), speaker: .other, text: $0.element) }
        XCTAssertEqual(MeetingTranscript.paragraphs(items).map(\.text),
                       ["ありがとうございます。職歴にも触れていただいたかと思うんですけれども、詳しくお伺いしていきたいとおもいます。ご説明いただいてもよろしいでしょうか"])
        XCTAssertEqual(MeetingTranscript.separator(after: "では次へ。"), "")
        XCTAssertEqual(MeetingTranscript.separator(after: "なぜですか？"), "")
        XCTAssertEqual(MeetingTranscript.separator(after: "研究とか"), "、")
        XCTAssertEqual(MeetingTranscript.separator(after: "ほかに何か"), "、")
        XCTAssertEqual(MeetingTranscript.separator(after: "案をいくつか"), "、")
        XCTAssertEqual(MeetingTranscript.separator(after: "そうですか"), "。")
        XCTAssertEqual(MeetingTranscript.separator(after: ""), "")
    }

    func testChunksSplitAtLineBreaks() {
        let text = ["一行目です", "二行目です", "三行目です"].joined(separator: "\n")
        XCTAssertEqual(MeetingTranscript.chunks(text, limit: 11), ["一行目です\n二行目です", "三行目です"])
        XCTAssertEqual(MeetingTranscript.chunks(text, limit: 1000), [text])
        XCTAssertEqual(MeetingTranscript.chunks("", limit: 10), [])
    }

    // MARK: - ノートへの入れ方

    func testTranscriptSectionKeepsOneBlankLineAfterNotes() {
        let items = [Utterance(start: 0, speaker: .me, text: "はい。")]
        XCTAssertEqual(MeetingTranscript.section(items, after: "# 会議\n\nメモ"), "\n\n## 文字起こし\n\n`00:00` はい。\n")
        XCTAssertEqual(MeetingTranscript.section(items, after: "# 会議\n\n"), "## 文字起こし\n\n`00:00` はい。\n")
    }

    func testSummaryGoesBeforeTranscript() {
        let body = "# 会議\n\nメモ\n\n## 文字起こし\n\n`00:00` はい。\n"
        let (location, text) = MeetingTranscript.summaryInsertion("## 要約\n- 決めた\n", into: body)
        let result = (body as NSString).replacingCharacters(in: NSRange(location: location, length: 0), with: text)
        XCTAssertEqual(result, "# 会議\n\nメモ\n\n## 要約\n- 決めた\n\n## 文字起こし\n\n`00:00` はい。\n")
    }

    func testSummaryGoesToEndWhenTranscriptHeadingWasRemoved() {
        let (location, text) = MeetingTranscript.summaryInsertion("## 要約\n- 決めた", into: "# 会議\n\nメモ")
        XCTAssertEqual(location, ("# 会議\n\nメモ" as NSString).length)
        XCTAssertEqual(text, "\n\n## 要約\n- 決めた\n")
    }

    // MARK: - 要約の頼み方

    func testCleanDropsFencesAndPreamble() {
        let output = "はい、まとめます。\n```markdown\n## 要約\n- 決めた\n\n## TODO\n- [ ] やる\n```"
        XCTAssertEqual(MeetingPrompt.clean(output), "## 要約\n- 決めた\n\n## TODO\n- [ ] やる")
    }

    /// 決定事項や TODO が「なし」だけなら、見出しごと落とす。要約は残す。
    func testCleanDropsSectionsThatSayNothing() {
        let output = "## 要約\n- 職歴を聞いた\n\n## 決定事項\n- なし\n\n## TODO\n- [ ] なし。\n"
        XCTAssertEqual(MeetingPrompt.clean(output), "## 要約\n- 職歴を聞いた")
        let mixed = "## 要約\n- 話した\n\n## 決定事項\n- なし\n\n## TODO\n- [ ] 田中さんが金曜までに見積もりを出す\n- なし"
        XCTAssertEqual(MeetingPrompt.clean(mixed), "## 要約\n- 話した\n\n## TODO\n- [ ] 田中さんが金曜までに見積もりを出す\n- なし")
        XCTAssertEqual(MeetingPrompt.clean("## 要約\n- なし"), "## 要約\n- なし")
        XCTAssertEqual(MeetingPrompt.clean("見出しのない答え"), "見出しのない答え")
    }

    func testMemoIsNotesWithoutTitleAndTranscript() {
        let body = "# 会議 2026-11-14 15:00\n\n田中さんが担当\n\n## 文字起こし\n\n`00:00` はい。\n"
        XCTAssertEqual(MeetingPrompt.memo(from: body).trimmingCharacters(in: .whitespacesAndNewlines), "田中さんが担当")
    }

    // MARK: - 落ちたときの控え

    func testJournalKeepsUtterancesUntilFinished() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mogu-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = MeetingJournal(url: folder.appendingPathComponent("journal.jsonl"))
        XCTAssertNil(journal.leftover())

        let started = Date(timeIntervalSince1970: 1_800_000_000)
        journal.begin(started: started)
        journal.append(Utterance(start: 1, speaker: .me, text: "一つ目"))
        journal.append(Utterance(start: 9, speaker: .other, text: "二つ目"))
        let left = try XCTUnwrap(journal.leftover())
        XCTAssertEqual(left.started, started)
        XCTAssertEqual(left.utterances.map(\.text), ["一つ目", "二つ目"])

        journal.finish()
        XCTAssertNil(journal.leftover())
    }
}

/// 録音の途中で speech.cpp が止まったら、1回だけ起動し直す。2回目は知らせて止める。
/// speech.cpp の代わりに、1行返して終わるだけの小さな sh を使う（一時フォルダの中だけで動かす）。
final class TranscriberRestartTests: XCTestCase {
    final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [TranscriberEvent] = []
        var all: [TranscriberEvent] { lock.withLock { list } }
        func add(_ event: TranscriberEvent) { lock.withLock { list.append(event) } }
    }

    func testRestartsOnceWhenSpeechStops() async throws {
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory
        let home = tmp.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent("vendor"), withIntermediateDirectories: true)
        let speech = home.appendingPathComponent("vendor/speech")
        // 1行（話し始め）を返して、すぐに終わる。何回動いたかを runs に残す
        try """
        #!/bin/sh
        echo x >> "\(home.path)/runs"
        echo '{"type":"input_audio_buffer.speech_started","audio_start_ms":100,"item_id":"a"}'
        exit 3
        """.write(to: speech, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: speech.path)

        let transcriber = Transcriber(files: SpeechFiles(home: home))
        let events = Events()
        transcriber.onEvent = { events.add($0) }
        transcriber.start()
        let limit = Date().addingTimeInterval(10)
        while events.all.filter({ if case .failed = $0 { true } else { false } }).count < 2, Date() < limit {
            transcriber.append(Data(count: 3200))  // 0.1 秒ぶんの無音
            try await Task.sleep(for: .milliseconds(50))
        }
        await transcriber.finish(timeout: 2)

        let failures = events.all.compactMap { if case let .failed(message) = $0 { message } else { nil } }
        XCTAssertEqual(failures.count, 2, "\(events.all)")
        XCTAssertTrue(failures[0].contains("起動し直しました"), failures[0])
        XCTAssertTrue(failures[1].hasPrefix("speech.cpp が止まりました"), failures[1])
        XCTAssertEqual(try String(contentsOf: home.appendingPathComponent("runs"), encoding: .utf8), "x\nx\n")  // 起動し直すのは1回だけ
        // 起動し直した後の発言は、前の id と混ざらない
        let ids = events.all.compactMap { if case let .started(id, _) = $0 { id } else { nil } }
        XCTAssertEqual(ids, ["a", "1-a"])
    }

    /// 起動し直した speech.cpp の時刻は、それまでに流した音の長さだけ後ろにずらす。
    func testShiftsTheRestartedEvents() {
        XCTAssertEqual(Transcriber.shift(.started(id: "a", ms: 100), by: 0, generation: 0), .started(id: "a", ms: 100))
        XCTAssertEqual(Transcriber.shift(.started(id: "a", ms: 100), by: 5000, generation: 1), .started(id: "1-a", ms: 5100))
        XCTAssertEqual(Transcriber.shift(.completed(id: "a", text: "はい"), by: 5000, generation: 1), .completed(id: "1-a", text: "はい"))
        XCTAssertEqual(Transcriber.bytesPerMs, 32)
    }
}
