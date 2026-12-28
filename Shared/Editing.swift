import SwiftUI

#if canImport(FoundationModels)
    import FoundationModels
#endif

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum EditorService {
    static func apple(_ text: String, _ prompt: String) async throws -> String {
        #if canImport(FoundationModels)
            if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
                let session = LanguageModelSession { prompt }
                do { return try await session.respond(to: text).content } catch { throw EditError.unavailable }
            }
        #endif
        throw EditError.unavailable
    }

    static func remote(_ engine: Engine, _ text: String, _ prompt: String, segmented: Bool) async throws -> String {
        let key = try Vault.key(engine.id)
        guard !key.isEmpty || engine.endpoint != Engine.openAIChat else { throw EditError.key }
        let segments = segmented ? TranslationSegments(source: text, engine: engine) : nil
        let request = try Provider.request(engine: engine, key: key, text: text, prompt: prompt, segments: segments)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw EditError.status(code) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 512_000 else { throw EditError.large }
            data.append(byte)
        }
        let output = try Provider.parse(data, kind: engine.kind)
        return try segments?.assemble(output) ?? output
    }
}

extension EditingPlan {
    func process(_ source: String, allowed: Bool, persian: Bool) async throws -> String {
        try await execute(
            source: source, canConnect: allowed, persian: persian,
            onDevice: EditorService.apple,
            remote: { engine, text, prompt in
                try await EditorService.remote(
                    engine, text, prompt, segmented: action.preserveContent && !target.isEmpty)
            })
    }
}
