import CoreMedia
import Testing
@testable import WhatsOnLive

@Suite("StreamTelemetry")
struct StreamTelemetryTests {
    @Test("Formats resolution tiers, standard FPS rates, and codec names")
    func formatsResolutionFPSAndCodecs() {
        let uhd = StreamTelemetry(
            width: 3840,
            height: 2160,
            fps: 50.0,
            videoCodec: StreamTelemetry.codecName(from: kCMVideoCodecType_HEVC),
            audioCodec: nil,
            videoBitrateKbps: 18000,
            engineName: "VLC"
        )
        #expect(uhd.resolutionLabel == "4K")
        #expect(uhd.fpsLabel == "50fps")
        #expect(uhd.videoCodec == "HEVC")
        #expect(uhd.summaryPillText == "4K • 50fps • HEVC")

        let hd60 = StreamTelemetry(
            width: 1920,
            height: 1080,
            fps: 59.94,
            videoCodec: StreamTelemetry.codecName(from: kCMVideoCodecType_H264),
            audioCodec: nil,
            videoBitrateKbps: 8000,
            engineName: "AVPlayer"
        )
        #expect(hd60.resolutionLabel == "1080p")
        #expect(hd60.fpsLabel == "60fps")
        #expect(hd60.summaryPillText == "1080p • 60fps • H.264")
    }

    @Test("Falls back cleanly to engine name when metadata is unavailable")
    func fallsBackToEngineName() {
        let empty = StreamTelemetry(
            width: 0,
            height: 0,
            fps: 0,
            videoCodec: nil,
            audioCodec: nil,
            videoBitrateKbps: nil,
            engineName: "VLC"
        )
        #expect(empty.resolutionLabel == nil)
        #expect(empty.fpsLabel == nil)
        #expect(!empty.isAudioOnlyStream)
        #expect(empty.summaryPillText == "VLC")
    }

    @Test("Identifies audio-only telemetry and formats audio codec names")
    func formatsAudioOnlyTelemetryAndCodecs() {
        let aacAudio = StreamTelemetry(
            width: 0,
            height: 0,
            fps: 0,
            videoCodec: nil,
            audioCodec: StreamTelemetry.audioCodecName(from: kAudioFormatMPEG4AAC),
            videoBitrateKbps: nil,
            engineName: "AVPlayer"
        )
        #expect(aacAudio.audioCodec == "AAC")
        #expect(aacAudio.isAudioOnlyStream)
        #expect(aacAudio.summaryPillText == "AAC • AVPlayer")

        #expect(StreamTelemetry.audioCodecName(from: kAudioFormatMPEGLayer3) == "MP3")
        #expect(StreamTelemetry.audioCodecName(from: kAudioFormatOpus) == "Opus")

        let videoWithPendingDimensions = StreamTelemetry(
            width: 0,
            height: 0,
            fps: 0,
            videoCodec: nil,
            audioCodec: "AC-3",
            videoBitrateKbps: nil,
            engineName: "AVPlayer",
            hasVideoTrack: true
        )
        #expect(!videoWithPendingDimensions.isAudioOnlyStream)
    }

    @Test("Buckets logo pixel sizes into 120px or 240px and supports mediaServicesWereReset")
    func logoPixelBucketingAndMediaServicesResetEvent() {
        #expect(ChannelLogoCache.bucketedPixelSize(forPoints: 24, scale: 3) == 120)
        #expect(ChannelLogoCache.bucketedPixelSize(forPoints: 36, scale: 3) == 120)
        #expect(ChannelLogoCache.bucketedPixelSize(forPoints: 48, scale: 3) == 240)
        #expect(ChannelLogoCache.bucketedPixelSize(forPoints: 40, scale: 1) == 120)

        let event: AudioSessionEvent = .mediaServicesWereReset
        #expect(event == .mediaServicesWereReset)
    }
}
