import Foundation
import Metal

struct Params {
    var count: UInt32
    var width: Float
    var height: Float
    var neighborRadius: Float
    var separationRadius: Float
    var alignRadius: Float
    var cohesionRadius: Float
    var alignWeight: Float
    var cohesionWeight: Float
    var separationWeight: Float
    var maxSpeed: Float
    var minSpeed: Float
    var dt: Float
    var wanderWeight: Float
}

final class BoidsRunner {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState
    let params: Params
    let positions: MTLBuffer
    let velocities: MTLBuffer
    let paramsBuffer: MTLBuffer
    let dtBuffer: MTLBuffer
    let minSpeedBuffer: MTLBuffer
    let maxSpeedBuffer: MTLBuffer
    let timeBuffer: MTLBuffer
    let countBuffer: MTLBuffer
    let count: Int
    let outputEvery: Int
    let fpsTarget: Int
    let unified: Bool
    var timeValue: Float = 0

    init?() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fputs("No Metal device available\n", stderr)
            return nil
        }
        self.device = device
        guard let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        self.unified = device.hasUnifiedMemory

        // Load from explicit metallib if provided; otherwise compile from source.
        let env = ProcessInfo.processInfo.environment
        let library: MTLLibrary
        do {
            if let explicit = env["FC_METALLIB"], !explicit.isEmpty {
                let libURL = URL(fileURLWithPath: explicit)
                fputs("[Host] loading metallib (explicit): \(libURL.path)\n", stderr)
                library = try device.makeLibrary(URL: libURL)
            } else {
                let sourceURL = try BoidsRunner.resolveMetalSource(env: env)
                let src = try String(contentsOf: sourceURL, encoding: .utf8)
                let opts = MTLCompileOptions()
                if (env["FC_SIMPLE"] == "1") { opts.preprocessorMacros = ["SIMPLE": NSNumber(value: 1)] }
                fputs("[Host] compiling from source: \(sourceURL.path) SIMPLE=\(env["FC_SIMPLE"] == "1")\n", stderr)
                library = try device.makeLibrary(source: src, options: opts)
            }
        } catch {
            fputs("Failed to load or compile Metal library: \(error)\n", stderr)
            return nil
        }
        guard let function = library.makeFunction(name: "updateBoids") else { return nil }
        do {
            pipeline = try device.makeComputePipelineState(function: function)
        } catch {
            fputs("Failed to create pipeline: \(error)\n", stderr)
            return nil
        }

        // Environment with defaults
        func intEnv(_ k: String, _ d: Int) -> Int { Int(env[k] ?? "") ?? d }
        func floatEnv(_ k: String, _ d: Float) -> Float { Float(env[k] ?? "") ?? d }

        let width = floatEnv("FC_WIDTH", 960)
        let height = floatEnv("FC_HEIGHT", 640)
        let n = max(1, intEnv("FC_BOID_COUNT", 512))
        count = n
        outputEvery = max(1, intEnv("FC_OUTPUT_EVERY", 1))
        fpsTarget = max(1, intEnv("FC_FPS", 30))

        // Default dt to 1/fpsTarget unless overridden
        let defaultDt = 1.0 / Float(fpsTarget)
        params = Params(
            count: UInt32(n),
            width: width,
            height: height,
            neighborRadius: floatEnv("FC_NEIGHBOR_RADIUS", 48),
            separationRadius: floatEnv("FC_SEPARATION_RADIUS", 18),
            alignRadius: floatEnv("FC_ALIGN_RADIUS", 48),
            cohesionRadius: floatEnv("FC_COHESION_RADIUS", 48),
            alignWeight: floatEnv("FC_ALIGN_WEIGHT", 0.05),
            cohesionWeight: floatEnv("FC_COHESION_WEIGHT", 0.01),
            separationWeight: floatEnv("FC_SEPARATION_WEIGHT", 0.15),
            maxSpeed: floatEnv("FC_MAX_SPEED", 2.5),
            minSpeed: floatEnv("FC_MIN_SPEED", 0.5),
            dt: floatEnv("FC_DT", defaultDt),
            wanderWeight: floatEnv("FC_WANDER_WEIGHT", 0.03)
        )

        let opts: MTLResourceOptions = unified ? .storageModeShared : .storageModeManaged
        positions = device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride * n, options: opts)!
        velocities = device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride * n, options: opts)!
        paramsBuffer = device.makeBuffer(length: MemoryLayout<Params>.stride, options: opts)!
        countBuffer = device.makeBuffer(length: MemoryLayout<UInt32>.stride, options: opts)!
        let dtBuf = device.makeBuffer(length: MemoryLayout<Float>.stride, options: opts)!
        self.dtBuffer = dtBuf
        let minBuf = device.makeBuffer(length: MemoryLayout<Float>.stride, options: opts)!
        let maxBuf = device.makeBuffer(length: MemoryLayout<Float>.stride, options: opts)!
        self.minSpeedBuffer = minBuf
        self.maxSpeedBuffer = maxBuf
        let timeBuf = device.makeBuffer(length: MemoryLayout<Float>.stride, options: opts)!
        self.timeBuffer = timeBuf

        // Seed buffers
        let posPtr = positions.contents().bindMemory(to: SIMD2<Float>.self, capacity: n)
        let velPtr = velocities.contents().bindMemory(to: SIMD2<Float>.self, capacity: n)
        var rng = SeededGenerator(seed: 0xDEADBEEF)
        for i in 0..<n {
            posPtr[i] = SIMD2<Float>(Float.random(in: 0..<width, using: &rng), Float.random(in: 0..<height, using: &rng))
            let angle = Float.random(in: 0..<(2*Float.pi), using: &rng)
            velPtr[i] = SIMD2<Float>(cos(angle), sin(angle)) * 1.0
        }
        positions.didModifyRange(0..<positions.length)
        velocities.didModifyRange(0..<velocities.length)
        // Write params
        paramsBuffer.contents().copyMemory(from: withUnsafeBytes(of: params) { $0.baseAddress! }, byteCount: MemoryLayout<Params>.stride)
        paramsBuffer.didModifyRange(0..<paramsBuffer.length)
        var c32 = UInt32(n)
        countBuffer.contents().copyMemory(from: &c32, byteCount: MemoryLayout<UInt32>.stride)
        countBuffer.didModifyRange(0..<countBuffer.length)
        var dtValue = params.dt
        dtBuffer.contents().copyMemory(from: &dtValue, byteCount: MemoryLayout<Float>.stride)
        dtBuffer.didModifyRange(0..<dtBuffer.length)
        var minVal = params.minSpeed
        var maxVal = params.maxSpeed
        minSpeedBuffer.contents().copyMemory(from: &minVal, byteCount: MemoryLayout<Float>.stride)
        maxSpeedBuffer.contents().copyMemory(from: &maxVal, byteCount: MemoryLayout<Float>.stride)
        minSpeedBuffer.didModifyRange(0..<minSpeedBuffer.length)
        maxSpeedBuffer.didModifyRange(0..<maxSpeedBuffer.length)
        var t0: Float = 0
        timeBuffer.contents().copyMemory(from: &t0, byteCount: MemoryLayout<Float>.stride)
        timeBuffer.didModifyRange(0..<timeBuffer.length)
    }

    func step() {
        guard let cmd = queue.makeCommandBuffer(), let enc = cmd.makeComputeCommandEncoder() else { return }
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(positions, offset: 0, index: 0)
        enc.setBuffer(velocities, offset: 0, index: 1)
        enc.setBuffer(paramsBuffer, offset: 0, index: 2)
        enc.setBuffer(countBuffer, offset: 0, index: 3)
        enc.setBuffer(dtBuffer, offset: 0, index: 4)
        enc.setBuffer(minSpeedBuffer, offset: 0, index: 5)
        enc.setBuffer(maxSpeedBuffer, offset: 0, index: 6)
        // Update and bind time uniform (seconds)
        var t = timeValue
        timeBuffer.contents().copyMemory(from: &t, byteCount: MemoryLayout<Float>.stride)
        timeBuffer.didModifyRange(0..<timeBuffer.length)
        enc.setBuffer(timeBuffer, offset: 0, index: 7)
        let tgW = min(pipeline.threadExecutionWidth, 256)
        let threadsPerTG = MTLSize(width: tgW, height: 1, depth: 1)
        let grid = MTLSize(width: count, height: 1, depth: 1)
        enc.dispatchThreads(grid, threadsPerThreadgroup: threadsPerTG)
        enc.endEncoding()
        if !unified, let blit = cmd.makeBlitCommandEncoder() {
            // CPU reads positions for rendering; velocities stay GPU-only
            blit.synchronize(resource: positions)
            blit.endEncoding()
        }
        cmd.commit()
        cmd.waitUntilCompleted()
    }

    func run() {
        let frameInterval = 1.0 / Double(fpsTarget)
        var frame: Int = 0
        let posPtr = positions.contents().bindMemory(to: SIMD2<Float>.self, capacity: count)
        let velPtr = velocities.contents().bindMemory(to: SIMD2<Float>.self, capacity: count)
        let verbose = ProcessInfo.processInfo.environment["FC_LOG"] == "1"
        if verbose {
            fputs(String(format: "[Host] init count=%d unified=%@ tew=%d maxTPT=%d dt=%.5f max=%.3f min=%.3f weights(a=%.3f,c=%.3f,s=%.3f) radii(a=%.1f,c=%.1f,s=%.1f) size=(%.0f,%.0f)\n",
                         count, unified ? "true" : "false",
                         pipeline.threadExecutionWidth, pipeline.maxTotalThreadsPerThreadgroup,
                         params.dt, params.maxSpeed, params.minSpeed,
                         params.alignWeight, params.cohesionWeight, params.separationWeight,
                         params.alignRadius, params.cohesionRadius, params.separationRadius,
                         params.width, params.height), stderr)
        }
        while true {
            let start = CFAbsoluteTimeGetCurrent()
            let pre = posPtr[0]
            let vpre = velPtr[0]
            // Advance sim time
            timeValue += params.dt
            step()
            if frame % outputEvery == 0 {
                // Output header
                print("frame \(frame) \(count)")
                // Output positions as pairs
                var out = String()
                out.reserveCapacity(count * 12)
                for i in 0..<count {
                    out.append(String(format: "%g %g", posPtr[i].x, posPtr[i].y))
                    if i != count - 1 { out.append(" ") }
                }
                print(out)
                fflush(stdout)
            }
            if verbose && frame % 1 == 0 {
                let post = posPtr[0]
                let vpost = velPtr[0]
                let spre = sqrt(Double(vpre.x*vpre.x + vpre.y*vpre.y))
                let spost = sqrt(Double(vpost.x*vpost.x + vpost.y*vpost.y))
                fputs(String(format: "[Host] f=%d p0_pre=(%.3f,%.3f) p0_post=(%.3f,%.3f) d=(%.6f,%.6f) v0_pre=(%.3f,%.3f)|%.3f v0_post=(%.3f,%.3f)|%.3f\n", frame, pre.x, pre.y, post.x, post.y, post.x-pre.x, post.y-pre.y, vpre.x, vpre.y, spre, vpost.x, vpost.y, spost), stderr)
            }
            frame &+= 1
            // Simple frame pacing
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            let sleep = frameInterval - elapsed
            if sleep > 0 { Thread.sleep(forTimeInterval: sleep) }
        }
    }
}

extension BoidsRunner {
    enum PathError: Error { case notFound }
    static func resolveMetallib(env: [String:String]) throws -> URL {
        // 1) Explicit override
        if let p = env["FC_METALLIB"], !p.isEmpty {
            let u = URL(fileURLWithPath: p)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        // 2) CWD/build/boids.metallib (when running from repo root)
        let cwd = FileManager.default.currentDirectoryPath
        var candidates: [URL] = [
            URL(fileURLWithPath: cwd).appendingPathComponent("build/boids.metallib")
        ]
        // 3) <exe>/../build/boids.metallib (when launched from bin/boids_metal)
        let exePath = CommandLine.arguments.first ?? ""
        if !exePath.isEmpty {
            let exeURL = URL(fileURLWithPath: exePath).standardized
            let repoRoot = exeURL.deletingLastPathComponent().deletingLastPathComponent()
            candidates.append(repoRoot.appendingPathComponent("build/boids.metallib"))
        }
        for u in candidates {
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        throw PathError.notFound
    }
    static func resolveMetalSource(env: [String:String]) throws -> URL {
        if let p = env["FC_METAL_SRC"], !p.isEmpty {
            let u = URL(fileURLWithPath: p)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        let cwd = FileManager.default.currentDirectoryPath
        var candidates: [URL] = [
            URL(fileURLWithPath: cwd).appendingPathComponent("src/metal/boids.metal")
        ]
        let exePath = CommandLine.arguments.first ?? ""
        if !exePath.isEmpty {
            let exeURL = URL(fileURLWithPath: exePath).standardized
            let repoRoot = exeURL.deletingLastPathComponent().deletingLastPathComponent()
            candidates.append(repoRoot.appendingPathComponent("src/metal/boids.metal"))
        }
        for u in candidates {
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        throw PathError.notFound
    }
}

// Simple deterministic RNG
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1
        return state
    }
}

if let runner = BoidsRunner() {
    runner.run()
} else {
    exit(1)
}
