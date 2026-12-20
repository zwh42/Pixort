import SwiftUI
import MetalKit
import OSLog

/// Prepared once per process. The GPU samples a tiny in-memory mosaic. No photo
/// identifiers, particle arrays or per-frame SwiftUI updates enter the renderer.
struct SandPipeline {
    private let pipeline: MTLRenderPipelineState
    private let queue: MTLCommandQueue
    static let duration: TimeInterval = 1.55
    static let shared = Task.detached(priority: .userInitiated) { () -> SandPipeline? in
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try await device.makeLibrary(source: shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "liftGrain")
            descriptor.fragmentFunction = library.makeFunction(name: "shadeGrain")
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            let state = try await device.makeRenderPipelineState(descriptor: descriptor)
            return SandPipeline(pipeline: state, queue: queue)
        } catch {
            Logger(subsystem: "com.photoorganize.prototype", category: "Animation")
                .error("Unable to prepare sand renderer: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    struct Frame {
        let renderer: SandPipeline
        let mosaic: MTLTexture
    }

    func load(_ image: CGImage) async -> Frame? {
        let loader = MTKTextureLoader(device: queue.device)
        guard let texture = try? await loader.newTexture(cgImage: image, options: [.SRGB: false]) else { return nil }
        return Frame(renderer: self, mosaic: texture)
    }

    @MainActor
    func draw(in view: MTKView, image: MTLTexture, progress: Float) {
        guard let command = queue.makeCommandBuffer(), let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable, let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        let size = view.drawableSize
        let grid = 180
        var uniforms = SIMD4<Float>(Float(size.width), Float(size.height), Float(grid), progress)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexTexture(image, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: grid * grid)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }

    // Each point starts as an overlapping square texel. Local wind fronts detach
    // neighboring texels together. Free grains spin, round off, shrink and fade.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Grain {
        float4 position [[position]];
        float size [[point_size]];
        half4 color;
        half loose;
    };

    float rand01(uint n) {
        n ^= n >> 16; n *= 0x7feb352du;
        n ^= n >> 15; n *= 0x846ca68bu;
        n ^= n >> 16;
        return float(n & 0x00ffffffu) / 16777216.0f;
    }

    vertex Grain liftGrain(uint id [[vertex_id]], constant float4 &params [[buffer(0)]],
                           texture2d<float> mosaic [[texture(0)]]) {
        constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        uint grid = uint(params.z);
        float2 uv = (float2(id % grid, id / grid) + 0.5f) / params.z;
        // Compress the sparse tail so the last visible grains meet the result.
        float time = params.w * (0.86f + 0.14f * pow(params.w, 6.0f));
        float a = rand01(id * 4 + 1), b = rand01(id * 4 + 2);
        float c = rand01(id * 4 + 3), d = rand01(id * 4 + 4);

        // A ragged, diagonal erosion front starts in the top right.
        float ripple = sin(uv.y * 14.0f + uv.x * 8.0f) * 0.052f
                     + sin(uv.x * 30.0f - uv.y * 20.0f) * 0.026f
                     + sin(uv.y * 67.0f + uv.x * 36.0f) * 0.014f;
        float front = saturate(dot(float2(1.0f - uv.x, uv.y), float2(0.60f, 0.40f))
                               + ripple + (a - 0.5f) * 0.155f);
        float release = 0.115f + 0.545f * (1.0f - pow(1.0f - front, 1.32f));
        float t = saturate((time - release) / (0.24f + c * 0.10f));
        float lift = t * (1.35f - 0.35f * t);
        float loose = smoothstep(0.0f, 0.19f, t);
        float swirl = uv.y * 12.0f + 4.0f * uv.x + 3.8f * t;
        float eddy = sin(t * 3.14159f);
        float2 breeze = float2(0.09f + 0.41f * b, -0.17f - 0.62f * d);
        float2 drift = breeze * lift + float2(0.11f, 0.135f * b) * t * t;
        drift += float2(sin(swirl + a * 1.5f), cos(swirl + c)) * eddy * 0.076f;
        drift += (float2(a, c) - 0.5f) * (0.25f * eddy + 0.03f * loose);

        float2 corner = max(abs(uv - 0.5f) - 0.416f, 0.0f);
        float alpha = 1.0f - smoothstep(0.081f, 0.087f, length(corner));
        alpha *= 1.0f - smoothstep(0.64f, 1.0f, t);
        float4 texel = mosaic.sample(linearSampler, uv, level(0));
        // Keep the sampled colors. A small variation in brightness reveals fine grains.
        float3 tint = texel.rgb * (1.0f + loose * (a - 0.56f) * 0.62f);
        tint = mix(tint, float3(1.0f, 0.87f, 0.60f), step(0.971f, b) * loose * 0.6f);
        float side = min(params.x, params.y) * 0.63f;
        float2 xy = ((uv - 0.5f) + drift) * side;
        Grain g;
        g.position = float4(xy * float2(2.0f, -2.0f) / params.xy, 0, 1);
        g.size = max(1.0f, side / params.z * mix(1.20f, (0.46f + 0.92f * c) * (1.0f - 0.58f * t), loose));
        g.color = half4(half3(tint), half(alpha * texel.a));
        g.loose = half(loose);
        return g;
    }

    fragment half4 shadeGrain(Grain p [[stage_in]], float2 coord [[point_coord]]) {
        half r = half(length(coord - 0.5f));
        half mask = 1.0h - smoothstep(0.30h, 0.52h, r) * p.loose;
        half alpha = mask * p.color.a;
        return half4(p.color.rgb * alpha, alpha);
    }
    """
}

private final class SandSurface: MTKView {
    let frameData: SandPipeline.Frame
    private var origin: CFTimeInterval?

    init(_ data: SandPipeline.Frame) {
        frameData = data
        super.init(frame: .zero, device: data.mosaic.device)
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        isOpaque = false
        backgroundColor = .clear
        preferredFramesPerSecond = 60
        isUserInteractionEnabled = false
    }

    required init(coder: NSCoder) { fatalError("SandSurface is created programmatically") }

    override func draw(_ rect: CGRect) {
        guard window != nil, !drawableSize.equalTo(.zero) else { return }
        let now = CACurrentMediaTime()
        if origin == nil { origin = now }
        let progress = min(1, (now - (origin ?? now)) / SandPipeline.duration)
        frameData.renderer.draw(in: self, image: frameData.mosaic, progress: Float(progress))
        if progress >= 1 { isPaused = true }
    }
}

struct DeletionSand: UIViewRepresentable {
    let frameData: SandPipeline.Frame

    func makeUIView(context: Context) -> MTKView { SandSurface(frameData) }
    func updateUIView(_ uiView: MTKView, context: Context) {}
    static func dismantleUIView(_ uiView: MTKView, coordinator: ()) {
        uiView.isPaused = true
        uiView.releaseDrawables()
    }
}
