import Foundation

/// A minimal HTTP/1.1 response parser and request builder for the public-address clients.
///
/// It reads one response from a connection the server closes: the status line, the
/// headers, and a body sized by `Content-Length`, sent in chunks, or running to the end.
struct HTTPResponse: Equatable {
    /// The status code, for example 200.
    let status: Int
    /// The headers, keyed by lower-case name.
    let headers: [String: String]
    /// The body, already de-chunked.
    let body: Data

    private static let crlf = Data("\r\n".utf8)
    private static let headerEnd = Data("\r\n\r\n".utf8)
    /// The largest response head accepted.
    private static let maxHeadBytes = 16_384

    /// A GET for `path` on `host` that asks the server to close the connection afterwards.
    ///
    /// It carries nothing that identifies the Mac, the user or the app: no cookies, no
    /// User-Agent, no other headers beyond `Accept`.
    static func request(host: String, path: String) -> Data {
        // not a text: the request's own words.
        let lines = ["GET \(path) HTTP/1.1", "Host: \(host)", "Connection: close", "Accept: application/json"]
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Parses a complete response.
    static func parse(_ data: Data) throws(PublicAddressError) -> HTTPResponse {
        guard let split = data.range(of: headerEnd), split.lowerBound <= maxHeadBytes,
            let head = String(data: data[data.startIndex..<split.lowerBound], encoding: .isoLatin1)
        else { throw .malformedResponse }
        let lines = head.components(separatedBy: "\r\n")
        let status = try statusCode(lines[0])
        let headers = Self.headers(lines.dropFirst())
        let rest = Data(data[split.upperBound...])
        return HTTPResponse(status: status, headers: headers, body: try body(rest, headers: headers))
    }

    /// Throws unless the status is 200: ``PublicAddressError/rateLimited`` for 429.
    func requireOK() throws(PublicAddressError) {
        switch status {
        case 200: return
        case 429: throw .rateLimited
        default: throw .httpStatus(status)
        }
    }

    /// The code in a status line such as "HTTP/1.1 200 OK".
    private static func statusCode(_ line: String) throws(PublicAddressError) -> Int {
        let parts = line.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), parts[1].count == 3,
            let code = Int(parts[1]), (100...599).contains(code)
        else { throw .malformedResponse }
        return code
    }

    private static func headers(_ lines: ArraySlice<String>) -> [String: String] {
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return headers
    }

    private static func body(_ rest: Data, headers: [String: String]) throws(PublicAddressError) -> Data {
        if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
            return try dechunk(rest)
        }
        guard let lengthText = headers["content-length"] else { return rest }
        guard let length = Int(lengthText), length >= 0, rest.count >= length else { throw .malformedResponse }
        return rest.prefix(length)
    }

    /// Joins the chunks of a chunked body, ignoring chunk extensions and trailers.
    private static func dechunk(_ data: Data) throws(PublicAddressError) -> Data {
        var body = Data()
        var cursor = data.startIndex
        while true {
            guard let lineEnd = data.range(of: crlf, in: cursor..<data.endIndex),
                let line = String(data: data[cursor..<lineEnd.lowerBound], encoding: .ascii),
                let sizeText = line.split(separator: ";").first,
                let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16), size >= 0
            else { throw .malformedResponse }
            let start = lineEnd.upperBound
            if size == 0 { return body }
            guard data.distance(from: start, to: data.endIndex) >= size + crlf.count,
                body.count + size <= PublicAddressResponse.maxBodyBytes
            else { throw .malformedResponse }
            let end = data.index(start, offsetBy: size)
            body.append(data[start..<end])
            cursor = data.index(end, offsetBy: crlf.count)
        }
    }
}
