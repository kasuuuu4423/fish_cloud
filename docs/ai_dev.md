# AI Development Instructions - Fish Cloud Particle System

## Project Overview
Real-time fish swarm particle visualization system. Metal Compute handles particle calculations, Processing handles display and UI. Generative visual system designed for 7-hour continuous DJ party visual performance.

## Technical Requirements

### Basic Specifications
- **Target FPS**: 30fps (33.3ms/frame)
- **Resolution**: FHD (1920×1080)
- **Initial Particle Count**: 50,000 particles (fish individuals)
- **Extended Particle Count**: Up to 200,000 particles
- **Transfer Rate**: ~0.6MB/frame (18MB/s at 30fps)
- **Operation Duration**: 7 hours continuous operation

### System Architecture (Plan A - Basic Configuration)
1. **Metal Side (Computation)**
   - Compute Shader (MSL) for particle position/velocity updates
   - Swarm behavior rules: cohesion, separation, alignment
   - Lifecycle management: lifespan, death, reproduction for population maintenance
   - Audio response processing: spectral analysis, RMS-based swarm cohesion and velocity modulation
   - Thread group limits obtained via `maxTotalThreadsPerThreadgroup`
   - Output: Float32 coordinate arrays (3-axis × N particles) + species ID

2. **IPC Layer**
   - Local TCP/UDP communication (UDP priority for low-latency applications)
   - Packet format: Header (particleCount, frameId, version) + positions[3*N] + speciesId[N]
   - Use Processing's standard net library
   - Future extension: variable-length addition of size, color, state flags

3. **Processing Side (Display)**
   - P3D renderer
   - Batch rendering via PShape(POINTS)
   - Monochrome gradation assignment per class
   - Control for cloud-like clustering and isolation
   - Fixed camera + automatic dolly (rotation)
   - UI: Simple parameter display (fps, population count, audio response gain, etc.)

### System Architecture (Plan B - Extended Configuration)
- Metal-side rendering completion → Syphon server publication
- Processing as Syphon client for reception and UI composition
- Designed for particle counts exceeding hundreds of thousands or 3D model integration

### Performance Requirements
- **Frame Time**: p95 total across all processes under 33.3ms
- **Stability**: 7 hours continuous operation, no memory leaks or thread deadlocks
- **Input Latency**: Audio input to visual response within 1 frame
- **Recovery**: Automatic restart on crash (no session recovery required)

### Implementation Notes
- Metal: Implement boundary checks in kernel side
- Processing: Avoid multiple `point()` calls, use PShape batch rendering
- Expression changes handled in Processing, core logic in Metal
- Unmanned operation as basic design principle

### Input/Output Specifications
- **Input**: Audio signal (spectral analysis, RMS), future OSC and ranging sensor support
- **Output**: Multi-screen projection video (100-200 inch × 3 screens)
- **Audio Output**: None (no audio output from visual system)

## AI Development Instruction Template

```
Fish swarm particle system development instructions:

1. Update 50,000 individual positions, velocities, and lifecycles using Metal Compute Shader
   - Implement swarm behavior rules (cohesion, separation, alignment)
   - Audio response-based swarm cohesion and velocity modulation
   - Stable population maintenance (death and reproduction rules)

2. Send coordinate arrays to Processing via TCP/UDP (0.6MB/frame)
   - Packet structure: Header + positions[3*N] + speciesId[N]
   - UDP priority for low-latency applications

3. PShape batch rendering with Processing P3D
   - Monochrome gradation display per class
   - Cloud-like and isolated state control
   - Fixed camera + automatic dolly

4. Achieve performance requirements
   - p95 total under 33.3ms (30fps)
   - 7 hours continuous operation stability
   - Audio input to visual response within 1 frame

5. Future expansion support
   - Scalability up to 200,000 particles
   - Preparation for Plan B (Syphon sharing) migration
   - Support for 3D models and sprite display

Implement appropriate boundary checks, memory management, and error handling,
ensuring long-term stable operation for unmanned operation.
```

## Quality Assurance
- **Measurement Items**: Individual measurement of Metal computation time, IPC transfer time, Processing rendering time
- **Acceptance Criteria**: p95 total under 33.3ms (30fps)
- **Long-term Test**: Stability confirmation for 7 hours continuous operation
- **Recovery Test**: Automatic restart operation confirmation on crash

