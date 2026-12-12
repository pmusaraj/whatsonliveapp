import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

enum QRCodeImageGenerator {
    static func makeCGImage(from string: String) -> CGImage? {
        guard !string.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let context = CIContext()
        return context.createCGImage(outputImage, from: outputImage.extent)
    }
}
