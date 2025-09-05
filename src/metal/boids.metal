#include <metal_stdlib>
using namespace metal;

struct Params {
    uint count;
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
    float minSpeed;
    float dt;
    float wanderWeight;
};

kernel void updateBoids(device float2* positions         [[buffer(0)]],
                        device float2* velocities        [[buffer(1)]],
                        constant Params& params          [[buffer(2)]],
                        constant uint& count             [[buffer(3)]],
                        constant float& dt               [[buffer(4)]],
                        constant float& minSpeed         [[buffer(5)]],
                        constant float& maxSpeed         [[buffer(6)]],
                        constant float& time             [[buffer(7)]],
                        uint3 tid                        [[thread_position_in_grid]]) {
    uint id = tid.x;
    if (id >= count) return;

    float2 pos = positions[id];
    float2 vel = velocities[id];

#ifdef SIMPLE
    // Debug: simple constant velocity to verify GPU writes and IPC
    vel = float2(1.0, 0.5);
    pos += vel * dt;
#else

    // Accumulators
    float2 align = float2(0.0);
    float2 cohesion = float2(0.0);
    float2 separation = float2(0.0);
    uint nAlign = 0;
    uint nCohesion = 0;
    uint nSeparation = 0;

    // Naive neighbor loop (O(n)).
    for (uint j = 0; j < count; ++j) {
        if (j == id) continue;
        float2 otherPos = positions[j];
        // Toroidal delta (shortest wrapped vector)
        float2 d = otherPos - pos;
        if (d.x >  0.5f * params.width)  d.x -= params.width;
        if (d.x < -0.5f * params.width)  d.x += params.width;
        if (d.y >  0.5f * params.height) d.y -= params.height;
        if (d.y < -0.5f * params.height) d.y += params.height;
        float dist2 = dot(d, d);

        if (dist2 < params.alignRadius * params.alignRadius) {
            align += velocities[j];
            nAlign++;
        }
        if (dist2 < params.cohesionRadius * params.cohesionRadius) {
            // Use relative vector for toroidal-space centroid
            cohesion += d;
            nCohesion++;
        }
        if (dist2 < params.separationRadius * params.separationRadius) {
            // inverse-distance weighting for stronger push when close
            float inv = rsqrt(max(dist2, 1e-4));
            separation -= normalize(d) * inv;
            nSeparation++;
        }
    }

    float2 accel = float2(0.0);
    if (nAlign > 0) {
        float2 avgVel = align / float(nAlign);
        accel += (normalize(avgVel + float2(1e-5)) * params.maxSpeed - vel) * params.alignWeight;
    }
    if (nCohesion > 0) {
        // Cohesion towards local toroidal centroid (relative)
        float2 toCenter = (cohesion / float(nCohesion));
        if (all(isfinite(toCenter)) && any(toCenter != float2(0.0))) {
            accel += normalize(toCenter) * params.cohesionWeight;
        }
    }
    if (nSeparation > 0) {
        accel += separation * params.separationWeight;
    }

    // No soft bounds when using wrap; toroidal domain has no edges

    // Unbiased wander: per-boid rotating unit vector (zero-mean over time)
    float phi = time * 0.9f + float(id) * 12.9898f;
    float2 wander = float2(cos(phi), sin(phi));
    accel += wander * params.wanderWeight;

    // Integrate
    vel += accel * dt;

    // Clamp speed
    float speed = length(vel);
    if (speed > maxSpeed) {
        vel = normalize(vel) * maxSpeed;
    } else if (speed < params.minSpeed) {
        vel = normalize(vel + float2(1e-5)) * minSpeed;
    }

    pos += vel * dt;

    // Wrap bounds (torus)
    if (pos.x < 0.0) pos.x += params.width;
    if (pos.x >= params.width) pos.x -= params.width;
    if (pos.y < 0.0) pos.y += params.height;
    if (pos.y >= params.height) pos.y -= params.height;

#endif
    // Write-back (both SIMPLE and full paths)
    positions[id] = pos;
    velocities[id] = vel;
}
