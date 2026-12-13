import Foundation

/// Where the Boardlight server is and who is signed in to it.
public struct ServerAccess: Sendable, Equatable {
    public var url: URL
    public var session: String

    public init(url: URL, session: String) {
        self.url = url
        self.session = session
    }

    /// A JSON request to the server, signed in.
    public func request(_ path: String, method: String = "POST") -> URLRequest {
        var request = URLRequest(url: url.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        return request
    }
}

/// What the server says when it won't do something.
public struct ServerError: LocalizedError, Equatable {
    public var status: Int
    public var code: String
    public var message: String
    /// The Macs already signed in, when there are too many.
    public var devices: [SignedInMac]

    public init(status: Int, code: String = "", message: String? = nil, devices: [SignedInMac] = []) {
        self.status = status
        self.code = code
        self.message = message ?? "The Boardlight server answered with an error (\(status))."
        self.devices = devices
    }

    /// Reads {"detail": {"code": …, "message": …}}, or a plain answer.
    public init(status: Int, body: Data) {
        struct Body: Decodable {
            struct Detail: Decodable {
                var code: String
                var message: String
                var devices: [SignedInMac]?
            }
            var detail: Detail
        }
        if let detail = try? JSONDecoder().decode(Body.self, from: body).detail {
            self.init(status: status, code: detail.code, message: detail.message, devices: detail.devices ?? [])
        } else {
            self.init(status: status)
        }
    }

    public var errorDescription: String? { message }
}

public struct SignedInMac: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}
