import SwiftUI

/// What a kind of server needs in the editor.
struct ServerKind: Identifiable, Hashable {
    var id: String
    var icon: IconName
    var mark: String? { isMedia ? "Servers/" + id : nil }
    var usesHTTP = false
    var isMedia = false
    var pathLabel = "sources.path"
    var pathPrompt = ""

    static let media = [
        ServerKind(id: "Jellyfin", icon: .clapperboard, usesHTTP: true, isMedia: true, pathLabel: "servers.protocols.jellyfinPathLabel", pathPrompt: "/jellyfin"),
        ServerKind(id: "Emby", icon: .tv, usesHTTP: true, isMedia: true, pathLabel: "servers.protocols.embyPathLabel", pathPrompt: "/emby"),
        ServerKind(id: "Plex", icon: .film, usesHTTP: true, isMedia: true, pathLabel: "servers.protocols.plexPathLabel"),
    ]
    static let files = [
        ServerKind(id: "SMB", icon: .server, pathLabel: "servers.protocols.smbPathLabel"),
        ServerKind(id: "WebDAV", icon: .cloud, usesHTTP: true, pathPrompt: "/dav"),
        ServerKind(id: "NFS", icon: .hardDrive, pathLabel: "servers.protocols.nfsPathLabel", pathPrompt: "/volume1/media"),
        ServerKind(id: "SFTP", icon: .terminal, pathLabel: "servers.protocols.folderLabel", pathPrompt: "/home/user/media"),
        ServerKind(id: "FTP", icon: .folder, pathLabel: "servers.protocols.folderLabel", pathPrompt: "/Movies"),
    ]
    static func of(_ id: String) -> ServerKind { (media + files).first { $0.id == id } ?? files[0] }

    func defaultPort(_ scheme: String) -> Int {
        switch id {
        case "SMB": 445
        case "NFS": 2049
        case "SFTP": 22
        case "FTP": scheme == "ftps" ? 990 : 21
        case "Jellyfin", "Emby": scheme == "https" ? (id == "Emby" ? 8920 : 443) : 8096
        case "Plex": 32400
        default: scheme == "https" ? 443 : 80
        }
    }

    /// The kind an address belongs to, as the desktop guesses it.
    static func detect(_ raw: String) -> String? {
        let a = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if a.isEmpty { return nil }
        if a.hasPrefix("smb://") || a.hasPrefix("\\\\") || a.hasPrefix("//") { return "SMB" }
        if a.hasPrefix("sftp://") { return "SFTP" }
        if a.hasPrefix("ftp://") || a.hasPrefix("ftps://") { return "FTP" }
        if a.hasPrefix("nfs://") || a.contains(/^[\w.-]+:\/\w/) { return "NFS" }
        guard a.contains(/^https?:\/\//) || a.contains(/:\d+/) else { return nil }
        if a.contains("dav") { return "WebDAV" }
        if a.contains("plex") || a.contains(/:32400\b/) { return "Plex" }
        if a.contains("jellyfin") { return "Jellyfin" }
        if a.contains("emby") || a.contains(/:(8096|8920)\b/) { return "Emby" }
        return "WebDAV"
    }

    func draft() -> API.MountServer {
        var s = API.MountServer()
        s.protocol = id
        s.scheme = usesHTTP ? "http" : id == "FTP" ? "ftp" : ""
        s.pinned = true
        return s
    }
}
