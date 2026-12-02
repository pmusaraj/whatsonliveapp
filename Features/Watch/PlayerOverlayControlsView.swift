import SwiftUI

struct PlayerOverlayControlsView: View {
    @Environment(PlayerStore.self) private var playerStore

    let isFullscreenSurface: Bool
    let channelCount: Int
    let isDrawerOpen: Bool
    let onToggleFullscreen: () -> Void
    let onToggleDrawer: () -> Void
    var onControlInteraction: () -> Void = {}

    private var controlDimension: Double {
        #if os(tvOS)
        64
        #else
        isFullscreenSurface ? 52 : 48
        #endif
    }

    private var controlIconSize: Double {
        #if os(tvOS)
        22
        #else
        isFullscreenSurface ? 20 : 18
        #endif
    }

    private var centerPlayDimension: Double {
        isFullscreenSurface ? 68 : 56
    }

    private var centerPlayIconSize: Double {
        isFullscreenSurface ? 30 : 24
    }

    private var buttonSpacing: Double {
        isFullscreenSurface ? 16 : 12
    }

    private var horizontalPadding: Double {
        isFullscreenSurface ? 20 : 12
    }

    private var verticalPadding: Double {
        isFullscreenSurface ? 14 : 10
    }

    private var showsCenterPlayPause: Bool {
        playerStore.playbackState == .playing || playerStore.playbackState == .paused
    }

    var body: some View {
        VStack {
            HStack(spacing: buttonSpacing) {
                if isFullscreenSurface {
                    overlayCircleButton("Exit Fullscreen", systemImage: "xmark", action: onToggleFullscreen)
                }

                Spacer()

                #if !os(tvOS)
                AirPlayRoutePickerView()
                    .frame(width: controlDimension, height: controlDimension)
                    .background {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(Color.black.opacity(0.35))
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
                    .contentShape(Circle())
                    .accessibilityLabel("AirPlay")

                if playerStore.isPiPSupported {
                    overlayCircleButton(
                        playerStore.isPiPActive ? "Exit Picture in Picture" : "Picture in Picture",
                        systemImage: playerStore.isPiPActive ? "pip.exit" : "pip.enter",
                        action: playerStore.togglePiP
                    )
                }
                #endif

                overlayCircleButton(
                    isFullscreenSurface ? "Exit Fullscreen" : "Enter Fullscreen",
                    systemImage: isFullscreenSurface ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    action: onToggleFullscreen
                )
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, verticalPadding)

            Spacer()

            #if !os(tvOS)
            if showsCenterPlayPause {
                overlayCircleButton(
                    playerStore.playbackState == .paused ? "Play" : "Pause",
                    systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill",
                    size: centerPlayDimension,
                    iconSize: centerPlayIconSize,
                    action: playerStore.togglePlayPause
                )
            }

            Spacer()
            #endif

            HStack(spacing: buttonSpacing) {
                #if os(tvOS)
                overlayCircleButton(
                    playerStore.playbackState == .paused ? "Play" : "Pause",
                    systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill",
                    action: playerStore.togglePlayPause
                )
                #else
                overlayCircleButton(
                    playerStore.isMuted ? "Unmute" : "Mute",
                    systemImage: playerStore.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    action: playerStore.toggleMute
                )
                #endif

                if playerStore.audioTracks.count > 1 {
                    Menu {
                        ForEach(playerStore.audioTracks) { track in
                            Button {
                                onControlInteraction()
                                playerStore.selectAudioTrack(id: track.id)
                            } label: {
                                if track.isSelected {
                                    Label(track.displayName, systemImage: "checkmark")
                                } else {
                                    Text(track.displayName)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "waveform")
                            .font(.system(size: controlIconSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: controlDimension, height: controlDimension)
                            .background {
                                Circle().fill(.ultraThinMaterial)
                                Circle().fill(Color.black.opacity(0.35))
                            }
                            .overlay {
                                Circle()
                                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                            }
                            .contentShape(Circle())
                    }
                    .contentShape(Circle())
                    .accessibilityLabel("Audio Track")
                }

                overlayCircleButton(
                    playerStore.isAspectFill ? "Fit Screen" : "Fill Screen",
                    systemImage: playerStore.isAspectFill ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward",
                    action: playerStore.toggleAspectFill
                )

                if playerStore.activeEngineType == .vlc {
                    overlayCircleButton(
                        "Deinterlace",
                        systemImage: "lines.measurement.horizontal",
                        foreground: playerStore.isDeinterlaceEnabled ? Theme.accentBlue : .white,
                        action: playerStore.toggleDeinterlace
                    )
                }

                Spacer()

                if isFullscreenSurface && channelCount > 1 {
                    overlayCircleButton(
                        "Channels",
                        systemImage: "list.bullet",
                        foreground: isDrawerOpen ? Theme.canvasBackground : .white,
                        isSolidWhite: isDrawerOpen,
                        action: onToggleDrawer
                    )
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, verticalPadding)
        }
        .background(
            LinearGradient(
                colors: [.black.opacity(0.55), .clear, .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(isFullscreenSurface ? .all : [])
            .allowsHitTesting(false)
        )
    }

    private func overlayCircleButton(
        _ title: String,
        systemImage: String,
        foreground: Color = .white,
        isSolidWhite: Bool = false,
        size: Double? = nil,
        iconSize: Double? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let dimension = size ?? controlDimension
        let symbolSize = iconSize ?? controlIconSize
        return Button {
            onControlInteraction()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: dimension, height: dimension)
                .background {
                    if isSolidWhite {
                        Circle().fill(Color.white)
                    } else {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(Color.black.opacity(0.35))
                    }
                }
                .overlay {
                    if !isSolidWhite {
                        Circle()
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
                }
                .contentShape(Circle())
        }
        .contentShape(Circle())
        .accessibilityLabel(title)
        #if os(tvOS)
        .buttonStyle(PlayerCircleFocusStyle())
        #else
        .buttonStyle(PlayerOverlayTouchButtonStyle())
        #endif
    }
}

#if !os(tvOS)
private struct PlayerOverlayTouchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1.0)
            .opacity(configuration.isPressed ? 0.80 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
#endif

#if os(tvOS)
private struct PlayerCircleFocusStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FocusCircleContainer(configuration: configuration)
    }

    private struct FocusCircleContainer: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            configuration.label
                .overlay {
                    Circle()
                        .strokeBorder(isFocused ? Color.white : .clear, lineWidth: 3)
                }
                .scaleEffect(configuration.isPressed ? 0.94 : (isFocused ? 1.14 : 1.0))
                .animation(.snappy(duration: 0.16), value: isFocused)
        }
    }
}
#endif
