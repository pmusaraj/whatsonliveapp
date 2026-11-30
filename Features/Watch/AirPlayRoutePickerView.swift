import AVKit
import SwiftUI

struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(Theme.accentBlue)
        #if !os(tvOS)
        picker.prioritizesVideoDevices = true
        #endif
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
