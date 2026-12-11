import SwiftUI
import UIKit

/// Capa transparente para rayar sobre la foto. Solo recibe toques cuando el
/// lapiz esta prendido; si no, deja pasar el zoom normal de la revision.
/// Un dedo raya; dos dedos mueven y pellizcan sin dejar raya.
struct LienzoDibujo: View {
    @Binding var dibujo: Dibujo
    var color: Int
    var grosor: Int
    var activo: Bool
    @Binding var zoom: CGFloat
    @Binding var desplazamiento: CGSize
    /// Caja visible, para que la foto no se arrastre fuera de la pantalla.
    var caja: CGSize
    var alTerminar: () -> Void = {}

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
            .overlay(
                ToquesDibujo(
                    dibujo: $dibujo,
                    zoom: $zoom,
                    desplazamiento: $desplazamiento,
                    caja: caja,
                    color: color,
                    grosor: grosor,
                    activo: activo,
                    alTerminar: alTerminar
                )
            )
            .allowsHitTesting(activo)
        }
    }

    private func punto(_ normalizado: CGPoint, en tamano: CGSize) -> CGPoint {
        CGPoint(x: normalizado.x * tamano.width, y: normalizado.y * tamano.height)
    }
}

/// Toques del lapiz. Va con UIKit porque SwiftUI no distingue uno de dos
/// dedos: un dedo raya, dos dedos arrastran y pellizcan.
struct ToquesDibujo: UIViewRepresentable {
    @Binding var dibujo: Dibujo
    @Binding var zoom: CGFloat
    @Binding var desplazamiento: CGSize
    var caja: CGSize
    var color: Int
    var grosor: Int
    var activo: Bool
    var alTerminar: () -> Void

    func makeCoordinator() -> Coordinador {
        Coordinador(self)
    }

    func makeUIView(context: Context) -> UIView {
        let vista = UIView()
        vista.backgroundColor = .clear
        vista.isOpaque = false
        vista.isMultipleTouchEnabled = true
        context.coordinator.vista = vista

        let dedo = GestoUnDedo()
        dedo.delegate = context.coordinator
        dedo.alEmpezar = { [weak c = context.coordinator] p in c?.empezar(p) }
        dedo.alMover = { [weak c = context.coordinator] p in c?.mover(p) }
        dedo.alTerminar = { [weak c = context.coordinator] in c?.terminar() }
        dedo.alCancelar = { [weak c = context.coordinator] in c?.cancelar() }

        let arrastre = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinador.arrastrar(_:))
        )
        arrastre.minimumNumberOfTouches = 2
        arrastre.maximumNumberOfTouches = 2
        arrastre.delegate = context.coordinator

        let pinza = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinador.pellizcar(_:))
        )
        pinza.delegate = context.coordinator

        for gesto in [dedo, arrastre, pinza] as [UIGestureRecognizer] {
            vista.addGestureRecognizer(gesto)
        }

        return vista
    }

    func updateUIView(_ vista: UIView, context: Context) {
        context.coordinator.padre = self
        vista.isUserInteractionEnabled = activo
    }

    final class Coordinador: NSObject, UIGestureRecognizerDelegate {
        var padre: ToquesDibujo
        weak var vista: UIView?

        private var zoomBase: CGFloat = 1
        private var desplazamientoBase: CGSize = .zero
        private var origenArrastre: CGPoint?
        private var dibujando = false

        init(_ padre: ToquesDibujo) {
            self.padre = padre
        }

        // MARK: - Pincel

        func empezar(_ punto: CGPoint) {
            padre.dibujo.cancelar()
            padre.dibujo.empezar(normalizar(punto), color: padre.color, grosor: padre.grosor)
            dibujando = true
        }

        func mover(_ punto: CGPoint) {
            guard dibujando else { return }
            padre.dibujo.seguir(normalizar(punto))
        }

        func terminar() {
            guard dibujando else { return }
            padre.dibujo.terminar()
            dibujando = false
        }

        func cancelar() {
            guard dibujando else { return }
            padre.dibujo.cancelar()
            dibujando = false
        }

        // MARK: - Dos dedos

        @objc func arrastrar(_ gesto: UIPanGestureRecognizer) {
            if dibujando { cancelar() }

            switch gesto.state {
            case .began:
                desplazamientoBase = padre.desplazamiento
                origenArrastre = gesto.location(in: nil)
            case .changed:
                guard let origen = origenArrastre else { return }
                // La foto se mueve lo mismo que el dedo en pantalla.
                let ahora = gesto.location(in: nil)
                padre.desplazamiento = limitar(CGSize(
                    width: desplazamientoBase.width + ahora.x - origen.x,
                    height: desplazamientoBase.height + ahora.y - origen.y
                ))
            case .ended, .cancelled, .failed:
                origenArrastre = nil
                padre.alTerminar()
            default:
                break
            }
        }

        @objc func pellizcar(_ gesto: UIPinchGestureRecognizer) {
            if dibujando { cancelar() }

            switch gesto.state {
            case .began:
                zoomBase = padre.zoom
            case .changed:
                padre.zoom = min(max(zoomBase * gesto.scale, 1), 5)
                padre.desplazamiento = padre.zoom <= 1.01
                    ? .zero
                    : limitar(padre.desplazamiento)
            case .ended, .cancelled, .failed:
                padre.alTerminar()
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gesto: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otro: UIGestureRecognizer
        ) -> Bool {
            true
        }

        private func normalizar(_ punto: CGPoint) -> CGPoint {
            guard let tamano = vista?.bounds.size, tamano.width > 0, tamano.height > 0 else {
                return .zero
            }
            return CGPoint(
                x: min(max(punto.x / tamano.width, 0), 1),
                y: min(max(punto.y / tamano.height, 0), 1)
            )
        }

        private func limitar(_ d: CGSize) -> CGSize {
            let foto = vista?.bounds.size ?? .zero
            let caja = padre.caja.width > 0 ? padre.caja : foto
            let maxX = max((foto.width * padre.zoom - caja.width) / 2, 0)
            let maxY = max((foto.height * padre.zoom - caja.height) / 2, 0)
            return CGSize(
                width: min(max(d.width, -maxX), maxX),
                height: min(max(d.height, -maxY), maxY)
            )
        }
    }
}

/// Un dedo: empieza a rayar al instante. Si entra un segundo dedo se cancela
/// y deja que el arrastre y el pellizco hagan lo suyo.
final class GestoUnDedo: UIGestureRecognizer {
    var alEmpezar: ((CGPoint) -> Void)?
    var alMover: ((CGPoint) -> Void)?
    var alTerminar: (() -> Void)?
    var alCancelar: (() -> Void)?

    override func touchesBegan(_ toques: Set<UITouch>, with evento: UIEvent) {
        super.touchesBegan(toques, with: evento)

        if state == .began || state == .changed {
            if (evento.allTouches?.count ?? 1) > 1 {
                alCancelar?()
                state = .cancelled
            }
            return
        }

        guard state == .possible else { return }
        guard (evento.allTouches?.count ?? 1) == 1 else {
            state = .failed
            return
        }

        state = .began
        if let toque = toques.first, let vista = view {
            alEmpezar?(toque.location(in: vista))
        }
    }

    override func touchesMoved(_ toques: Set<UITouch>, with evento: UIEvent) {
        super.touchesMoved(toques, with: evento)
        guard state == .began || state == .changed else { return }

        if (evento.allTouches?.count ?? 1) > 1 {
            alCancelar?()
            state = .cancelled
            return
        }

        state = .changed
        if let toque = toques.first, let vista = view {
            alMover?(toque.location(in: vista))
        }
    }

    override func touchesEnded(_ toques: Set<UITouch>, with evento: UIEvent) {
        super.touchesEnded(toques, with: evento)
        if state == .began || state == .changed {
            alTerminar?()
            state = .ended
        }
    }

    override func touchesCancelled(_ toques: Set<UITouch>, with evento: UIEvent) {
        super.touchesCancelled(toques, with: evento)
        if state == .began || state == .changed {
            alTerminar?()
        }
        state = .cancelled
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
