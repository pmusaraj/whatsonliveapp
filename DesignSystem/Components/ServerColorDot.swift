import SwiftUI

struct ServerColorDot: View {
    let token: ServerColorToken
    let serverName: String

    var body: some View {
        Circle()
            .fill(token.color)
            .frame(width: 8, height: 8)
            .accessibilityLabel("Server \(serverName)")
    }
}
