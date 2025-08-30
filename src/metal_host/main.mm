// Minimal Metal compute host that updates particle positions and sends UDP
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdio.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

static const uint32_t MAGIC_FCP1 = 0x31504346; // 'F''C''P''1' little-endian
static const uint32_t MAGIC_FCP2 = 0x32504346; // 'F''C''P''2'
static const uint32_t MAGIC_FCP3 = 0x33504346; // 'F''C''P''3'

typedef struct {
  float dt, halfW, halfH, halfZ, margin, kIn, kFric;
  float sepRadius, aliRadius, cohRadius;
  float sepWeight, aliWeight, cohWeight;
  float centerPull, driftAmp;
  float maxSpeed, maxForce;
  uint32_t stride;
  float time;
  uint32_t count;
} BoidParams;

static inline float frand() { return (float)arc4random() / (float)UINT32_MAX; }

int main(int argc, const char* argv[]) {
  @autoreleasepool {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) { fprintf(stderr, "[metal] No Metal device.\n"); return 1; }

    // Load metallib from build directory by default
    NSString* root = [[NSFileManager defaultManager] currentDirectoryPath];
    NSString* libPath = [root stringByAppendingPathComponent:@"build/kernels.metallib"];
    if (const char* env = getenv("METAL_LIB")) libPath = [NSString stringWithUTF8String:env];
    NSError* err = nil;
    id<MTLLibrary> lib = [device newLibraryWithFile:libPath error:&err];
    if (!lib) { fprintf(stderr, "[metal] Failed to load %s: %s\n", libPath.UTF8String, err.localizedDescription.UTF8String); return 1; }

    id<MTLFunction> fn = [lib newFunctionWithName:@"update_boids"];
    if (!fn) { fprintf(stderr, "[metal] Kernel 'update_boids' not found.\n"); return 1; }
    id<MTLComputePipelineState> pso = [device newComputePipelineStateWithFunction:fn error:&err];
    if (!pso) { fprintf(stderr, "[metal] PSO error: %s\n", err.localizedDescription.UTF8String); return 1; }

    id<MTLCommandQueue> queue = [device newCommandQueue];

    // Parameters
    uint32_t COUNT = getenv("COUNT") ? (uint32_t)atoi(getenv("COUNT")) : 50000;
    float FPS = getenv("FPS") ? (float)atof(getenv("FPS")) : 30.0f;
    int PORT = getenv("PORT") ? atoi(getenv("PORT")) : 5005;
    const char* HOST = getenv("HOST") ? getenv("HOST") : "127.0.0.1";
    float halfW = getenv("HALF_W") ? atof(getenv("HALF_W")) : 960.0f;
    float halfH = getenv("HALF_H") ? atof(getenv("HALF_H")) : 540.0f;
    float halfZ = getenv("HALF_Z") ? atof(getenv("HALF_Z")) : 300.0f;

    float margin = getenv("MARGIN") ? atof(getenv("MARGIN")) : 80.0f;
    float kIn = getenv("K_IN") ? atof(getenv("K_IN")) : 0.08f;
    float kFric = getenv("K_FRIC") ? atof(getenv("K_FRIC")) : 0.12f;

    // Buffers (double-buffer positions)
    id<MTLBuffer> posA = [device newBufferWithLength:sizeof(float)*3*COUNT options:MTLResourceStorageModeShared];
    id<MTLBuffer> posB = [device newBufferWithLength:sizeof(float)*3*COUNT options:MTLResourceStorageModeShared];
    id<MTLBuffer> velA = [device newBufferWithLength:sizeof(float)*3*COUNT options:MTLResourceStorageModeShared];
    id<MTLBuffer> velB = [device newBufferWithLength:sizeof(float)*3*COUNT options:MTLResourceStorageModeShared];
    float* P = (float*)posA.contents; float* V = (float*)velA.contents;
    float initSpeed = getenv("INIT_SPEED") ? atof(getenv("INIT_SPEED")) : 2.0f; // px/frame
    for (uint32_t i=0;i<COUNT;i++) {
      float r = 0.8f * fminf(halfW, halfH) * (0.2f + 0.8f*frand());
      float a = frand() * M_PI * 2.0f;
      float b = -M_PI_2 + frand() * M_PI;
      float x = r*cosf(a)*cosf(b);
      float y = r*sinf(a)*cosf(b);
      float z = r*sinf(b)*0.5f;
      P[3*i+0]=x; P[3*i+1]=y; P[3*i+2]=z;
      V[3*i+0]=(frand()-0.5f)*2.0f*initSpeed;
      V[3*i+1]=(frand()-0.5f)*2.0f*initSpeed;
      V[3*i+2]=(frand()-0.5f)*2.0f*0.6f*initSpeed;
    }
    // Shared storage: no explicit synchronization required for initial upload

    // Boids parameters (env overrides)
    auto envf = ^float(const char* k, float def){ const char* v=getenv(k); return v?atof(v):def; };
    auto envi = ^uint32_t(const char* k, uint32_t def){ const char* v=getenv(k); return v?(uint32_t)atoi(v):def; };
    BoidParams params;
    params.dt = 1.0f; // treat velocities in px/frame
    params.halfW=halfW; params.halfH=halfH; params.halfZ=halfZ; params.margin=margin; params.kIn=kIn; params.kFric=kFric;
    // Recommended defaults for ~600 points on 1280x720
    params.sepRadius = envf("SEP_RADIUS", 25.0f);
    params.aliRadius = envf("ALI_RADIUS", 120.0f);
    params.cohRadius = envf("COH_RADIUS", 200.0f);
    params.sepWeight = envf("SEP_WEIGHT", 1.5f);
    params.aliWeight = envf("ALI_WEIGHT", 0.8f);
    params.cohWeight = envf("COH_WEIGHT", 0.5f);
    params.centerPull = envf("CENTER_PULL", 0.01f);
    params.driftAmp   = envf("DRIFT_AMP", 0.20f);
    params.maxSpeed   = envf("MAX_SPEED", 3.0f);
    params.maxForce   = envf("MAX_FORCE", 0.06f);
    uint32_t strideEnv = envi("NEIGHBOR_STRIDE", 0);
    params.stride     = (strideEnv>0? strideEnv : (COUNT<=2000? 1u : 4u));
    params.time       = 0.0f;
    params.count      = COUNT;
    id<MTLBuffer> paramBuf = [device newBufferWithBytes:&params length:sizeof(BoidParams) options:MTLResourceStorageModeShared];

    // UDP socket
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    if (sock < 0) { perror("socket"); return 1; }
    struct sockaddr_in addr{}; addr.sin_family = AF_INET; addr.sin_port = htons(PORT); inet_aton(HOST, &addr.sin_addr);

    uint32_t frame = 0;
    uint32_t session = arc4random();
    const useconds_t us = (useconds_t)(1000000.0 / FPS);
    NSLog(@"[metal] sending %u points to %s:%d @ %.1f fps", COUNT, HOST, PORT, FPS);

    bool flip = false;
    while (true) {
      @autoreleasepool {
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
        [enc setComputePipelineState:pso];
        id<MTLBuffer> inPos = flip ? posB : posA;
        id<MTLBuffer> outPos = flip ? posA : posB;
        id<MTLBuffer> inVel = flip ? velB : velA;
        id<MTLBuffer> outVel = flip ? velA : velB;
        [enc setBuffer:inPos offset:0 atIndex:0]; // inPos (read-only)
        [enc setBuffer:outPos offset:0 atIndex:1]; // outPos (write)
        [enc setBuffer:inVel offset:0 atIndex:2]; // inVel (read-only)
        [enc setBuffer:outVel offset:0 atIndex:3]; // outVel (write)
        [enc setBuffer:paramBuf offset:0 atIndex:4];
        MTLSize grid = MTLSizeMake(COUNT, 1, 1);
        NSUInteger wgs = pso.maxTotalThreadsPerThreadgroup;
        if (wgs > 256) wgs = 256;
        MTLSize tg = MTLSizeMake(wgs, 1, 1);
        [enc dispatchThreads:grid threadsPerThreadgroup:tg];
        [enc endEncoding];
        [cb commit];
        [cb waitUntilCompleted];

        // bump time
        params.time += params.dt;
        memcpy(paramBuf.contents, &params, sizeof(BoidParams));
        // Shared storage: CPU writes visible to GPU without explicit sync

        // Build packet(s): frame-chunked (FCP3)
        // Respect OS UDP datagram limits (macOS loopback ~9KB). Allow override via MAX_BYTES.
        uint32_t maxBytes = getenv("MAX_BYTES") ? (uint32_t)atoi(getenv("MAX_BYTES")) : 8000u;
        uint32_t headerSize = 40u; // FCP3
        uint32_t maxPtsByBytes = (maxBytes > headerSize) ? (maxBytes - headerSize) / 12u : 0u;
        if (maxPtsByBytes == 0) maxPtsByBytes = 1;
        uint32_t chunks = (COUNT + maxPtsByBytes - 1u) / maxPtsByBytes;
        uint32_t thisFrameId = frame++;
        for (uint32_t cidx = 0; cidx < chunks; ++cidx) {
          uint32_t startIndex = cidx * maxPtsByBytes;
          uint32_t remain = COUNT - startIndex;
          uint32_t sendCount = remain < maxPtsByBytes ? remain : maxPtsByBytes;
          size_t header = headerSize; // magic,version,session,frame,total,start,count,chunkIndex(u16),chunkCount(u16),checksum
          size_t payload = sizeof(float)*3*sendCount;
          size_t total = header + payload;
          NSMutableData* packet = [NSMutableData dataWithLength:total];
          uint8_t* bytes = (uint8_t*)packet.mutableBytes;
          uint32_t* u32 = (uint32_t*)bytes;
          u32[0] = MAGIC_FCP3; // magic
          u32[1] = 3;          // version
          u32[2] = session;    // sessionId
          u32[3] = thisFrameId; // frameId
          u32[4] = COUNT;       // totalCount
          u32[5] = startIndex;  // startIndex
          u32[6] = sendCount;   // countInChunk
          uint16_t* u16 = (uint16_t*)(bytes + 28);
          u16[0] = (uint16_t)cidx;   // chunkIndex
          u16[1] = (uint16_t)chunks; // chunkCount
          uint32_t* checksumPtr = (uint32_t*)(bytes + 32);
          *checksumPtr = 0u; // fill later

          // Optional CPU pattern
          bool cpuPattern = false;
          const char* pat = getenv("SEND_CPU_PATTERN");
          if (pat) {
            if (strcmp(pat, "1") == 0 || strcasecmp(pat, "true") == 0 || strcasecmp(pat, "on") == 0) {
              cpuPattern = true;
            }
          }
          if (cpuPattern && thisFrameId % (uint32_t)FPS == 0 && cidx==0) {
            NSLog(@"[metal] CPU pattern mode ON");
          }
          if (cpuPattern) {
            float t = (float)thisFrameId * (2.0f * M_PI / 600.0f);
            float* out = (float*)(bytes+headerSize);
            for (uint32_t i=0;i<sendCount;i++) {
              uint32_t gi = startIndex + i;
              float a = (gi * 137 % 360) * (M_PI/180.0f);
              out[3*i+0] = halfW * 0.9f * cosf(a + t);
              out[3*i+1] = halfH * 0.9f * sinf(a + t);
              out[3*i+2] = sinf(t + gi*0.01f) * halfZ * 0.4f;
            }
          } else {
            id<MTLBuffer> sendPos = outPos;
            float* src = (float*)sendPos.contents;
            memcpy(bytes+headerSize, src + 3*startIndex, payload);
          }
          // Compute simple checksum (xor of u32 payload)
          uint32_t sum = 0u;
          uint32_t* pl = (uint32_t*)(bytes + headerSize);
          for (size_t qi=0; qi< (payload/4); ++qi) sum ^= pl[qi];
          *checksumPtr = sum;
          sendto(sock, packet.bytes, packet.length, 0, (struct sockaddr*)&addr, sizeof(addr));
        }

        // Periodic debug: average speed magnitude (approx) every ~1s
        if (frame % (uint32_t)FPS == 0) {
          float s=0.0f; uint32_t n= (COUNT<2000? COUNT: 2000); // sample up to 2k
          float* vptr = (float*)(flip ? velA.contents : velB.contents);
          for (uint32_t i=0;i<n;i++) {
            float vx=vptr[3*i+0], vy=vptr[3*i+1], vz=vptr[3*i+2];
            s += sqrtf(vx*vx+vy*vy+vz*vz);
          }
          NSLog(@"[metal] avg speed=%.3f (sample n=%u, stride=%u)", s/(float)n, params.stride);
        }

        // Swap buffers for next iteration
        flip = !flip;
      }
      usleep(us);
    }
  }
  return 0;
}
