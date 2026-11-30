import Foundation

struct XtreamAuthResponse: Decodable, Sendable {
    struct UserInfo: Decodable, Sendable {
        let username: FlexibleString?
        let status: FlexibleString?
        let auth: FlexibleInt?
        let expDate: FlexibleString?
        let activeCons: FlexibleInt?
        let maxConnections: FlexibleInt?
        let allowedOutputFormats: [String]?

        enum CodingKeys: String, CodingKey {
            case username
            case status
            case auth
            case expDate = "exp_date"
            case activeCons = "active_cons"
            case maxConnections = "max_connections"
            case allowedOutputFormats = "allowed_output_formats"
        }
    }

    struct ServerInfo: Decodable, Sendable {
        let timezone: String?
        let timeNow: String?

        enum CodingKeys: String, CodingKey {
            case timezone
            case timeNow = "time_now"
        }
    }

    let userInfo: UserInfo?
    let serverInfo: ServerInfo?

    enum CodingKeys: String, CodingKey {
        case userInfo = "user_info"
        case serverInfo = "server_info"
    }
}
