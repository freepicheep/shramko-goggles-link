import CoreVideo
import GogglesStream
import GogglesView
import Metal

/// Draws what is in front of the head on the graphics card: a piece of a 360° film, or a screen that stays in space.
/// In and out are NV12 pictures, video range.
final class HeadRenderer {
    /// What is drawn around the viewer.
    enum Scene {
        case film(FilmProjection, view: HeadAngles)
        case screen(SpaceScreen.Frame)
    }

    /// As in the program below.
    private struct Uniforms {
        var right, up, ahead: SIMD4<Float>
        /// Half the width and height of the view at distance 1; then the screen's width and height there.
        var lens: SIMD4<Float>
        /// The bend's radius.
        var bend = SIMD4<Float>()
        /// Kind (0 film, 1 screen), half film, stereo.
        var kind: SIMD4<Int32>

        init(_ turn: Rotation, lens: SIMD4<Float>, kind: SIMD4<Int32>) {
            func row(_ d: Direction) -> SIMD4<Float> { SIMD4(Float(d.x), Float(d.y), Float(d.z), 0) }
            (right, up, ahead) = (row(turn.rows.0), row(turn.rows.1), row(turn.rows.2))
            (self.lens, self.kind) = (lens, kind)
        }
    }

    /// The same sums as `FilmProjection` and `SpaceScreen.Frame`, for every pixel.
    private static let program = """
        #include <metal_stdlib>
        using namespace metal;

        struct Uniforms { float4 right, up, ahead, lens, bend; int4 kind; };
        constexpr sampler around(coord::normalized, filter::linear, s_address::repeat, t_address::clamp_to_edge);
        constexpr sampler edged(coord::normalized, filter::linear, address::clamp_to_edge);

        // The colour at this point (0...1) of the output; `nothing` where there is no picture.
        static float4 look(float2 point, constant Uniforms &u, texture2d<float> picture, float4 nothing) {
            float3 d = float3((2 * point.x - 1) * u.lens.x, (1 - 2 * point.y) * u.lens.y, 1);
            float3 ray = normalize(float3(dot(u.right.xyz, d), dot(u.up.xyz, d), dot(u.ahead.xyz, d)));
            float2 size = float2(picture.get_width(), picture.get_height());
            if (u.kind.x == 0) {
                float longitude = atan2(ray.x, ray.z), latitude = asin(clamp(ray.y, -1.0f, 1.0f));
                bool half_film = u.kind.y != 0;
                if (half_film && abs(longitude) > M_PI_2_F) return nothing;
                float2 at = float2(0.5 + longitude / (half_film ? M_PI_F : 2 * M_PI_F), 0.5 - latitude / M_PI_F);
                if (!half_film && u.kind.z == 0) return picture.sample(around, at);
                if (!half_film) at.x = fract(at.x);
                // Only the left eye's picture, without a trace of the other's at the edge.
                float2 share = float2(u.kind.z == 1 ? 0.5 : 1, u.kind.z == 2 ? 0.5 : 1), texel = 0.5 / size;
                return picture.sample(edged, clamp(at * share, texel, share - texel));
            }
            float2 across;
            float radius = u.bend.x;
            if (radius == 0) {
                if (ray.z < 0.05) return nothing;
                across = ray.xy / ray.z;
            } else {
                float axis = 1 - radius, a = ray.x * ray.x + ray.z * ray.z, b = ray.z * axis;
                // axis² - radius², without losing the digits of a wide bend
                float inside = b * b - a * (1 - 2 * radius);
                if (inside < 0 || a < 1e-9) return nothing;
                float t = (b + sqrt(inside)) / a, angle = atan2(t * ray.x, t * ray.z - axis);
                if (abs(angle) > 2.5) return nothing;
                across = float2(radius * angle, t * ray.y);
            }
            float2 at = float2(across.x / u.lens.z + 0.5, 0.5 - across.y / u.lens.w);
            // The edge fades over one pixel, so that it does not crawl while the head moves.
            float2 inside = clamp(min(at, 1 - at) * size + 0.5, 0.0f, 1.0f);
            float shown = inside.x * inside.y;
            return shown == 0 ? nothing : mix(nothing, picture.sample(edged, at), shown);
        }

        kernel void draw(constant Uniforms &u [[buffer(0)]], constant float4 &nothing [[buffer(1)]],
                         texture2d<float> picture [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                         uint2 pixel [[thread_position_in_grid]]) {
            if (pixel.x >= out.get_width() || pixel.y >= out.get_height()) return;
            float2 point = (float2(pixel) + 0.5) / float2(out.get_width(), out.get_height());
            out.write(look(point, u, picture, nothing), pixel);
        }
        """

    private let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState
    private let textures: CVMetalTextureCache
    private let pictures: CVPixelBufferPool

    init() throws {
        func failure(_ what: String) -> SourceFailure { SourceFailure("the graphics card cannot draw the view: \(what)") }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw failure("no Metal")
        }
        do {
            let library = try device.makeLibrary(source: Self.program, options: nil)
            guard let draw = library.makeFunction(name: "draw") else { throw failure("no program") }
            pipeline = try device.makeComputePipelineState(function: draw)
        } catch {
            throw error as? SourceFailure ?? failure(error.localizedDescription)
        }
        var cache: CVMetalTextureCache?, pool: CVPixelBufferPool?
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: Picture.format, kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferWidthKey: Picture.width, kCVPixelBufferHeightKey: Picture.height,
            kCVPixelBufferIOSurfacePropertiesKey: [String: Any](),
        ]
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        guard let cache, let pool else { throw failure("no memory") }
        (self.queue, textures, pictures) = (queue, cache, pool)
    }

    /// Returns when the picture is drawn; nil when this one could not be.
    func draw(_ scene: Scene, from picture: CVPixelBuffer) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pictures, &made)
        guard let made, CVPixelBufferGetPlaneCount(picture) == 2, let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeComputeCommandEncoder() else { return nil }
        var uniforms = Self.uniforms(scene)
        encoder.setComputePipelineState(pipeline)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        var used: [CVMetalTexture] = []     // they must live until the card is done
        for (plane, format, nothing) in [(0, MTLPixelFormat.r8Unorm, Picture.black), (1, .rg8Unorm, Picture.noColour)] {
            guard let from = texture(of: picture, plane, format), let to = texture(of: made, plane, format),
                  let input = CVMetalTextureGetTexture(from), let output = CVMetalTextureGetTexture(to) else {
                encoder.endEncoding()
                return nil
            }
            used += [from, to]
            var nothing = SIMD4<Float>(repeating: Float(nothing) / 255)
            encoder.setBytes(&nothing, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.setTexture(input, index: 0)
            encoder.setTexture(output, index: 1)
            let group = MTLSize(width: pipeline.threadExecutionWidth, height: pipeline.maxTotalThreadsPerThreadgroup / pipeline.threadExecutionWidth, depth: 1)
            encoder.dispatchThreadgroups(MTLSize(width: (output.width + group.width - 1) / group.width,
                                                 height: (output.height + group.height - 1) / group.height, depth: 1),
                                         threadsPerThreadgroup: group)
        }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        withExtendedLifetime(used) {}
        CVMetalTextureCacheFlush(textures, 0)
        return commands.status == .completed ? made : nil
    }

    private func texture(of picture: CVPixelBuffer, _ plane: Int, _ format: MTLPixelFormat) -> CVMetalTexture? {
        var made: CVMetalTexture?
        let usage = [kCVMetalTextureUsage: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue] as CFDictionary
        CVMetalTextureCacheCreateTextureFromImage(nil, textures, picture, usage, format, CVPixelBufferGetWidthOfPlane(picture, plane),
                                                  CVPixelBufferGetHeightOfPlane(picture, plane), plane, &made)
        return made
    }

    private static func uniforms(_ scene: Scene) -> Uniforms {
        let (width, height) = (Double(Picture.width), Double(Picture.height))
        switch scene {
        case .film(let film, let view):
            let half = film.halfWidth
            return Uniforms(Rotation(view), lens: SIMD4(Float(half), Float(half * height / width), 0, 0),
                            kind: SIMD4(0, film.layout.isHalf ? 1 : 0, film.layout.stereo.rawValue, 0))
        case .screen(let frame):
            var uniforms = Uniforms(frame.turn, lens: SIMD4(Float(width / 2 / frame.focal), Float(height / 2 / frame.focal),
                                                            Float(frame.width), Float(frame.height)), kind: SIMD4(1, 0, 0, 0))
            uniforms.bend.x = Float(frame.radius)
            return uniforms
        }
    }
}
