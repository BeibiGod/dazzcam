# 📦 Framed AI Camera - Paquete para OpenCode

> **Instrucciones para OpenCode**: Este directorio contiene todo lo necesario para integrar el sistema de IA tipo "Framed" en tu app iOS existente. Lee `IOS_INTEGRATION_GUIDE.md` primero.

---

## 📁 Estructura de Entrega

```
SwiftStarter/
├── Types.swift                    # ✅ Structs core (NormalizedRect, SubjectTrack, CompositionAnalysis, LightInfo, FilmParams, etc.)
├── Protocols.swift                # ✅ Protocolos para DI (CompositionAnalyzer, SubjectTracker, LightAnalyzer, AutoFramer, FilmProcessor)
├── Config/
│   ├── CompositionConfig.swift    # ⬜ Configuración composición
│   ├── TrackingConfig.swift       # ⬜ Configuración tracking
│   ├── AutoFrameConfig.swift      # ⬜ Configuración auto-frame
│   ├── LightConfig.swift          # ⬜ Configuración luz
│   └── FilmConfig.swift           # ⬜ Configuración film + presets
├── Analyzers/
│   ├── CompositionAnalyzerImpl.swift    # 🔴 Implementar (Vision + Core Image)
│   ├── SubjectTrackerImpl.swift         # 🔴 Implementar (Vision Framework)
│   ├── LightAnalyzerImpl.swift          # 🔴 Implementar (Core Image + histogram)
│   └── AutoFramerImpl.swift             # 🔴 Implementar (logic scoring)
├── Processing/
│   ├── FilmProcessorImpl.swift          # 🔴 Implementar (Core Image + Metal)
│   ├── Presets.swift                    # ✅ Valores exactos de 9 presets
│   └── Metal/
│       ├── FilmGrain.metal              # 🟡 Shader grain
│       ├── Halation.metal               # 🟡 Shader halation (Cinestill)
│       └── LightLeaks.metal             # 🟡 Shader light leaks
├── Camera/
│   ├── CameraManager.swift              # 🟡 Wrapper AVCaptureSession
│   └── PreviewView.swift                # 🟡 MTKView para preview
├── Pipeline/
│   └── FramePipeline.swift              # 🟡 Orquestador principal
└── Tests/
    └── FramedAITests.swift              # ⬜ Unit tests
```

**Leyenda**: ✅ = Listo para copiar | 🔴 = Implementar prioritario | 🟡 = Implementar después | ⬜ = Opcional

---

## 🚀 Orden de Implementación Recomendado

### Fase 1: Foundation (Día 1)
```bash
# 1. Copiar estos archivos a tu proyecto Xcode:
Types.swift
Protocols.swift
Config/FilmConfig.swift  # Con los 9 presets exactos
Processing/Presets.swift # Presets hardcodeados
```

### Fase 2: Analyzers Core (Día 2-3)
```swift
// CompositionAnalyzerImpl.swift
// - Rule of thirds: grid 3x3 + power points + subject alignment
// - Leading lines: VNDetectHorizonRequest + custom Hough en Metal
// - Visual balance: grid 4x4 saliency weights
// - Subject position: distance a power points

// SubjectTrackerImpl.swift
// - VNDetectFaceRectanglesRequest (max 5)
// - VNDetectHumanBodyPoseRequest (max 2) 
// - VNDetectHumanHandPoseRequest (max 2)
// - IoU matching + Kalman smoothing
```

### Fase 3: Light + AutoFrame (Día 3-4)
```swift
// LightAnalyzerImpl.swift
// - Histogram + statistics en Core Image
// - Color temp: gray world assumption (R/B ratio)
// - Light direction: gradient phase analysis
// - Dynamic range: percentiles 1-99
// - Scene classification: heurísticas simples

// AutoFramerImpl.swift
// - Genera candidatos en grid 10x10
// - Scoring: subject(0.5) + composition(0.3) + balance(0.2) + strategy(0.1)
// - Strategies: ruleOfThirds, goldenRatio, cinematic, etc.
```

### Fase 4: Film Processing (Día 4-5)
```swift
// FilmProcessorImpl.swift - Core Image path (primero)
// 1. Color Matrix (CIColorMatrix)
// 2. Tone Curve (CIToneCurve)
// 3. Grain (Metal shader - ver FilmGrain.metal)
// 4. Halation (Metal shader - ver Halation.metal, clave para Cinestill)
// 5. Light Leaks (Metal shader)
// 5. Vignette (CIVignette o custom)
// 6. Saturation/Contrast (CIColorControls)
// 7. Temp/Tint (CIColorMatrix)
// 8. Date Stamp (CITextGenerator + blend)
```

### Fase 5: Integración (Día 5-6)
```swift
// CameraManager.swift
// - AVCaptureSession con videoDataOutput
// - Pixel buffer pool para rendimiento
// - Delegate llama a FramePipeline.processFrame()

// FramePipeline.swift
// - Orquesta todos los analyzers en paralelo (TaskGroup)
// - Maneja estado (pausado, preset actual, strength)
// - Expone callbacks para UI

// PreviewView.swift
// - MTKView con Metal renderer
// - Overlay layers para grid, tracks, suggestions
```

---

## 🎯 Presets de Film - Valores Exactos

Copiar a `Processing/Presets.swift`:

```swift
// Presets.swift
import Foundation
import simd

extension FilmPresetConfig {
    static let allPresets: [FilmPreset: FilmPresetConfig] = [
        .portra400: FilmPresetConfig(
            name: "Portra 400",
            colorMatrix: [[1.02, -0.01, -0.01], [-0.01, 1.01, -0.01], [0.01, 0.01, 0.98]],
            colorOffset: [0.005, 0.002, -0.003],
            toneCurve: [(0, 0.02), (0.1, 0.12), (0.25, 0.28), (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1, 0.98)],
            grainStrength: 0.12, grainSize: 1.2, grainISO: 400,
            halationStrength: 0.08, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.03, lightLeakType: .subtle,
            vignetteStrength: 0.12, vignetteRadius: 0.8,
            saturation: 1.05, contrast: 0.98,
            temperatureShift: 150, tintShift: -5,
            addDateStamp: false
        ),
        .cinestill800t: FilmPresetConfig(
            name: "Cinestill 800T",
            colorMatrix: [[0.98, 0.01, 0.02], [-0.01, 1.0, 0.01], [0.03, -0.01, 1.05]],
            colorOffset: [-0.005, 0.0, 0.01],
            toneCurve: [(0, 0.03), (0.1, 0.13), (0.25, 0.3), (0.5, 0.55), (0.75, 0.8), (0.9, 0.93), (1, 0.98)],
            grainStrength: 0.18, grainSize: 1.5, grainISO: 800,
            halationStrength: 0.25, halationThreshold: 0.8, halationRadius: 20,  // ★ HALATION FUERTE
            lightLeakStrength: 0.08, lightLeakType: .vintage,
            vignetteStrength: 0.15, vignetteRadius: 0.8,
            saturation: 0.95, contrast: 1.05,
            temperatureShift: -100, tintShift: 10,  // ★ TUNGSTEN = MÁS FRÍO
            addDateStamp: false
        ),
        .kodakGold200: FilmPresetConfig(
            name: "Kodak Gold 200",
            colorMatrix: [[1.05, -0.02, -0.01], [-0.01, 1.02, -0.01], [0.02, 0.01, 0.95]],
            colorOffset: [0.01, 0.005, -0.005],
            toneCurve: [(0, 0.01), (0.1, 0.11), (0.25, 0.27), (0.5, 0.51), (0.75, 0.77), (0.9, 0.91), (1, 0.97)],
            grainStrength: 0.10, grainSize: 1.0, grainISO: 200,
            halationStrength: 0.06, halationThreshold: 0.9, halationRadius: 10,
            lightLeakStrength: 0.02, lightLeakType: .subtle,
            vignetteStrength: 0.10, vignetteRadius: 0.8,
            saturation: 1.10, contrast: 1.02,
            temperatureShift: 200, tintShift: -10,
            addDateStamp: false
        ),
        .ilfordHP5: FilmPresetConfig(
            name: "Ilford HP5 Plus 400",
            colorMatrix: [[0.33, 0.33, 0.33], [0.33, 0.33, 0.33], [0.33, 0.33, 0.33]],
            colorOffset: [0, 0, 0],
            toneCurve: [(0, 0.02), (0.1, 0.1), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1, 0.98)],
            grainStrength: 0.22, grainSize: 1.3, grainISO: 400,
            halationStrength: 0.15, halationThreshold: 0.85, halationRadius: 15,
            lightLeakStrength: 0.04, lightLeakType: .subtle,
            vignetteStrength: 0.18, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.15,  // ★ B&W
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false
        ),
        .fujiPro400h: FilmPresetConfig(
            name: "Fujifilm Pro 400H",
            colorMatrix: [[1.0, -0.01, 0.0], [-0.01, 1.02, -0.01], [0.01, -0.02, 1.05]],
            colorOffset: [0.0, 0.005, 0.01],
            toneCurve: [(0, 0.01), (0.1, 0.1), (0.25, 0.26), (0.5, 0.5), (0.75, 0.76), (0.9, 0.9), (1, 0.97)],
            grainStrength: 0.08, grainSize: 0.9, grainISO: 400,
            halationStrength: 0.05, halationThreshold: 0.92, halationRadius: 8,
            lightLeakStrength: 0.01, lightLeakType: .none,
            vignetteStrength: 0.08, vignetteRadius: 0.8,
            saturation: 0.95, contrast: 0.95,
            temperatureShift: -50, tintShift: 15,  // ★ MAGENTA SHIFT (signature Fuji)
            addDateStamp: false
        ),
        .kodakTriX400: FilmPresetConfig(
            name: "Kodak Tri-X 400",
            colorMatrix: [[0.33, 0.33, 0.33], [0.33, 0.33, 0.33], [0.33, 0.33, 0.33]],
            colorOffset: [0, 0, 0],
            toneCurve: [(0, 0.03), (0.1, 0.12), (0.25, 0.28), (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1, 0.97)],
            grainStrength: 0.25, grainSize: 1.4, grainISO: 400,
            halationStrength: 0.20, halationThreshold: 0.8, halationRadius: 18,
            lightLeakStrength: 0.05, lightLeakType: .vintage,
            vignetteStrength: 0.20, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.20,  // ★ B&W HIGH CONTRAST
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false
        ),
        .cinestill50d: FilmPresetConfig(
            name: "Cinestill 50D",
            colorMatrix: [[1.03, -0.01, -0.01], [-0.01, 1.01, -0.01], [-0.01, 0.0, 1.02]],
            colorOffset: [0.005, 0.002, 0.003],
            toneCurve: [(0, 0), (0.1, 0.09), (0.25, 0.24), (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1, 0.96)],
            grainStrength: 0.04, grainSize: 0.7, grainISO: 50,
            halationStrength: 0.15, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.02, lightLeakType: .subtle,
            vignetteStrength: 0.10, vignetteRadius: 0.8,
            saturation: 1.15, contrast: 1.0,
            temperatureShift: 100, tintShift: -5,
            addDateStamp: false
        ),
        .ektar100: FilmPresetConfig(
            name: "Ektar 100",
            colorMatrix: [[1.05, -0.02, -0.01], [-0.01, 1.03, -0.01], [0.01, 0.0, 0.98]],
            colorOffset: [0.01, 0.005, -0.002],
            toneCurve: [(0, 0), (0.1, 0.09), (0.25, 0.24), (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1, 0.96)],
            grainStrength: 0.03, grainSize: 0.6, grainISO: 100,
            halationStrength: 0.03, halationThreshold: 0.93, halationRadius: 6,
            lightLeakStrength: 0.01, lightLeakType: .none,
            vignetteStrength: 0.05, vignetteRadius: 0.8,
            saturation: 1.25, contrast: 1.05,  // ★ ULTRA SATURADO
            temperatureShift: 150, tintShift: -10,
            addDateStamp: false
        ),
        .blackAndWhite: FilmPresetConfig(
            name: "Black & White",
            colorMatrix: [[0.299, 0.587, 0.114], [0.299, 0.587, 0.114], [0.299, 0.587, 0.114]],
            colorOffset: [0, 0, 0],
            toneCurve: [(0, 0.02), (0.1, 0.1), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1, 0.98)],
            grainStrength: 0.15, grainSize: 1.1, grainISO: 400,
            halationStrength: 0.10, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.03, lightLeakType: .subtle,
            vignetteStrength: 0.15, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.10,
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false
        ),
    ]
}
```

---

## ⚡ Metal Shaders - Copiar a tu proyecto

### FilmGrain.metal
```metal
#include <metal_stdlib>
using namespace metal;

struct GrainParams {
    float strength;
    float size;
    int iso;
    uint seed;
};

fragment float4 filmGrainFragment(
    const GrainParams& params [[buffer(0)]],
    texture2d<float, access::sample> inTexture [[texture(0)]],
    sampler inSampler [[sampler(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    float2 uv = float2(gid) / float2(inTexture.get_width(), inTexture.get_height());
    float4 color = inTexture.sample(inSampler, uv);
    
    float grain = 0.0;
    uint seed = params.seed + gid.x * 1000 + gid.y;
    
    for (int octave = 0; octave < 3; octave++) {
        float octaveSize = params.size * pow(2.0, octave);
        float2 uvScaled = uv * octaveSize * float(params.iso / 100.0);
        float noise = hash(uvScaled + float2(seed, seed * 7));
        grain += noise * params.strength * pow(0.5, octave);
    }
    
    float3 linear = pow(color.rgb, float3(2.2));
    linear += grain;
    float3 srgb = pow(max(linear, 0.0), float3(1.0/2.2));
    
    return float4(srgb, color.a);
}

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}
```

### Halation.metal (¡Clave para Cinestill!)
```metal
#include <metal_stdlib>
using namespace metal;

struct HalationParams {
    float strength;
    float threshold;
    int radius;
};

fragment float4 halationFragment(
    const HalationParams& params [[buffer(0)]],
    texture2d<float, access::sample> inTexture [[texture(0)]],
    sampler inSampler [[sampler(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    float2 uv = float2(gid) / float2(inTexture.get_width(), inTexture.get_height());
    float4 color = inTexture.sample(inSampler, uv);
    
    float lum = dot(color.rgb, float3(0.299, 0.587, 0.114));
    
    if (lum > params.threshold) {
        float bloom = (lum - params.threshold) / (1.0 - params.threshold);
        bloom = bloom * bloom * params.strength;
        
        // Color cálido característico Cinestill
        float3 halationColor = float3(1.0, 0.9, 0.7);
        color.rgb += halationColor * bloom;
    }
    
    return saturate(color);
}
```

---

## 📱 Integración con tu CameraManager Existente

```swift
// En tu CameraManager.swift existente, agregar:
class CameraManager {
    let pipeline: FramePipeline
    private var pixelBufferPool: CVPixelBufferPool?
    
    init() {
        self.pipeline = FramePipelineImpl()  // Tu implementación
        setupCaptureSession()
    }
    
    private func setupCaptureSession() {
        let session = AVCaptureSession()
        session.sessionPreset = .hd4K3840x2160  // o .hd1920x1080
        
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: .global(qos: .userInitiated))
        
        session.addOutput(videoOutput)
        // ... agregar inputs, startRunning
    }
}

// Extension para delegate
extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, 
                       didOutput sampleBuffer: CMSampleBuffer, 
                       from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        
        Task {
            let result = await pipeline.processFrame(pixelBuffer)
            // Actualizar UI en main actor
            await MainActor.run {
                self.previewView?.display(result.processedFrame ?? result.originalFrame)
                self.overlayView?.update(with: result)
            }
        }
    }
}
```

---

## ✅ Checklist Final para OpenCode

- [ ] `Types.swift` → Target Membership: TuApp
- [ ] `Protocols.swift` → Target Membership: TuApp  
- [ ] `Config/FilmConfig.swift` con `FilmPresetConfig.allPresets` → Target Membership: TuApp
- [ ] `Processing/Presets.swift` → Target Membership: TuApp
- [ ] `Analyzers/CompositionAnalyzerImpl.swift` → Implementar
- [ ] `Analyzers/SubjectTrackerImpl.swift` → Implementar
- [ ] `Analyzers/LightAnalyzerImpl.swift` → Implementar
- [ ] `Analyzers/AutoFramerImpl.swift` → Implementar
- [ ] `Processing/FilmProcessorImpl.swift` → Implementar (Core Image primero)
- [ ] `Processing/Metal/FilmGrain.metal` → Agregar a Build Phases > Compile Sources
- [ ] `Processing/Metal/Halation.metal` → Agregar a Build Phases > Compile Sources
- [ ] `Processing/Metal/LightLeaks.metal` → Agregar a Build Phases > Compile Sources
- [ ] `Camera/CameraManager.swift` → Adaptar a tu camera manager existente
- [ ] `Camera/PreviewView.swift` → MTKView para preview
- [ ] `Pipeline/FramePipeline.swift` → Orquestador principal
- [ ] Tests básicos con imágenes estáticas
- [ ] Test en dispositivo real (iPhone 13+)

---

## 🎬 Resultado Esperado

Tu app tendrá:
- ✅ Grid de rule of thirds en vivo
- ✅ Tracking de caras/cuerpos/manos con IDs
- ✅ Análisis de luz (temp color, exposición, dirección)
- ✅ Sugerencias de crop automático (tap para aplicar)
- ✅ 9 presets de film con grain, halation, light leaks
- ✅ Preview en tiempo real 30fps+
- ✅ Captura con look aplicado

---

## 💬 Para OpenCode: Prompt Sugerido

> "Integra el sistema Framed AI Camera en mi app iOS. Tengo los archivos base en `SwiftStarter/`. Empieza por implementar `CompositionAnalyzerImpl.swift` usando Vision + Core Image para rule of thirds, leading lines (VNDetectHorizonRequest), visual balance (grid 4x4 saliency), y subject position. Luego `SubjectTrackerImpl.swift` con VNDetectFaceRectanglesRequest, VNDetectHumanBodyPoseRequest, VNDetectHumanHandPoseRequest + IoU matching y Kalman smoothing. Usa los tipos exactos de `Types.swift` y protocolos de `Protocols.swift`. Los presets de film están en `Config/FilmConfig.swift` con valores exactos."