import CoreMedia
import Foundation

struct StreamTelemetry: Equatable, Sendable {
    let width: Int
    let height: Int
    let fps: Double
    let videoCodec: String?
    let audioCodec: String?
    let videoBitrateKbps: Int?
    let engineName: String

    var resolutionLabel: String? {
        if height >= 2000 || width >= 3600 {
            return "4K"
        }
        if height >= 1000 || width >= 1800 {
            return "1080p"
        }
        if height >= 680 || width >= 1200 {
            return "720p"
        }
        if height > 0 {
            return "\(height)p"
        }
        return nil
    }

    var fpsLabel: String? {
        guard fps > 1 else { return nil }
        switch fps {
        case 58.5 ... 61.5:
            return "60fps"
        case 48.5 ... 51.5:
            return "50fps"
        case 28.5 ... 31.5:
            return "30fps"
        case 23.0 ... 25.5:
            return "25fps"
        default:
            return "\(Int(fps.rounded()))fps"
        }
    }

    var summaryPillText: String {
        let parts = [resolutionLabel, fpsLabel, videoCodec].compactMap { $0 }
        if parts.isEmpty {
            return engineName
        }
        return parts.joined(separator: " • ")
    }

    static func codecName(from fourCC: FourCharCode) -> String? {
        switch fourCC {
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha:
            return "HEVC"
        case kCMVideoCodecType_H264:
            return "H.264"
        case kCMVideoCodecType_AV1:
            return "AV1"
        case kCMVideoCodecType_MPEG2Video:
            return "MPEG-2"
        case kCMVideoCodecType_VP9:
            return "VP9"
        default:
            let bytes: [UInt8] = [
                UInt8((fourCC >> 24) & 0xff),
                UInt8((fourCC >> 16) & 0xff),
                UInt8((fourCC >> 8) & 0xff),
                UInt8(fourCC & 0xff)
            ]
            let raw = String(bytes: bytes, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let raw, !raw.isEmpty else { return nil }
            switch raw.lowercased() {
            case "hvc1", "hev1":
                return "HEVC"
            case "avc1", "avc3":
                return "H.264"
            case "av01":
                return "AV1"
            default:
                return raw.uppercased()
            }
        }
    }
}
