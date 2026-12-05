import Foundation
import os

/// Intercepte, dans une session réseau, les requêtes adressées au serveur de démo et les fait
/// servir par `DemoServer` : rien ne part sur le réseau. Les autres requêtes passent sans le voir.
///
/// La musique d'un morceau se calcule au fil de l'envoi, par morceaux, hors du fil de la session ;
/// une requête annulée (saut, morceau quitté) arrête le calcul.
nonisolated final class DemoURLProtocol: URLProtocol, @unchecked Sendable {
    private let stopped = OSAllocatedUnfairLock(initialState: false)

    override class func canInit(with request: URLRequest) -> Bool { DemoServer.serves(request.url) }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let demoRequest = DemoRequest(
            method: request.httpMethod ?? "GET", url: url, body: Self.body(of: request),
            range: request.value(forHTTPHeaderField: "Range")
        )
        let reply = DemoServer.shared.reply(to: demoRequest)
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        switch reply.body {
        case .data(let data):
            if !data.isEmpty { client?.urlProtocol(self, didLoad: data) }
            client?.urlProtocolDidFinishLoading(self)
        case .song(let song, let from, let until):
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                song.write(from: from, until: until) { chunk in
                    guard !stopped.withLock({ $0 }) else { return false }
                    client?.urlProtocol(self, didLoad: chunk)
                    return true
                }
                if !stopped.withLock({ $0 }) { client?.urlProtocolDidFinishLoading(self) }
            }
        }
    }

    override func stopLoading() {
        stopped.withLock { $0 = true }
    }

    /// Le corps de la requête : URLSession le transmet en flux, jamais en `httpBody`.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}

nonisolated extension URLSessionConfiguration {
    /// Fait servir les requêtes du serveur de démo par l'app elle-même (`DemoURLProtocol`).
    func addDemoServer() {
        protocolClasses = [DemoURLProtocol.self] + (protocolClasses ?? [])
    }
}
