import SwiftUI

@main struct ShadersApp: App {
    var body: some Scene { WindowGroup { ShaderRows() } }
}

/// Four 40pt rows, one for each way a view uses a shader.
struct ShaderRows: View {
    private let red = Color(red: 1, green: 0, blue: 0), blue = Color(red: 0, green: 0, blue: 1)

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(red).colorEffect(ShaderLibrary.swapped())
            HStack(spacing: 0) { red.frame(width: 20); Color.white }
                .distortionEffect(ShaderLibrary.pushed(.float(20)), maxSampleOffset: CGSize(width: 20, height: 0))
            HStack(spacing: 0) { red; Color.white }
                .layerEffect(ShaderLibrary.mirrored(.float2(80, 40)), maxSampleOffset: CGSize(width: 80, height: 0))
            Rectangle().fill(ShaderLibrary.striped(.float(20), .color(red), .color(blue)))
        }
        .frame(width: 80, height: 160)
    }
}

#Preview { ShaderRows() }
