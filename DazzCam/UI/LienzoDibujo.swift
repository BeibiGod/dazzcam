import SwiftUI

/// Capa transparente para rayar sobre la foto. Solo recibe toques cuando el
/// lapiz esta prendido; si no, deja pasar el zoom normal de la revision.
struct LienzoDibujo: View {
    @Binding var dibujo: Dibujo
    var color: Int
    var grosor: Int
    var activo: Bool
    /// Zoom de la foto: se puede pellizcar sin soltar el lapiz.
    @Binding var zoom: CGFloat
    var alSoltarZoom: () -> Void = {}

    @State private var zoomInicio: CGFloat?
    @State private var ignorarTrazo = false

    var body: some View {
        GeometryReader { geo in
            let lado = min(geo.size.width, geo.size.height)

            Canvas { contexto, _ in
                for trazo in dibujo.trazos + [dibujo.enCurso].compactMap({ $0 }) {
                    guard let primera = trazo.puntos.first else { continue }

                    var camino = Path()
                    camino.move(to: punto(primera, en: geo.size))
                    for p in trazo.puntos.dropFirst() {
                        camino.addLine(to: punto(p, en: geo.size))
                    }
                    if trazo.puntos.count == 1 {
                        camino.addLine(to: CGPoint(x: punto(primera, en: geo.size).x + 0.1,
                                                   y: punto(primera, en: geo.size).y))
                    }

                    let ancho = Dibujo.grosores[min(trazo.grosor, Dibujo.grosores.count - 1)] * lado
                    contexto.stroke(
                        camino,
                        with: .color(Color(uiColor: Dibujo.colores[min(trazo.color, Dibujo.colores.count - 1)])),
                        style: StrokeStyle(lineWidth: ancho, lineCap: .round, lineJoin: .round)
                    )
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { valor in
                        guard activo, !ignorarTrazo else { return }
                        let p = normalizar(valor.location, en: geo.size)
                        if dibujo.enCurso == nil {
                            dibujo.empezar(p, color: color, grosor: grosor)
                        } else {
                            dibujo.seguir(p)
                        }
                    }
                    .onEnded { _ in
                        guard activo else { return }
                        if ignorarTrazo {
                            ignorarTrazo = false
                        } else {
                            dibujo.terminar()
                        }
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { valor in
                        guard activo else { return }
                        if zoomInicio == nil {
                            zoomInicio = zoom
                            // Un pellizco no deja raya.
                            ignorarTrazo = true
                            dibujo.cancelar()
                        }
                        let base = zoomInicio ?? zoom
                        zoom = min(max(base * valor, 1), 5)
                    }
                    .onEnded { _ in
                        zoomInicio = nil
                        alSoltarZoom()
                    }
            )
            .allowsHitTesting(activo)
        }
    }

    private func punto(_ normalizado: CGPoint, en tamano: CGSize) -> CGPoint {
        CGPoint(x: normalizado.x * tamano.width, y: normalizado.y * tamano.height)
    }

    private func normalizar(_ punto: CGPoint, en tamano: CGSize) -> CGPoint {
        guard tamano.width > 0, tamano.height > 0 else { return .zero }
        return CGPoint(
            x: min(max(punto.x / tamano.width, 0), 1),
            y: min(max(punto.y / tamano.height, 0), 1)
        )
    }
}

/// Boton de lapiz que va arriba a la izquierda de la revision.
struct BotonLapiz: View {
    @Binding var activo: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) {
                activo.toggle()
            }
        } label: {
            Image(systemName: "pencil.tip.crop.circle")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(activo ? Color.black : Color.white)
                .frame(width: 34, height: 34)
                .background(
                    activo ? Color.white : Color.black.opacity(0.55),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
    }
}

/// Colores, grosores y deshacer mientras el lapiz esta prendido.
struct BarraDibujo: View {
    @Binding var color: Int
    @Binding var grosor: Int
    var puedeDeshacer: Bool
    var alDeshacer: () -> Void
    var alListo: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 6) {
                ForEach(Dibujo.colores.indices, id: \.self) { indice in
                    Button {
                        color = indice
                    } label: {
                        Circle()
                            .fill(Color(uiColor: Dibujo.colores[indice]))
                            .frame(width: 19, height: 19)
                            .overlay(
                                Circle().strokeBorder(
                                    color == indice ? Color.white : Color.white.opacity(0.25),
                                    lineWidth: color == indice ? 2 : 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                ForEach(Dibujo.grosores.indices, id: \.self) { indice in
                    Button {
                        grosor = indice
                    } label: {
                        Circle()
                            .fill(Color.white.opacity(grosor == indice ? 0.95 : 0.3))
                            .frame(width: CGFloat(5 + indice * 4), height: CGFloat(5 + indice * 4))
                            .frame(width: 20, height: 22)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                alDeshacer()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(puedeDeshacer ? 0.9 : 0.3))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .disabled(!puedeDeshacer)

            Button {
                alListo()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 26)
                    .background(Color.white, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }
}
