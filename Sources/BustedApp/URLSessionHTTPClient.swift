import Foundation
import BustedCore

/// Production HTTPClient over URLSession with multipart upload for sendPhoto.
struct URLSessionHTTPClient: HTTPClient {
    func get(_ url: String) async throws -> HTTPResponse {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        let (data, resp) = try await URLSession.shared.data(from: u)
        return HTTPResponse(status: (resp as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }

    func postMultipartJPEG(_ url: String, fields: [String: String],
                           jpeg: Data) async throws -> HTTPResponse {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)",
                     forHTTPHeaderField: "Content-Type")
        var body = Data()
        func append(_ s: String) { body.append(Data(s.utf8)) }
        for (k, v) in fields {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"photo\"; filename=\"shame.jpg\"\r\n")
        append("Content-Type: image/jpeg\r\n\r\n")
        body.append(jpeg)
        append("\r\n--\(boundary)--\r\n")
        let (data, resp) = try await URLSession.shared.upload(for: req, from: body)
        return HTTPResponse(status: (resp as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }
}
