// Minimal Objective-C++ runner for the Metal boids kernel.
// Builds a compute pipeline, updates boids, streams positions per frame to stdout.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <simd/simd.h>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <string>

typedef struct {
    uint32_t boidCount;
    float width;
    float height;
    float neighborRadius;
    float separationRadius;
    float alignRadius;
    float cohesionRadius;
    float alignWeight;
    float cohesionWeight;
    float separationWeight;
    float maxSpeed;
    float dt;
    float minSpeed;
    float wanderWeight;
    uint32_t frame;
    float crowdThreshold;
    float crowdSepBoost;
    float crowdPushWeight;
    float lateralAvoidWeight;
    float avoidClusterWeight;
    // Grid params
    uint32_t gridWidth;
    uint32_t gridHeight;
    float cellSize;
} Params;

static uint32_t getEnvU32(const char* key, uint32_t defVal) {
    const char* v = getenv(key);
    if (!v) return defVal;
    char* end = nullptr;
    unsigned long x = strtoul(v, &end, 10);
    if (end == v) return defVal;
    return (uint32_t)x;
}

static float getEnvF32(const char* key, float defVal) {
    const char* v = getenv(key);
    if (!v) return defVal;
    char* end = nullptr;
    float x = strtof(v, &end);
    if (end == v) return defVal;
    return x;
}

int main(int argc, const char* argv[]) {
    @autoreleasepool {
        // Args
        std::string metallibPath = "build/boids.metallib";
        uint32_t count = 512;
        float width = 960.0f;
        float height = 640.0f;
        // Parse trivial args
        for (int i = 1; i < argc; ++i) {
            std::string a(argv[i]);
            if ((a == "--metallib" || a == "-l") && i + 1 < argc) {
                metallibPath = argv[++i];
            } else if ((a == "--count" || a == "-n") && i + 1 < argc) {
                count = (uint32_t)strtoul(argv[++i], nullptr, 10);
            } else if (a == "--width" && i + 1 < argc) {
                width = strtof(argv[++i], nullptr);
            } else if (a == "--height" && i + 1 < argc) {
                height = strtof(argv[++i], nullptr);
            }
        }
        // Env overrides
        count = getEnvU32("FC_BOID_COUNT", count);
        width = getEnvF32("FC_WIDTH", width);
        height = getEnvF32("FC_HEIGHT", height);

        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            fprintf(stderr, "No Metal device available.\n");
            return 1;
        }
        id<MTLLibrary> library = nil;
        NSError* err = nil;
        NSString* path = [NSString stringWithUTF8String:metallibPath.c_str()];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
            fprintf(stderr, "Metallib not found at %s\n", metallibPath.c_str());
            return 2;
        }
        library = [device newLibraryWithFile:path error:&err];
        if (!library || err) {
            fprintf(stderr, "Failed to load metallib: %s\n", err.localizedDescription.UTF8String);
            return 3;
        }
        id<MTLFunction> fn = [library newFunctionWithName:@"boids_update_grid"];
        if (!fn) {
            fprintf(stderr, "Function 'boids_update_grid' not found in metallib.\n");
            return 4;
        }
        NSError* perr = nil;
        id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:fn error:&perr];
        if (!pipeline || perr) {
            fprintf(stderr, "Failed to create pipeline: %s\n", perr.localizedDescription.UTF8String);
            return 5;
        }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        if (!queue) {
            fprintf(stderr, "Failed to create command queue.\n");
            return 6;
        }

        // Buffers (double-buffered positions/velocities)
        size_t bufFloats = (size_t)count * 2; // float2 per boid
        size_t bufBytes = bufFloats * sizeof(float);
        id<MTLBuffer> posA = [device newBufferWithLength:bufBytes options:MTLResourceStorageModeShared];
        id<MTLBuffer> posB = [device newBufferWithLength:bufBytes options:MTLResourceStorageModeShared];
        id<MTLBuffer> velA = [device newBufferWithLength:bufBytes options:MTLResourceStorageModeShared];
        id<MTLBuffer> velB = [device newBufferWithLength:bufBytes options:MTLResourceStorageModeShared];
        if (!posA || !posB || !velA || !velB) {
            fprintf(stderr, "Failed to allocate buffers.\n");
            return 7;
        }

        // Initialize
        {
            float* p = (float*)posA.contents;
            float* v = (float*)velA.contents;
            for (uint32_t i = 0; i < count; ++i) {
                float rx = (float)arc4random() / (float)UINT32_MAX;
                float ry = (float)arc4random() / (float)UINT32_MAX;
                p[2*i + 0] = rx * width;
                p[2*i + 1] = ry * height;
                float angle = ((float)arc4random() / (float)UINT32_MAX) * 6.2831853f;
                v[2*i + 0] = cosf(angle) * 1.0f;
                v[2*i + 1] = sinf(angle) * 1.0f;
            }
            // Make sure other buffers have some contents too
            memcpy(posB.contents, posA.contents, bufBytes);
            memcpy(velB.contents, velA.contents, bufBytes);
        }

        Params params;
        params.boidCount = count;
        params.width = width;
        params.height = height;
        params.neighborRadius = getEnvF32("FC_NEIGHBOR_RADIUS", 48.0f);
        params.separationRadius = getEnvF32("FC_SEPARATION_RADIUS", 18.0f);
        params.alignRadius = getEnvF32("FC_ALIGN_RADIUS", params.neighborRadius);
        params.cohesionRadius = getEnvF32("FC_COHESION_RADIUS", params.neighborRadius);
        params.alignWeight = getEnvF32("FC_ALIGN_WEIGHT", 0.05f);
        params.cohesionWeight = getEnvF32("FC_COHESION_WEIGHT", 0.01f);
        params.separationWeight = getEnvF32("FC_SEPARATION_WEIGHT", 0.15f);
        params.maxSpeed = getEnvF32("FC_MAX_SPEED", 2.5f);
        params.dt = getEnvF32("FC_DT", 1.0f);
        params.minSpeed = getEnvF32("FC_MIN_SPEED", 0.5f);
        params.wanderWeight = getEnvF32("FC_WANDER_WEIGHT", 0.03f);
        params.frame = 0u;
        params.crowdThreshold = getEnvF32("FC_CROWD_THRESHOLD", 12.0f);
        params.crowdSepBoost = getEnvF32("FC_CROWD_SEP_BOOST", 2.0f);
        params.crowdPushWeight = getEnvF32("FC_CROWD_PUSH_WEIGHT", 0.06f);
        params.lateralAvoidWeight = getEnvF32("FC_LATERAL_AVOID_WEIGHT", 0.0f);
        params.avoidClusterWeight = getEnvF32("FC_AVOID_CLUSTER_WEIGHT", 0.0f);

        // Grid buffers (sized from neighbor radius)
        params.cellSize = params.neighborRadius;
        params.gridWidth = (uint32_t)ceilf(params.width / params.cellSize);
        params.gridHeight = (uint32_t)ceilf(params.height / params.cellSize);
        uint32_t cellCount = params.gridWidth * params.gridHeight;

        id<MTLBuffer> paramsBuf = [device newBufferWithBytes:&params length:sizeof(Params) options:MTLResourceStorageModeShared];
        id<MTLBuffer> sortedIdxBuf = [device newBufferWithLength:count * sizeof(uint32_t) options:MTLResourceStorageModeShared];
        id<MTLBuffer> cellStartBuf = [device newBufferWithLength:cellCount * sizeof(int32_t) options:MTLResourceStorageModeShared];
        id<MTLBuffer> cellEndBuf = [device newBufferWithLength:cellCount * sizeof(int32_t) options:MTLResourceStorageModeShared];
        if (!sortedIdxBuf || !cellStartBuf || !cellEndBuf) {
            fprintf(stderr, "Failed to allocate grid buffers.\n");
            return 8;
        }

        bool useAB = true;
        uint64_t frame = 0;
        uint32_t outputEvery = getEnvU32("FC_OUTPUT_EVERY", 1);

        // Print header once
        printf("boids_metal v1\n");
        fflush(stdout);

        // Temp CPU grid containers
        std::vector<std::pair<uint32_t,uint32_t>> pairs;
        pairs.reserve(count);
        std::vector<int32_t> cstart(params.gridWidth * params.gridHeight);
        std::vector<int32_t> cend(params.gridWidth * params.gridHeight);

        while (true) {
            // Update dynamic params
            params.frame = (uint32_t)(frame & 0xffffffffu);
            memcpy(paramsBuf.contents, &params, sizeof(Params));

            id<MTLCommandBuffer> cb = [queue commandBuffer];
            id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
            [enc setComputePipelineState:pipeline];
            // Build CPU uniform grid from source positions
            const float* srcPos = (const float*)(useAB ? posA.contents : posB.contents);
            std::fill(cstart.begin(), cstart.end(), -1);
            std::fill(cend.begin(), cend.end(), -1);
            pairs.clear(); pairs.resize(count);
            for (uint32_t i = 0; i < count; ++i) {
                float x = srcPos[2*i + 0];
                float y = srcPos[2*i + 1];
                int cx = (int)floorf(x / params.cellSize); if (cx < 0) cx = 0; if ((uint32_t)cx >= params.gridWidth) cx = params.gridWidth - 1;
                int cy = (int)floorf(y / params.cellSize); if (cy < 0) cy = 0; if ((uint32_t)cy >= params.gridHeight) cy = params.gridHeight - 1;
                uint32_t key = (uint32_t)cy * params.gridWidth + (uint32_t)cx;
                pairs[i].first = key; pairs[i].second = i;
            }
            std::sort(pairs.begin(), pairs.end(), [](const auto& a, const auto& b){ return a.first < b.first; });
            // Upload sorted indices
            uint32_t* sorted = (uint32_t*)sortedIdxBuf.contents;
            for (uint32_t i = 0; i < count; ++i) sorted[i] = pairs[i].second;
            // Build cell start/end
            for (uint32_t i = 0; i < count; ++i) {
                uint32_t key = pairs[i].first;
                if (i == 0 || key != pairs[i-1].first) cstart[key] = (int32_t)i;
                if (i == count-1 || key != pairs[i+1].first) cend[key] = (int32_t)i;
            }
            memcpy(cellStartBuf.contents, cstart.data(), cstart.size() * sizeof(int32_t));
            memcpy(cellEndBuf.contents, cend.data(), cend.size() * sizeof(int32_t));

            if (useAB) {
                [enc setBuffer:posA offset:0 atIndex:0];
                [enc setBuffer:velA offset:0 atIndex:1];
                [enc setBuffer:posB offset:0 atIndex:2];
                [enc setBuffer:velB offset:0 atIndex:3];
            } else {
                [enc setBuffer:posB offset:0 atIndex:0];
                [enc setBuffer:velB offset:0 atIndex:1];
                [enc setBuffer:posA offset:0 atIndex:2];
                [enc setBuffer:velA offset:0 atIndex:3];
            }
            [enc setBuffer:paramsBuf offset:0 atIndex:4];
            [enc setBuffer:sortedIdxBuf offset:0 atIndex:5];
            [enc setBuffer:cellStartBuf offset:0 atIndex:6];
            [enc setBuffer:cellEndBuf offset:0 atIndex:7];

            MTLSize grid = MTLSizeMake(params.boidCount, 1, 1);
            NSUInteger wgs = MIN(256, pipeline.maxTotalThreadsPerThreadgroup);
            if (wgs == 0) wgs = 64;
            MTLSize tgs = MTLSizeMake(wgs, 1, 1);
            if ([enc respondsToSelector:@selector(dispatchThreads:threadsPerThreadgroup:)]) {
                [enc dispatchThreads:grid threadsPerThreadgroup:tgs];
            } else {
                NSUInteger groups = (params.boidCount + wgs - 1) / wgs;
                [enc dispatchThreadgroups:MTLSizeMake(groups, 1, 1) threadsPerThreadgroup:tgs];
            }
            [enc endEncoding];
            [cb commit];
            [cb waitUntilCompleted];

            // Output throttling
            if (outputEvery == 0) outputEvery = 1;
            if ((frame % outputEvery) == 0) {
                const float* out = (const float*)(useAB ? posB.contents : posA.contents);
                printf("frame %llu %u\n", (unsigned long long)frame, params.boidCount);
                for (uint32_t i = 0; i < params.boidCount; ++i) {
                    float x = out[2*i + 0];
                    float y = out[2*i + 1];
                    printf("%0.3f %0.3f", x, y);
                    if (i + 1 < params.boidCount) putchar(' ');
                }
                putchar('\n');
                fflush(stdout);
            }

            useAB = !useAB;
            frame++;
            // Target ~60 FPS
            usleep(16000);
        }
    }
    return 0;
}
