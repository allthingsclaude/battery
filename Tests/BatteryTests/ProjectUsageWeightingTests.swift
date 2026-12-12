import XCTest
@testable import Battery

/// The per-project share is a share of usage, not of raw tokens: models and
/// kinds of token are weighted by price, and each API response counts once
/// wherever Claude Code wrote it down.
final class ProjectUsageWeightingTests: XCTestCase {

    private var configDir: URL!
    private let stamp = ISO8601DateFormatter().string(from: Date())

    override func setUp() {
        super.setUp()
        configDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("battery-weighting-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: configDir)
        super.tearDown()
    }

    private struct Response {
        var id: String? = UUID().uuidString
        var model = "claude-opus-5-5"
        var input = 0
        var cacheWrite5m = 0
        var cacheWrite1h = 0
        var cacheRead = 0
        var output = 0
    }

    /// An assistant line laid out the way Claude Code writes one: the message
    /// opens with its model and id, and its usage follows the content.
    private func line(_ response: Response, project: String) -> String {
        let idField = response.id.map { #""id":"\#($0)","# } ?? ""
        return """
        {"parentUuid":null,"isSidechain":false,"message":{"model":"\(response.model)",\(idField)\
        "type":"message","role":"assistant","content":[{"type":"text","text":"ok"}],\
        "usage":{"input_tokens":\(response.input),\
        "cache_creation_input_tokens":\(response.cacheWrite5m + response.cacheWrite1h),\
        "cache_read_input_tokens":\(response.cacheRead),"output_tokens":\(response.output),\
        "cache_creation":{"ephemeral_1h_input_tokens":\(response.cacheWrite1h),\
        "ephemeral_5m_input_tokens":\(response.cacheWrite5m)},"speed":"standard"}},\
        "type":"assistant","timestamp":"\(stamp)","cwd":"/tmp/\(project)"}
        """
    }

    /// Writes a transcript at `path`, relative to the config dir's `projects`.
    private func write(_ responses: [Response], project: String, at path: String? = nil) throws {
        let file = configDir.appendingPathComponent("projects/-tmp-\(project)/" + (path ?? "\(UUID().uuidString).jsonl"))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try responses.map { line($0, project: project) }.joined(separator: "\n")
            .write(to: file, atomically: true, encoding: .utf8)
    }

    private func scan() -> [String: ProjectTokenUsage] {
        let usage = StatsCacheService(configDir: configDir.path).scanProjectTokenUsage(
            from: Date().addingTimeInterval(-3600),
            to: Date().addingTimeInterval(3600)
        )
        return Dictionary(uniqueKeysWithValues: usage.map { ($0.name, $0) })
    }

    func testSameTokensOnFableOutweighOpus() throws {
        try write([Response(model: "claude-opus-5-5", input: 1_000, output: 1_000)], project: "mozhe")
        try write([Response(model: "claude-fable-5-2", input: 1_000, output: 1_000)], project: "cell-icons")

        let usage = scan()
        XCTAssertEqual(usage["mozhe"]?.tokens, usage["cell-icons"]?.tokens)
        XCTAssertEqual(usage["cell-icons"]?.percentage ?? 0, 200.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(usage["mozhe"]?.percentage ?? 0, 100.0 / 3, accuracy: 1e-9)
    }

    /// A million cache reads on Opus 5.5 cost what ten thousand output tokens
    /// do, and a raw count let them swamp everything else.
    func testCacheReadsCountForWhatTheyCost() throws {
        try write([Response(cacheRead: 1_000_000)], project: "reader")
        try write([Response(output: 10_000)], project: "writer")

        let usage = scan()
        XCTAssertEqual(usage["reader"]?.tokens, 1_000_000)
        XCTAssertEqual(usage["reader"]?.percentage ?? 0, 50, accuracy: 1e-9)
        XCTAssertEqual(usage["writer"]?.percentage ?? 0, 50, accuracy: 1e-9)
    }

    func testOneHourCacheWritesCostMoreThanFiveMinuteOnes() throws {
        try write([Response(cacheWrite1h: 1_000_000)], project: "hour")
        try write([Response(cacheWrite5m: 1_000_000)], project: "minutes")

        let usage = scan()
        // Opus 5.5: $8 against $5 per million.
        XCTAssertEqual(usage["hour"]?.percentage ?? 0, 800.0 / 13, accuracy: 1e-9)
        XCTAssertEqual(usage["minutes"]?.percentage ?? 0, 500.0 / 13, accuracy: 1e-9)
    }

    /// Claude Code writes a response once per content block, each line carrying
    /// the response's whole usage, and a resumed session copies responses into
    /// its new transcript.
    func testEachResponseCountsOnceHoweverManyLinesCarryIt() throws {
        let thinkingTextAndToolCall = Response(id: "msg_01", input: 10, cacheRead: 5_000, output: 300)
        let next = Response(id: "msg_02", input: 20, output: 100)
        try write([thinkingTextAndToolCall, thinkingTextAndToolCall, next, thinkingTextAndToolCall], project: "battery")
        try write([thinkingTextAndToolCall], project: "battery")

        XCTAssertEqual(scan()["battery"]?.tokens, 5_310 + 120)
    }

    /// Lines without an id can't be told apart, so each one counts.
    func testLinesWithoutAnIDAllCount() throws {
        let response = Response(id: nil, input: 100)
        try write([response, response], project: "legacy")

        XCTAssertEqual(scan()["legacy"]?.tokens, 200)
    }

    func testSubagentTranscriptsCountTowardTheirProject() throws {
        try write([Response(input: 100)], project: "ampersand", at: "session.jsonl")
        try write([Response(input: 40)], project: "ampersand", at: "session/subagents/agent-a1.jsonl")
        try write([Response(input: 2)], project: "ampersand", at: "session/subagents/workflows/wf_1/agent-b2.jsonl")

        XCTAssertEqual(scan()["ampersand"]?.tokens, 142)
    }
}
