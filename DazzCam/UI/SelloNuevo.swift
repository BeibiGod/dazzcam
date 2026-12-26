import SwiftUI

/// Sello rojo "NEW" para marcar los filtros que acaban de llegar.
struct SelloNuevo: View {
    var tamano: CGFloat = 8

    var body: some View {
        Text("NEW")
            .font(.system(size: tamano, weight: .heavy, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, tamano * 0.6)
            .padding(.vertical, tamano * 0.2)
            .background(Color.red, in: Capsule())
            .fixedSize()
    }
}
