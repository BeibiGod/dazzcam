import UIKit

/// Un trazo del lapiz. Los puntos van de 0 a 1 sobre la foto final, asi el
/// dibujo cae igual sin importar el tamano con el que se guarde.
struct Trazo: Identifiable {
    let id = UUID()
    var puntos: [CGPoint]
    var color: Int
    var grosor: Int
}

/// Lo que el usuario raya encima de la foto, sobre la imagen o el marco.
struct Dibujo {
    var trazos: [Trazo] = []
    /// Trazo que se esta dibujando ahora mismo (para verlo en vivo).
    var enCurso: Trazo?

    /// Colores del lapiz: blanco, negro, rojo, amarillo, celeste, rosa.
    static let colores: [UIColor] = [
        .white,
        .black,
        UIColor(red: 1.00, green: 0.23, blue: 0.19, alpha: 1),
        UIColor(red: 1.00, green: 0.84, blue: 0.04, alpha: 1),
        UIColor(red: 0.20, green: 0.68, blue: 0.90, alpha: 1),
        UIColor(red: 1.00, green: 0.18, blue: 0.33, alpha: 1)
    ]

    /// Fino, mediano y ancho, en proporcion al lado corto de la foto.
    static let grosores: [CGFloat] = [0.005, 0.012, 0.024]

    var vacio: Bool { trazos.isEmpty && enCurso == nil }

    /// Borra el trazo que se esta dibujando (p. ej. al empezar un pellizco).
    mutating func cancelar() {
        enCurso = nil
    }

    // MARK: - Dibujar en vivo

    mutating func empezar(_ punto: CGPoint, color: Int, grosor: Int) {
        enCurso = Trazo(puntos: [punto], color: color, grosor: grosor)
    }

    mutating func seguir(_ punto: CGPoint) {
        enCurso?.puntos.append(punto)
    }

    mutating func terminar() {
        if let trazo = enCurso, !trazo.puntos.isEmpty {
            trazos.append(trazo)
        }
        enCurso = nil
    }

    mutating func deshacer() {
        if enCurso != nil {
            enCurso = nil
        } else {
            _ = trazos.popLast()
        }
    }

    // MARK: - Quemar en la foto

    func aplicar(a imagen: UIImage) -> UIImage {
        guard !trazos.isEmpty, imagen.size.width > 1, imagen.size.height > 1 else {
            return imagen
        }

        let formato = UIGraphicsImageRendererFormat.default()
        formato.scale = imagen.scale
        formato.opaque = false

        return UIGraphicsImageRenderer(size: imagen.size, format: formato).image { _ in
            imagen.draw(in: CGRect(origin: .zero, size: imagen.size))

            let lado = min(imagen.size.width, imagen.size.height)
            for trazo in trazos {
                guard let primera = trazo.puntos.first else { continue }

                let camino = UIBezierPath()
                camino.lineWidth = Self.grosores[min(trazo.grosor, Self.grosores.count - 1)] * lado
                camino.lineCapStyle = .round
                camino.lineJoinStyle = .round

                let inicio = Self.punto(primera, en: imagen.size)
                camino.move(to: inicio)
                for punto in trazo.puntos.dropFirst() {
                    camino.addLine(to: Self.punto(punto, en: imagen.size))
                }
                // Un toque sin arrastre tambien deja punto.
                if trazo.puntos.count == 1 {
                    camino.addLine(to: CGPoint(x: inicio.x + 0.1, y: inicio.y))
                }

                Self.colores[min(trazo.color, Self.colores.count - 1)].setStroke()
                camino.stroke()
            }
        }
    }

    private static func punto(_ punto: CGPoint, en tamano: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(punto.x, 0), 1) * tamano.width,
            y: min(max(punto.y, 0), 1) * tamano.height
        )
    }
}
