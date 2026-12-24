import SwiftUI
import XCTest
import PlayerEngine
@testable import MyPlayerGO

/// The servers of ios/testlab on this Mac. Tests that need them are skipped
/// when they don't run.
enum Lab {
    static let user = "test", password = "test123"

    static func server(_ proto: String) -> API.MountServer {
        var s = API.MountServer()
        s.id = "lab-\(proto.lowercased())"
        s.name = "Lab \(proto)"
        s.protocol = proto
        s.host = "127.0.0.1"
        s.username = user
        s.password = password
        switch proto {
        case "SMB": s.port = 18445; s.path = "/media"
        case "WebDAV": s.port = 18080; s.path = "/dav"; s.scheme = "http"
        case "NFS": s.port = 12049; s.mountPort = 12049; s.path = "/media"
        case "SFTP": s.port = 12022; s.path = "/media"
        case "FTP": s.port = 12021; s.path = "/"; s.scheme = "ftp"
        case "Jellyfin": s.port = 18096; s.scheme = "http"
        default: break
        }
        return s
    }

    static func control(_ query: String) async {
        _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18700/fail?" + query)!)
    }

    static func requireRunning() async throws {
        let r = URLRequest(url: URL(string: "http://127.0.0.1:18700/status")!, timeoutInterval: 3)
        do { _ = try await URLSession.shared.data(for: r) } catch { throw XCTSkip("the test lab doesn't run (ios/testlab/lab.sh start)") }
    }

    /// The file called `name`, looked for below `folder`.
    static func find(_ name: String, in folder: String, on server: API.MountServer) async throws -> API.MediaItem {
        var path = "/"
        for part in folder.split(separator: "/") {
            let l = try await Backend.shared.listDirectory(server.id, path: path)
            let e = try XCTUnwrap(l.entries.first { $0.name == part }, "no \(part) in \(path): \(l.entries.map(\.name))")
            path = e.path
        }
        let l = try await Backend.shared.listDirectory(server.id, path: path)
        let e = try XCTUnwrap(l.entries.first { $0.name == name }, "no \(name) in \(l.entries.map(\.name))")
        return try XCTUnwrap(e.media, "\(name) has no item")
    }
}

@MainActor
func until(_ what: String, _ seconds: Double = 15, file: StaticString = #filePath, line: UInt = #line, _ done: () -> Bool) async throws {
    let end = Date.now.addingTimeInterval(seconds)
    while !done() {
        if Date.now > end { XCTFail("waited \(Int(seconds)) s for: \(what)", file: file, line: line); throw CancellationError() }
        try await Task.sleep(for: .milliseconds(50))
    }
}

/// Puts a view on the screen of the app under test.
@MainActor
func show(_ view: some View) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    scene?.windows.first?.rootViewController = UIHostingController(rootView: view)
}

