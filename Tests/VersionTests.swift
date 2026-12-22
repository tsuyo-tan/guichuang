import Foundation

@main
struct VersionTests {
    private static func response(_ request: URLRequest, _ names: [String],
                                 status: Int = 200, next: Bool = false) throws -> (Data, URLResponse) {
        let headers = next ? ["Link": "<https://example.invalid/>; rel=\"next\""] : [:]
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                   headerFields: headers)!
        return (try JSONEncoder().encode(names.map { ["name": $0] }), http)
    }

    private static func expectError(_ run: () async throws -> String?) async {
        do {
            _ = try await run()
            preconditionFailure("Expected a version check error")
        } catch {}
    }

    static func main() async throws {
        var pages = 0
        let newer = try await VersionCheck.latest(after: "1.9.9") { request in
            pages += 1
            precondition(request.url?.absoluteString ==
                "https://api.github.com/repos/tsuyo-tan/guichuang/tags?per_page=100&page=\(pages)")
            if pages == 1 { return try response(request, ["v1.10.0", "v1.0.2"], next: true) }
            return try response(request, ["v1.10.10", "v1.10.2", "v2.0.0-rc.1"])
        }
        precondition(newer == "v1.10.10" && pages == 2)

        pages = 0
        let nextMajor = try await VersionCheck.latest(after: "1.99.99") { request in
            pages += 1
            return try response(request, pages == 1 ? Array(repeating: "preview", count: 100) : ["v2.0.0"])
        }
        precondition(nextMajor == "v2.0.0" && pages == 2)

        let same = try await VersionCheck.latest(after: "v1.10.10") { request in
            try response(request, ["v1.10.10", "v1.9.99", "2.0.0", "v2.00.0", "v2.1", "v+2.0.0",
                                   "v2.1.0+ci", "v2..1.0", "v2.0.0/other", "v2.0.0\n",
                                   "v18446744073709551616.0.0", "v２.0.0"])
        }
        precondition(same == nil)

        await expectError {
            try await VersionCheck.latest(after: "invalid") { _ in preconditionFailure("Unexpected request") }
        }
        await expectError {
            try await VersionCheck.latest(after: "1.0.0") { try response($0, [], status: 403) }
        }
        await expectError {
            try await VersionCheck.latest(after: "1.0.0") {
                (Data("{}".utf8), try response($0, []).1)
            }
        }
        await expectError {
            try await VersionCheck.latest(after: "1.0.0") { try response($0, ["v2.0.0"], next: true) }
        }
        print("VersionTests passed (offline)")
    }
}
