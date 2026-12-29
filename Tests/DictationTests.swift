import XCTest

@testable import VazheCore

final class DictationTests: XCTestCase {
    let server = SpeechServer(
        name: "demo", endpoint: "https://speech.example.com/v1/audio/transcriptions", model: "whisper-large-v3")

    func testKeyboardMicTapRoutesFreshStaleAndProtectedSessions() {
        let now = Date()
        var status = MicStatus(updated: now)
        func route(_ state: MicStatus?, full: Bool = true, secure: Bool = false, pending: Bool = false) -> MicTap {
            MicTap.route(full: full, secure: secure, status: state, pending: pending, now: now)
        }
        XCTAssertEqual(route(nil), .requestApp)
        XCTAssertEqual(route(status, secure: true), .protected)
        XCTAssertEqual(route(status, full: false), .needAccess)
        XCTAssertEqual(route(status, pending: true), .wait)
        XCTAssertEqual(route(status), .record)
        status.state = .paused
        XCTAssertEqual(route(status), .resume)
        status.seconds = 300
        XCTAssertEqual(route(status), .showControls)
        for state in [MicStatus.State.recording, .processing, .result, .failed] {
            status.state = state
            XCTAssertEqual(route(status), .showControls)
        }
        status.updated = now.addingTimeInterval(-5)
        XCTAssertEqual(route(status), .requestApp)
    }

    func testPreferencesFromFirstBuildSurvive() throws {
        var old = Preferences()
        old.correction = true
        old.personalWords = "واژه‌کلید"
        old.engines = [Engine(id: "abc", name: "test", kind: .chat)]
        let data = try JSONEncoder().encode(old)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for name in ["appearance", "speechServers", "activeSpeechID"] { XCTAssertNil(object[name]) }
        var restored = try JSONDecoder().decode(Preferences.self, from: data)
        XCTAssertEqual(restored, old)
        XCTAssertNil(restored.speechServer)
        restored.speechServers = [server]
        XCTAssertNil(restored.speechServer)
        restored.activeSpeechID = server.id
        XCTAssertEqual(restored.speechServer, server)
        restored.speechServers = []
        XCTAssertNil(restored.speechServer)
    }

    func testHeights() {
        XCTAssertEqual(Appearance().points(landscape: false), 272)
        XCTAssertEqual(Appearance(height: 1).points(landscape: false), 216)
        XCTAssertEqual(Appearance(height: 500).points(landscape: false), 320)
        XCTAssertEqual(Appearance(height: 216).points(landscape: true), 170)
        XCTAssertEqual(Appearance(height: 320).points(landscape: true), 226)
    }

    func testWaveFormatAndClipping() throws {
        var samples = [Float](repeating: 0, count: 16000)
        samples[0] = 2
        samples[1] = -2
        samples[2] = .nan
        let wav = try SpeechAPI.wav(samples)
        XCTAssertEqual(wav.count, 32044)
        XCTAssertEqual(String(decoding: wav[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: wav[8..<16], as: UTF8.self), "WAVEfmt ")
        XCTAssertEqual(Array(wav[20..<28]), [1, 0, 1, 0, 128, 62, 0, 0])
        XCTAssertEqual(Array(wav[34..<36]), [16, 0])
        XCTAssertEqual(Array(wav[40..<44]), [0, 125, 0, 0])
        XCTAssertEqual(Array(wav[44..<50]), [255, 127, 1, 128, 0, 0])
        XCTAssertThrowsError(try SpeechAPI.wav([]))
    }

    func testPersianSpeechRequest() throws {
        let request = try SpeechAPI.request(
            server: server, key: "fake-key", language: "fa", samples: Array(repeating: 0.1, count: 3200))
        XCTAssertEqual(request.url?.host, "speech.example.com")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-key")
        let header = try XCTUnwrap(request.value(forHTTPHeaderField: "Content-Type"))
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"language\"\r\n\r\nfa\r\n"))
        XCTAssertTrue(body.contains("filename=\"speech.wav\""))
        XCTAssertTrue(body.contains("name=\"model\"\r\n\r\nwhisper-large-v3\r\n"))
        XCTAssertFalse(body.contains("fake-key"))
        XCTAssertTrue(body.hasSuffix("--" + String(header.split(separator: "=").last!) + "--\r\n"))
    }

    func testAutomaticLanguageAndCustomServer() throws {
        let request = try SpeechAPI.request(
            server: server, key: "", language: "auto", samples: Array(repeating: 0, count: 2000))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertFalse(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("name=\"language\""))
        var bad = server
        bad.endpoint = "http://example.org/stt"
        XCTAssertNil(bad.destination)
        bad.endpoint = "https://example.org/stt?token=test"
        XCTAssertNil(bad.destination)
        bad = server
        bad.model = "hi\r\ninjected"
        XCTAssertNil(bad.destination)
        XCTAssertThrowsError(try SpeechAPI.request(server: server, key: "abc\nline", language: "fa", samples: []))
    }

    func testTranscripts() throws {
        let data = Data(#"{"text":" سلام دنیا "}"#.utf8)
        XCTAssertEqual(try SpeechAPI.transcript(data, status: 200), "سلام دنیا")
        for code in [302, 401, 403, 429, 500] {
            XCTAssertThrowsError(try SpeechAPI.transcript(data, status: code))
        }
        XCTAssertThrowsError(try SpeechAPI.transcript(Data("{}".utf8), status: 200))
        XCTAssertThrowsError(try SpeechAPI.transcript(Data(count: 512001), status: 200))
    }

    func testStaleSessionCannotTriggerRecording() {
        let now = Date()
        var mic = MicStatus(updated: now)
        let cmd = MicCommand(id: UUID(), session: mic.session, action: .record, issued: now, revision: 0)
        XCTAssertTrue(mic.accepts(cmd, at: now))
        XCTAssertFalse(mic.accepts(cmd, at: now.addingTimeInterval(4)))
        XCTAssertFalse(MicStatus(updated: now).accepts(cmd, at: now))
        mic.revision += 1
        XCTAssertFalse(mic.accepts(cmd, at: now))
        XCTAssertFalse(mic.live(at: now.addingTimeInterval(5)))
        let signal = MicHeartbeat(session: mic.session, date: now)
        XCTAssertTrue(signal.isCurrent(for: mic.session, at: now))
        XCTAssertFalse(signal.isCurrent(for: UUID(), at: now))
        XCTAssertFalse(signal.isCurrent(for: mic.session, at: now.addingTimeInterval(6)))
    }

    func testCanOnlySendOnExplicitFinishOrRetry() {
        let now = Date()
        var mic = MicStatus(updated: now, host: "speech.example.com")
        func accepted(_ action: MicCommand.Action) -> Bool {
            mic.accepts(
                MicCommand(id: UUID(), session: mic.session, action: action, issued: now, revision: mic.revision),
                at: now)
        }
        XCTAssertFalse(accepted(.finish))
        mic.state = .recording
        XCTAssertTrue(accepted(.finish))
        XCTAssertFalse(accepted(.retry))
        mic.state = .paused
        mic.seconds = 300
        XCTAssertFalse(accepted(.resume))
        XCTAssertTrue(accepted(.finish))
        mic.state = .processing
        XCTAssertFalse(accepted(.finish))
        XCTAssertTrue(accepted(.cancel))
        mic.state = .failed
        XCTAssertTrue(accepted(.retry))
        mic.state = .result
        XCTAssertFalse(accepted(.retry))
        XCTAssertTrue(accepted(.close))
    }
}
