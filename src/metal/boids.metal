// Boids compute kernel (Metal / MSL)
// Updates positions and velocities using simple boids rules.

#include <metal_stdlib>
using namespace metal;

struct Params {
    uint  boidCount;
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
    uint  frame;
    float crowdThreshold;   // neighbor count threshold to consider overcrowded
    float crowdSepBoost;    // extra separation multiplier when crowded
    float crowdPushWeight;  // outward push away from local centroid when crowded
    float lateralAvoidWeight; // lateral steer to avoid head-on sticking
    float avoidClusterWeight; // push away when moving toward cluster centroid
    // Grid params (used by boids_update_grid)
    uint  gridWidth;
    uint  gridHeight;
    float cellSize;
};

kernel void boids_update(
    const device float2 *inPositions   [[ buffer(0) ]],
    const device float2 *inVelocities  [[ buffer(1) ]],
    device float2 *outPositions        [[ buffer(2) ]],
    device float2 *outVelocities       [[ buffer(3) ]],
    constant Params &params            [[ buffer(4) ]],
    uint id                            [[ thread_position_in_grid ]])
{
    if (id >= params.boidCount) return;

    const uint N = params.boidCount;
    float2 pos_i = inPositions[id];
    float2 vel_i = inVelocities[id];

    float2 sumVelAlign = float2(0.0);
    float2 sumPosCoh = float2(0.0);
    float2 sepAcc = float2(0.0);
    uint   count = 0u;

    float neighborR2 = params.neighborRadius * params.neighborRadius;
    float separationR2 = params.separationRadius * params.separationRadius;
    float alignR2 = (params.alignRadius > 0.0f ? params.alignRadius : params.neighborRadius);
    alignR2 *= alignR2;
    float cohesionR2 = (params.cohesionRadius > 0.0f ? params.cohesionRadius : params.neighborRadius);
    cohesionR2 *= cohesionR2;

    // Naive O(N^2) neighborhood; fine for demo sizes
    for (uint j = 0; j < N; ++j) {
        if (j == id) continue;
        float2 pj = inPositions[j];
        float2 dv = pj - pos_i;
        float dist2 = dot(dv, dv);
        if (dist2 < neighborR2) {
            count++;
        }
        if (dist2 < alignR2) {
            sumVelAlign += inVelocities[j];
        }
        if (dist2 < cohesionR2) {
            sumPosCoh += pj;
        }
        if (dist2 < separationR2 && dist2 > 0.0f) {
            float invd = rsqrt(max(dist2, 1e-6f));
            float2 dir = dv * invd;
            // Stronger repulsion when very close: scale ~ 1/d^2
            sepAcc -= dir * (invd);
        }
    }

    float2 align = float2(0.0);
    float2 cohesion = float2(0.0);
    float crowd = 0.0f;
    if (count > 0u) {
        float invCount = 1.0f / float(max(count, 1u));
        float2 avgVel = sumVelAlign * invCount;
        float2 avgPos = sumPosCoh * invCount;
        align = avgVel - vel_i;
        cohesion = avgPos - pos_i;

        // Overcrowding factor based on neighbor count vs threshold
        float th = max(params.crowdThreshold, 1.0f);
        crowd = max((float(count) - th) / th, 0.0f);
        // Add outward push away from local centroid when crowded
        if (crowd > 0.0f) {
            float2 away = pos_i - avgPos;
            float len = length(away);
            if (len > 1e-6f) {
                cohesion += normalize(away) * (params.crowdPushWeight * crowd);
            }
        }

        // (reverted) no lateral avoid; keep simple anti-crowding only
    }

    // Small per-boid wander to avoid over-convergence
    float r = fract(sin((float(id) * 12.9898f + float(params.frame) * 78.233f)) * 43758.5453f);
    float ang = r * 6.2831853f;
    float2 wander = float2(cos(ang), sin(ang)) * params.wanderWeight;

    // Amplify separation when crowded; damp cohesion slightly
    float sepW = params.separationWeight * (1.0f + params.crowdSepBoost * crowd);
    float cohW = params.cohesionWeight * (1.0f - 0.5f * crowd);
    float2 v = vel_i
        + params.alignWeight * align
        + cohW * cohesion
        + sepW * sepAcc
        + wander;

    // Limit speed
    float speed = length(v);
    if (speed > params.maxSpeed) {
        v = normalize(v) * params.maxSpeed;
    }
    if (speed < params.minSpeed) {
        v = normalize(v) * params.minSpeed;
    }

    float2 p = pos_i + v * params.dt;

    // Wrap around screen bounds
    if (p.x < 0.0f) p.x += params.width;
    if (p.y < 0.0f) p.y += params.height;
    if (p.x >= params.width) p.x -= params.width;
    if (p.y >= params.height) p.y -= params.height;

    outPositions[id] = p;
    outVelocities[id] = v;
}

// Grid-based neighbor kernel: iterates adjacent 3x3 cells
kernel void boids_update_grid(
    const device float2 *inPositions   [[ buffer(0) ]],
    const device float2 *inVelocities  [[ buffer(1) ]],
    device float2 *outPositions        [[ buffer(2) ]],
    device float2 *outVelocities       [[ buffer(3) ]],
    constant Params &params            [[ buffer(4) ]],
    const device uint *sortedIndices   [[ buffer(5) ]],
    const device int *cellStart        [[ buffer(6) ]],
    const device int *cellEnd          [[ buffer(7) ]],
    uint id                            [[ thread_position_in_grid ]])
{
    if (id >= params.boidCount) return;

    float2 pos_i = inPositions[id];
    float2 vel_i = inVelocities[id];

    float2 sumVel = float2(0.0);
    float2 sumPos = float2(0.0);
    float2 sepAcc = float2(0.0);
    uint   count = 0u;

    float neighborR2 = params.neighborRadius * params.neighborRadius;
    float separationR2 = params.separationRadius * params.separationRadius;

    int cx = clamp(int(floor(pos_i.x / params.cellSize)), 0, int(params.gridWidth) - 1);
    int cy = clamp(int(floor(pos_i.y / params.cellSize)), 0, int(params.gridHeight) - 1);

    for (int oy = -1; oy <= 1; ++oy) {
        int yy = (cy + oy + int(params.gridHeight)) % int(params.gridHeight);
        for (int ox = -1; ox <= 1; ++ox) {
            int xx = (cx + ox + int(params.gridWidth)) % int(params.gridWidth);
            uint cellKey = uint(yy) * params.gridWidth + uint(xx);
            int s = cellStart[cellKey];
            if (s < 0) continue;
            int e = cellEnd[cellKey];
            for (int k = s; k <= e; ++k) {
                uint j = sortedIndices[k];
                if (j == id) continue;
                float2 pj = inPositions[j];
                float2 dv = pj - pos_i;
                float dist2 = dot(dv, dv);
                if (dist2 < neighborR2) {
                    sumVel += inVelocities[j];
                    sumPos += pj;
                    count++;
                }
                if (dist2 < separationR2 && dist2 > 0.0f) {
                    float invd = rsqrt(max(dist2, 1e-6f));
                    sepAcc -= dv * (invd * invd);
                }
            }
        }
    }

    float2 align = float2(0.0);
    float2 cohesion = float2(0.0);
    float crowd = 0.0f;
    if (count > 0u) {
        float invCount = 1.0f / float(count);
        float2 avgVel = sumVel * invCount;
        float2 avgPos = sumPos * invCount;
        align = avgVel - vel_i;
        cohesion = avgPos - pos_i;
        float th = max(params.crowdThreshold, 1.0f);
        crowd = max((float(count) - th) / th, 0.0f);
        if (crowd > 0.0f) {
            float2 away = pos_i - avgPos;
            float len = length(away);
            if (len > 1e-6f) {
                cohesion += normalize(away) * (params.crowdPushWeight * crowd);
            }
        }
    }

    float r = fract(sin((float(id) * 12.9898f + float(params.frame) * 78.233f)) * 43758.5453f);
    float ang = r * 6.2831853f;
    float2 wander = float2(cos(ang), sin(ang)) * params.wanderWeight;

    float sepW = params.separationWeight * (1.0f + params.crowdSepBoost * crowd);
    float cohW = params.cohesionWeight * (1.0f - 0.5f * crowd);
    float2 v = vel_i + params.alignWeight * align + cohW * cohesion + sepW * sepAcc + wander;

    float speed = length(v);
    if (speed > params.maxSpeed) v = normalize(v) * params.maxSpeed;
    if (speed < params.minSpeed) v = normalize(v) * params.minSpeed;

    float2 p = pos_i + v * params.dt;
    if (p.x < 0.0f) p.x += params.width;
    if (p.y < 0.0f) p.y += params.height;
    if (p.x >= params.width) p.x -= params.width;
    if (p.y >= params.height) p.y -= params.height;

    outPositions[id] = p;
    outVelocities[id] = v;
}
