import Foundation

/// Called only by the Check for Updates button. No account or local version is sent.
enum VersionCheck {
    private struct Tag: Decodable { let name: String }

    static func latest(after current: String) async throws -> String? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        return try await latest(after: current) { try await session.data(for: $0) }
    }

    // Git tags need not be in version order. Only accept canonical vMAJOR.MINOR.PATCH.
    private static func version(_ number: Substring) -> (UInt, UInt, UInt)? {
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let a = UInt(parts[0]), let b = UInt(parts[1]),
              let c = UInt(parts[2]), "\(a).\(b).\(c)" == number else { return nil }
        return (a, b, c)
    }

    static func latest(after current: String,
                       load: (URLRequest) async throws -> (Data, URLResponse)) async throws -> String? {
        guard var best = version(current.dropFirst(current.hasPrefix("v") ? 1 : 0)) else {
            throw URLError(.cannotParseResponse)
        }
        var result: String?
        let endpoint = "https://api.github.com/repos/tsuyo-tan/guichuang/tags?per_page=100"
        // Bound a failed pagination loop. Build each URL locally, never follow a tag or Link URL.
        for page in 1...20 {
            try Task.checkCancellation()
            var request = URLRequest(url: URL(string: "\(endpoint)&page=\(page)")!)
            request.setValue("Guichuang", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await load(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host == "api.github.com" else { throw URLError(.badServerResponse) }
            let tags = try JSONDecoder().decode([Tag].self, from: data)
            for tag in tags where tag.name.hasPrefix("v") {
                if let candidate = version(tag.name.dropFirst()), candidate > best {
                    best = candidate
                    result = tag.name
                }
            }
            let next = http.value(forHTTPHeaderField: "Link")?.contains("rel=\"next\"")
            if !(next ?? (tags.count == 100)) { return result }
        }
        throw URLError(.badServerResponse)
    }
}
