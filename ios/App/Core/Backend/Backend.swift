import Foundation
import Synchronization

/// The services of the desktop app (Go), in this process.
///
/// Their methods are in `API.generated.swift`:
/// `let listing = try await Backend.shared.listDirectory(server.id, path: "/")`.
/// Events arrive with `for await e in Backend.shared.events(API.Events.downloads)`.
nonisolated final class Backend: Sendable {
    static let shared = Backend()

    struct Failure: LocalizedError, Hashable {
        let message: String
        var errorDescription: String? { message }
    }

    private struct State {
        var next: Int64 = 0
        var waiting: [Int64: CheckedContinuation<Data, Error>] = [:]
        var listeners: [String: [UUID: @Sendable (Data) -> Void]] = [:]
    }

    private let state = Mutex(State())

    struct Config: Encodable {
        var dataDir, cacheDir, downloadDir, container, language, device, timeZone: String
        var light: Bool
        var proxy = ""
        var memoryLimitMb = 0
        var diskCacheMb = 0
    }

    /// Starts the services. Blocks until the data is open.
    func start(_ config: Config) throws {
        let json = String(decoding: try JSONEncoder().encode(config), as: UTF8.self)
        let failed = json.withCString { MPGStart(UnsafeMutablePointer(mutating: $0), backendCallback) }
        if let failed {
            defer { MPGFree(failed) }
            throw Failure(message: String(cString: failed))
        }
    }

    // MARK: Calls

    func call<T: Decodable>(_ method: String, _ args: [any Encodable & Sendable]) async throws -> T {
        let data = try await raw(method, args)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func run(_ method: String, _ args: [any Encodable & Sendable]) async throws {
        _ = try await raw(method, args)
    }

    private func raw(_ method: String, _ args: [any Encodable & Sendable]) async throws -> Data {
        let encoder = JSONEncoder()
        var json = "["
        for (i, a) in args.enumerated() {
            if i > 0 { json += "," }
            json += String(decoding: try encoder.encode(AnyEncodable(value: a)), as: UTF8.self)
        }
        json += "]"
        return try await withCheckedThrowingContinuation { continuation in
            let id = state.withLock { s in
                s.next += 1
                s.waiting[s.next] = continuation
                return s.next
            }
            method.withCString { m in
                json.withCString { a in
                    MPGCall(id, UnsafeMutablePointer(mutating: m), UnsafeMutablePointer(mutating: a))
                }
            }
        }
    }

    private struct AnyEncodable: Encodable {
        let value: any Encodable
        func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
    }

    // MARK: Events

    /// The payloads of `event` from now on, newest kept when nobody is quick
    /// enough.
    func events<T>(_ event: BackendEvent<T>) -> AsyncStream<T> {
        AsyncStream(bufferingPolicy: .bufferingNewest(64)) { continuation in
            let id = UUID()
            state.withLock { s in
                s.listeners[event.name, default: [:]][id] = { data in
                    if let v = try? JSONDecoder().decode(T.self, from: data) { continuation.yield(v) }
                }
            }
            continuation.onTermination = { [weak self] _ in
                self?.state.withLock { s in _ = s.listeners[event.name]?.removeValue(forKey: id) }
            }
        }
    }

    fileprivate func receive(id: Int64, kind: Int32, name: String, data: Data) {
        switch kind {
        case 2:
            let all = state.withLock { s in Array((s.listeners[name] ?? [:]).values) }
            for f in all { f(data) }
        default:
            guard let c = state.withLock({ s in s.waiting.removeValue(forKey: id) }) else { return }
            if kind == 0 {
                c.resume(returning: data)
            } else {
                c.resume(throwing: Failure(message: String(decoding: data, as: UTF8.self)))
            }
        }
    }
}

nonisolated struct BackendEvent<Payload: Decodable & Sendable>: Sendable {
    let name: String
    init(_ name: String) { self.name = name }
}

private nonisolated func backendCallback(id: Int64, kind: Int32, name: UnsafePointer<CChar>?, data: UnsafeRawPointer?, count: Int64) {
    let bytes = data.map { Data(bytes: $0, count: Int(count)) } ?? Data()
    Backend.shared.receive(id: id, kind: kind, name: name.map { String(cString: $0) } ?? "", data: bytes)
}
