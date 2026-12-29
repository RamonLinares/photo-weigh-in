import AVFoundation
import CoreImage
import SwiftUI

enum LogLUT {
    // Apple Log Profile white paper, inverse transfer function.
    static func decode(_ p: Double) -> Double {
        let toe = 0.05641088
        if p < 47.28711236 * pow(0.01 + toe, 2) {
            return sqrt(max(0, p) / 47.28711236) - toe
        }
        return exp2((p - 0.69336945) / 0.08550479) - 0.00964052
    }

    static func encode(_ linear: Double) -> Float {
        let x = min(1, max(0, linear))
        return Float(x < 0.018 ? 4.5*x : 1.099*pow(x, 0.45) - 0.099)
    }

    static let dimension = 65
    static let cube: Data = {
        let levels = (0..<dimension).map { decode(Double($0) / Double(dimension-1)) }
        var values = [Float]()
        values.reserveCapacity(dimension*dimension*dimension*4)
        // Linear BT.2020 to BT.709, D65. CIColorCube expects red to vary fastest.
        for b in levels {
            for g in levels {
                for r in levels {
                    values.append(encode(1.660491*r - 0.587641*g - 0.072850*b))
                    values.append(encode(-0.124550*r + 1.132900*g - 0.008350*b))
                    values.append(encode(-0.018151*r - 0.100579*g + 1.118730*b))
                    values.append(1)
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }()

    // The cube works on code values. Avoid an additional implicit linearization.
    static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
    static func filter(_ input: CIImage) -> CIImage {
        input.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": dimension, "inputCubeData": cube])
    }

    static func composition(_ asset: AVAsset) async throws -> AVVideoComposition {
        let filtered = try await AVVideoComposition(applyingFiltersTo: asset) { frame in
            AVCIImageFilteringResult(resultImage: filter(frame.sourceImage), ciContext: context)
        }
        guard let output = filtered.mutableCopy() as? AVMutableVideoComposition else { return filtered }
        output.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        output.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        output.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return output
    }

    static func poster(_ image: CGImage) -> CGImage? {
        let source = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        return context.createCGImage(filter(source), from: source.extent, format: .RGBA8,
                                     colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
    }
}

struct LogButton: View {
    @ObservedObject var playback: Playback
    let id: String
    var body: some View {
        let active = playback.graded.contains(id)
        Button { playback.toggleLUT(id) } label: {
            Label(playback.automatic(id) ? "Auto · Apple Log → Rec. 709" : "Apple Log → Rec. 709", systemImage: active ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                .foregroundStyle(active ? Color.accentColor : Color.primary)
        }
        .fixedSize()
        .help(active ? "Show original video" : "Preview standard Apple Log as Rec. 709")
        .accessibilityValue(active ? "On" : "Off")
        .alert("Couldn’t apply the LUT", isPresented: Binding(get: { playback.lutFailure == id },
            set: { if !$0 { playback.lutFailure = nil } })) {
            Button("OK") { playback.lutFailure = nil }
        }
    }
}
