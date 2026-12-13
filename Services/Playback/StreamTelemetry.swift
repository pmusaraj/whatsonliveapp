import AVFoundation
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
    let hasVideoTrack: Bool

    init(
        width: Int,
        height: Int,
        fps: Double,
        videoCodec: String?,
        audioCodec: String?,
        videoBitrateKbps: Int?,
        engineName: String,
        hasVideoTrack: Bool = false
    ) {
        self.width = width
        self.height = height
        self.fps = fps
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.videoBitrateKbps = videoBitrateKbps
        self.engineName = engineName
        self.hasVideoTrack = hasVideoTrack
    }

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

    var isAudioOnlyStream: Bool {
        !hasVideoTrack && width <= 0 && height <= 0 && videoCodec == nil && audioCodec != nil
    }

    var summaryPillText: String {
        let parts = [resolutionLabel, fpsLabel, videoCodec].compactMap { $0 }
        if !parts.isEmpty {
            return parts.joined(separator: " • ")
        }
        let audioParts = [audioCodec, engineName].compactMap { $0 }
        return audioParts.joined(separator: " • ")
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

    static func audioCodecName(from fourCC: FourCharCode) -> String? {
        switch fourCC {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2:
            return "AAC"
        case kAudioFormatMPEGLayer3:
            return "MP3"
        case kAudioFormatMPEGLayer2:
            return "MP2"
        case kAudioFormatMPEGLayer1:
            return "MP1"
        case kAudioFormatAC3:
            return "AC-3"
        case kAudioFormatEnhancedAC3:
            return "E-AC-3"
        case kAudioFormatOpus:
            return "Opus"
        case kAudioFormatFLAC:
            return "FLAC"
        case kAudioFormatAppleLossless:
            return "ALAC"
        case kAudioFormatLinearPCM:
            return "PCM"
        default:
            let bytes: [UInt8] = [
                UInt8((fourCC >> 24) & 0xff),
                UInt8((fourCC >> 16) & 0xff),
                UInt8((fourCC >> 8) & 0xff),
                UInt8(fourCC & 0xff)
            ]
            let raw = String(bytes: bytes, encoding: .ascii)?
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
            guard let raw, !raw.isEmpty else { return nil }
            switch raw.lowercased() {
            case "mp4a", "aac":
                return "AAC"
            case "mp3":
                return "MP3"
            case "opus":
                return "Opus"
            case "ac-3", "ac3":
                return "AC-3"
            case "ec-3", "eac3":
                return "E-AC-3"
            case "flac":
                return "FLAC"
            case "alac":
                return "ALAC"
            default:
                return raw.uppercased()
            }
        }
    }
}
