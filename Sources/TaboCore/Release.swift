import Foundation

/// What GitHub says about the newest release.
public struct Release: Equatable, Sendable {
    public let version: String, build: String?, download: URL

    /// Nil if the answer isn't a release of this app, or has no installer.
    public init?(json: Data, repository: String, file: String) {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String, browser_download_url: String }
            let tag_name: String, body: String?, assets: [Asset]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: json),
              answer.tag_name.range(of: #"^v\d{1,4}(\.\d{1,4}){1,2}$"#, options: .regularExpression) != nil,
              let link = answer.assets.first(where: { $0.name == file })?.browser_download_url,
              link.lowercased().hasPrefix("https://github.com/\(repository)/releases/download/".lowercased()),
              let download = URL(string: link) else { return nil }
        version = String(answer.tag_name.dropFirst())
        // The release's text has a line such as "Build 17".
        build = answer.body?.range(of: #"\bBuild \d{1,9}\b"#, options: .regularExpression).map { String(answer.body![$0].dropFirst(6)) }
        self.download = download
    }

    /// The build decides, as a release may be published again under the same
    /// version. Without one, the version does.
    public func isNewer(thanVersion own: String, build ownBuild: String) -> Bool {
        if let build { return build.compare(ownBuild, options: .numeric) == .orderedDescending }
        return version.compare(own, options: .numeric) == .orderedDescending
    }
}
