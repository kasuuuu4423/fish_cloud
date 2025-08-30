#include <metal_stdlib>
using namespace metal;

struct BoidParams {
    float dt;
    float halfW, halfH, halfZ;
    float margin, kIn, kFric;
    float sepRadius, aliRadius, cohRadius;
    float sepWeight, aliWeight, cohWeight;
    float centerPull, driftAmp;
    float maxSpeed, maxForce;
    uint  stride; // neighbor sampling stride
    float time;
    uint  count; // total boids
};

inline float3 limit_vec(float3 v, float maxV) {
    float m2 = dot(v, v);
    if (m2 > maxV*maxV) {
        float inv = rsqrt(m2) * maxV;
        v *= inv;
    }
    return v;
}

inline float3 safe_norm(float3 v) {
    float m2 = dot(v,v);
    if (m2 > 1e-8f) return v * rsqrt(m2);
    return float3(0.0);
}

kernel void update_boids(const device float3* inPos [[buffer(0)]],
                         device float3* outPos [[buffer(1)]],
                         const device float3* inVel [[buffer(2)]],
                         device float3* outVel [[buffer(3)]],
                         constant BoidParams& P [[buffer(4)]],
                         uint gid [[thread_position_in_grid]],
                         uint tid [[thread_index_in_threadgroup]],
                         uint tgSize [[threads_per_threadgroup]]) {
    // Shared tiles
    threadgroup float3 tilePos[256];
    threadgroup float3 tileVel[256];

    float3 p = inPos[gid];
    float3 v = inVel[gid];

    float3 sep = float3(0.0);
    float3 ali = float3(0.0);
    float3 coh = float3(0.0);
    uint cntAli = 0u, cntCoh = 0u;

    // Tile over the whole array
    uint N = P.count;
    uint W = min((uint)tgSize, 256u);
    uint tiles = (N + W - 1u) / W;
    uint stride = max(P.stride, 1u);
    for (uint t = 0u; t < tiles; t++) {
        uint j = t*W + tid;
        if (j < N) {
            tilePos[tid] = inPos[j];
            tileVel[tid] = inVel[j];
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        // Iterate this tile with sampling stride
        uint tileCount = min(W, N - t*W);
        for (uint k = 0u; k < tileCount; k += stride) {
            uint globalJ = t*W + k;
            if (globalJ == gid) continue;
            float3 op = tilePos[k];
            float3 ov = tileVel[k];
            float3 d = op - p;
            float dist2 = dot(d,d);
            if (dist2 < 1e-6f) continue;
            float dist = sqrt(dist2);
            if (dist < P.sepRadius) {
                sep -= safe_norm(d) / max(dist, 1e-3f);
            }
            if (dist < P.aliRadius) {
                ali += ov; cntAli++;
            }
            if (dist < P.cohRadius) {
                coh += op; cntCoh++;
            }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }

    if (cntAli > 0u) {
        ali /= (float)cntAli;
        ali = limit_vec(ali, P.maxSpeed) - v;
        ali = limit_vec(ali, P.maxForce) * P.aliWeight;
    }
    if (cntCoh > 0u) {
        coh /= (float)cntCoh;
        float3 desired = limit_vec(coh - p, P.maxSpeed);
        coh = limit_vec(desired - v, P.maxForce) * P.cohWeight;
    }
    if (any(isfinite(sep))) {
        float3 desired = limit_vec(sep, P.maxSpeed);
        sep = limit_vec(desired - v, P.maxForce) * P.sepWeight;
    }

    // Center pull and simple drift
    float3 center = limit_vec(-p, P.maxForce) * P.centerPull;
    float t = P.time * 0.5f;
    float3 drift = float3(sin((p.x+tid)*0.004f + t), sin((p.y+gid)*0.004f + t*1.37f), sin((p.z+gid)*0.004f + t*2.13f)) * P.driftAmp;

    float3 acc = sep + ali + coh + center + drift;
    // Small jitter to break symmetry and avoid ring lock-in
    float h = fract(sin((P.time*0.37f + (float)gid)*12.9898f)*43758.5453f);
    float3 jitter = (float3(h, fract(h*1.2154f), fract(h*1.943f)) - 0.5f) * (P.driftAmp * 0.1f);
    acc += jitter;
    acc = limit_vec(acc, P.maxForce);
    v = limit_vec(v + acc, P.maxSpeed);

    // Soft rectangular boundary in X/Y, soft in Z (same as before)
    float overX = fabs(p.x) - (P.halfW - P.margin);
    if (overX > 0) v.x += (-sign(p.x)) * P.kIn * (overX / P.margin);
    float overY = fabs(p.y) - (P.halfH - P.margin);
    if (overY > 0) v.y += (-sign(p.y)) * P.kIn * (overY / P.margin);
    float overZ = fabs(p.z) - (P.halfZ - P.margin);
    if (overZ > 0) v.z += (-sign(p.z)) * 0.5 * P.kIn * (overZ / P.margin);
    float proxX = clamp((fabs(p.x) - (P.halfW - P.margin*1.2f)) / (P.margin*0.8f), 0.0f, 1.0f);
    float proxY = clamp((fabs(p.y) - (P.halfH - P.margin*1.2f)) / (P.margin*0.8f), 0.0f, 1.0f);
    v.x += -v.x * P.kFric * proxX;
    v.y += -v.y * P.kFric * proxY;

    // Integrate
    p += v * P.dt;
    if (p.z > P.halfZ) p.z = -P.halfZ; else if (p.z < -P.halfZ) p.z = P.halfZ;

    outPos[gid] = p;
    outVel[gid] = v;
}
