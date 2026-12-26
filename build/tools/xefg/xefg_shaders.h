// SPDX-License-Identifier: MIT
// The compute shaders of xefg-worker.exe (Shader Model 5.1, compiled when it
// starts by Windows' own d3dcompiler_47.dll): YUV to RGB and back, and the
// optical flow XeSS-FG wants for motion vectors. The flow is a dense inverse
// search from coarse to fine, on any vendor's card and without wave
// operations: 8x8 patches every 4 pixels, each started from what the coarser
// level found around it, then moved by Lucas-Kanade steps to fractions of a
// pixel. Patches are compared without their mean, so a flash doesn't move them.
#pragma once

inline constexpr char kShaders[] = R"HLSL(
cbuffer C : register(b0) {
  uint W, H, cW, cH;
  uint yStride, uvStride, subW, subH;
  uint bytes, yBytes, uvBytes, div;
  uint lw, lh, coarsest;
  float room;
  float yOff, yInv, cOff, cInv;
  float mRV, mGU, mGV, mBU;
  float kr, kg, kb, uDen;
  float vDen, yGain, cGain, maxVal;
};
ByteAddressBuffer yuv : register(t0);
RWByteAddressBuffer outBuf : register(u0);
Texture2D<float4> texA : register(t1); // the frame, or the later picture's luma
Texture2D<float4> texB : register(t2); // the earlier picture's luma
Texture2D<float4> texF : register(t3); // vectors
RWTexture2D<float4> outTex : register(u1);
SamplerState smp : register(s0);

uint fetch(uint base, uint stride, uint x, uint y) {
  uint o = base + y * stride + x * bytes;
  uint v = yuv.Load(o & ~3u) >> ((o & 3) * 8);
  return bytes == 1 ? v & 0xff : v & 0xffff;
}

/* ---------- Colour ---------- */

// The pictures XeSS gets keep room below black and above white: films go
// there (an overexposed wall at 253, with white at 235), and cut off in the
// made frames only, it flickers.
float3 pack(float3 c) { return saturate((c + room) / (1 + 2 * room)); }
float3 unpack(float3 c) { return c * (1 + 2 * room) - room; }

// A pixel of the frame in yuv, nothing cut off.
float3 frameAt(uint2 p) {
  uint2 c = min(uint2(p.x >> subW, p.y >> subH), uint2(cW, cH) - 1);
  float y = (fetch(0, yStride, p.x, p.y) - yOff) * yInv;
  float u = (fetch(yBytes, uvStride, c.x, c.y) - cOff) * cInv;
  float v = (fetch(yBytes + uvBytes, uvStride, c.x, c.y) - cOff) * cInv;
  return float3(y + mRV * v, y + mGU * u + mGV * v, y + mBU * u);
}

[numthreads(8, 8, 1)] void ToRgb(uint2 p : SV_DispatchThreadID) {
  if (p.x >= W || p.y >= H) return;
  outTex[p] = float4(pack(frameAt(p)), 1);
}

uint code(float v) { return (uint)round(clamp(v, 0, maxVal)); }

float3 rgbAt(uint x, uint y) { return unpack(texA.Load(int3(min(x, W - 1), min(y, H - 1), 0)).rgb); }

// One word of the luma plane: four samples or two.
[numthreads(8, 8, 1)] void ToY(uint2 p : SV_DispatchThreadID) {
  uint n = 4 / bytes;
  if (p.x * 4 >= yStride || p.y >= H) return;
  uint w = 0;
  for (uint i = 0; i < n; i++)
    w |= code(dot(rgbAt(p.x * n + i, p.y), float3(kr, kg, kb)) * yGain + yOff) << (i * 8 * bytes);
  outBuf.Store(p.y * yStride + p.x * 4, w);
}

[numthreads(8, 8, 1)] void ToUv(uint2 p : SV_DispatchThreadID) {
  uint n = 4 / bytes;
  if (p.x * 4 >= uvStride || p.y >= cH) return;
  uint2 w = 0;
  for (uint i = 0; i < n; i++) {
    uint2 o = uint2((p.x * n + i) << subW, p.y << subH);
    float3 c = 0;
    for (uint k = 0; k < 4; k++) c += rgbAt(o.x + ((k & 1) & subW), o.y + ((k >> 1) & subH)) * 0.25;
    float y = dot(c, float3(kr, kg, kb));
    w |= uint2(code((c.b - y) * uDen * cGain + cOff), code((c.r - y) * vDen * cGain + cOff)) << (i * 8 * bytes);
  }
  uint at = yBytes + p.y * uvStride + p.x * 4;
  outBuf.Store(at, w.x);
  outBuf.Store(at + uvBytes, w.y);
}

/* ---------- Grain ---------- */

// The mean of the 6x6 pixels around the corner c, and how far its nine parts
// are apart in luma: little on a flat, grainy surface, much at an edge.
float3 around(Texture2D<float4> t, float2 c, out float spread) {
  float3 sum = 0;
  float lo = 1, hi = 0;
  for (int i = 0; i < 9; i++) {
    float3 s = t.SampleLevel(smp, (c + 2 * int2(i % 3 - 1, i / 3 - 1)) / float2(W, H), 0).rgb;
    s = unpack(s);
    float y = dot(s, float3(kr, kg, kb));
    lo = min(lo, y);
    hi = max(hi, y);
    sum += s;
  }
  spread = hi - lo;
  return sum / 9;
}

// XeSS smooths grain and noise away. Between two film frames that have them,
// a smooth one shows as flicker on flat surfaces. So where the made picture
// (texA) and the earlier frame (texB), looked up along the vectors, agree and
// there is little to see, it gets that frame's grain in place of its own.
// Edges, and what moved too wildly to be found again, stay as XeSS made them.
// The few colours too strong even for the room get back what was cut off.
[numthreads(8, 8, 1)] void Grain(uint2 p : SV_DispatchThreadID) {
  if (p.x >= W || p.y >= H) return;
  float3 made = unpack(texA.Load(int3(p, 0)).rgb);
  float2 v = texF.SampleLevel(smp, (p + 0.5) / float2(W, H), 0).xy * float2(W, H) / float2(lw, lh);
  // Whole pixels: anything between them would smooth the grain again.
  int2 q = int2(p) + int2(round(v * 0.5));
  if (any(q < 0) || any(q >= int2(W, H))) { outTex[p] = texA.Load(int3(p, 0)); return; }
  float sm, sf;
  float3 m = around(texA, p, sm), f = around(texB, q, sf), d = abs(m - f);
  float w = (1 - smoothstep(0.010, 0.028, max(d.r, max(d.g, d.b)))) * (1 - smoothstep(0.045, 0.110, max(sm, sf)));
  float3 film = frameAt(q), kept = clamp(film, -room, 1 + room);
  made += w * ((kept - f) - (made - m));
  made += (film - kept) * smoothstep(0.03, 0.005, abs(made - kept));
  outTex[p] = float4((made + room) / (1 + 2 * room), 1);
}

/* ---------- Luma pyramid ---------- */

[numthreads(8, 8, 1)] void ToLuma(uint2 p : SV_DispatchThreadID) {
  if (p.x >= lw || p.y >= lh) return;
  float s = 0;
  for (uint y = 0; y < div; y++)
    for (uint x = 0; x < div; x++) s += fetch(0, yStride, min(p.x * div + x, W - 1), min(p.y * div + y, H - 1));
  outTex[p] = (s / (div * div) - yOff) * yInv;
}

[numthreads(8, 8, 1)] void Halve(uint2 p : SV_DispatchThreadID) {
  if (p.x >= lw || p.y >= lh) return;
  outTex[p] = texA.SampleLevel(smp, (p + 0.5) / float2(lw, lh), 0);
}

/* ---------- Optical flow: from the later picture to the earlier one ---------- */

static float I[64];
static float2 G[64];

float earlier(int2 o, uint i, float2 v) {
  return texB.SampleLevel(smp, (o + int2(i & 7, i >> 3) + 0.5 + v) / float2(lw, lh), 0).x;
}

bool inside(float2 q) { return all(q >= 0) && all(q < float2(lw, lh)); }

// How badly the patch fits where v points to. What came in over the edge has
// no place in the earlier picture: only samples inside it count, and with
// too few of them there is nothing to say.
static const float kNowhere = 1e6;
float cost(int2 o, float2 v) {
  float P[64], in_[64], m = 0, mi = 0, n = 0, s = 0;
  uint i;
  for (i = 0; i < 64; i++) {
    in_[i] = inside(o + int2(i & 7, i >> 3) + 0.5 + v) ? 1 : 0;
    P[i] = earlier(o, i, v);
    m += P[i] * in_[i];
    mi += I[i] * in_[i];
    n += in_[i];
  }
  if (n < 24) return kNowhere;
  m = (m - mi) / n;
  for (i = 0; i < 64; i++) s += abs(P[i] - m - I[i]) * in_[i];
  return s * 64 / n;
}

[numthreads(8, 8, 1)] void Search(uint2 c : SV_DispatchThreadID) {
  int2 size = int2(lw, lh), o = int2(c) * 4 - 2;
  if (any(o >= size)) return;
  float mean = 0, a = 0, b = 0, d = 0;
  float2 g0 = 0;
  uint i;
  for (i = 0; i < 64; i++) {
    int2 q = clamp(o + int2(i & 7, i >> 3), 0, size - 1);
    I[i] = texA.Load(int3(q, 0)).x;
    mean += I[i];
    G[i] = 0.5 * float2(texA.Load(int3(min(q.x + 1, size.x - 1), q.y, 0)).x - texA.Load(int3(max(q.x - 1, 0), q.y, 0)).x,
                        texA.Load(int3(q.x, min(q.y + 1, size.y - 1), 0)).x - texA.Load(int3(q.x, max(q.y - 1, 0), 0)).x);
    g0 += G[i];
  }
  mean /= 64;
  g0 /= 64;
  for (i = 0; i < 64; i++) {
    I[i] -= mean;
    G[i] -= g0;
    a += G[i].x * G[i].x;
    b += G[i].x * G[i].y;
    d += G[i].y * G[i].y;
  }

  float2 best = 0;
  float least;
  if (coarsest) {
    least = min(cost(o, 0) * 0.95, kNowhere);
    for (int y = -5; y <= 5; y++)
      for (int x = -5; x <= 5; x++) {
        float s = cost(o, float2(x, y));
        if (s < least) { least = s; best = float2(x, y); }
      }
  } else {
    // The coarser level's vector here is taken unless another is better.
    float2 uv = (o + 4) / float2(size);
    best = 2 * texF.SampleLevel(smp, uv, 0).xy;
    least = cost(o, best);
    if (least == kNowhere) { // over the edge: as what came in before it moves
      outTex[c] = float4(2 * texF.SampleLevel(smp, uv - (best + 8 * sign(best)) / float2(size), 0).xy, 0, 0);
      return;
    }
    static const float2 around[8] = {float2(-8, 0), float2(8, 0), float2(0, -8), float2(0, 8),
                                     float2(-16, -16), float2(16, -16), float2(-16, 16), float2(16, 16)};
    for (i = 0; i < 9; i++) { // the last: no motion
      float2 v = i < 8 ? 2 * texF.SampleLevel(smp, uv + around[i & 7] / float2(size), 0).xy : float2(0, 0);
      float s = cost(o, v);
      if (s < least * 0.95) { least = s; best = v; }
    }
  }

  a += 1e-3;
  d += 1e-3;
  float det = a * d - b * b;
  float2 v = best;
  for (uint n = 0; n < 6; n++) {
    float P[64], m = 0;
    float2 e = 0;
    if (!inside(o + v) || !inside(o + 7 + v)) break;
    for (i = 0; i < 64; i++) { P[i] = earlier(o, i, v); m += P[i]; }
    m /= 64;
    for (i = 0; i < 64; i++) e += G[i] * (P[i] - m - I[i]);
    float2 s = float2(d * e.x - b * e.y, a * e.y - b * e.x) / det;
    v -= clamp(s, -1.5, 1.5);
  }
  if (all(abs(v - best) < 4) && cost(o, v) < least) best = v;
  outTex[c] = float4(best, 0, 0);
}

// Every pixel gets the vectors of the four patches over it, the more of each
// the better it fits there.
[numthreads(8, 8, 1)] void Dense(uint2 p : SV_DispatchThreadID) {
  if (p.x >= lw || p.y >= lh) return;
  float2 sum = 0;
  float all = 0, here = texA.Load(int3(p, 0)).x;
  for (uint k = 0; k < 4; k++) {
    int2 c = int2(p + 2) / 4 - int2(k & 1, k >> 1);
    if (any(c < 0)) continue;
    float2 v = texF.Load(int3(c, 0)).xy;
    float w = !inside(p + 0.5 + v) ? 1 : 1 / max(abs(texB.SampleLevel(smp, (p + 0.5 + v) / float2(lw, lh), 0).x - here), 0.004);
    sum += w * v;
    all += w;
  }
  outTex[p] = float4(sum / all, 0, 0);
}

/* ---------- Cuts ---------- */

// For each 8x8 block: how alike it and the place its vectors point to are
// (their correlation: brightness doesn't count), and how much is in either.
[numthreads(8, 8, 1)] void Compare(uint2 b : SV_DispatchThreadID) {
  uint2 blocks = uint2(lw, lh) / 8;
  if (any(b >= blocks)) return;
  float A[64], B[64], ma = 0, mb = 0, saa = 0, sbb = 0, sab = 0;
  uint i;
  for (i = 0; i < 64; i++) {
    int2 q = int2(b * 8) + int2(i & 7, i >> 3);
    A[i] = texA.Load(int3(q, 0)).x;
    B[i] = texB.SampleLevel(smp, (q + 0.5 + texF.Load(int3(q, 0)).xy) / float2(lw, lh), 0).x;
    ma += A[i];
    mb += B[i];
  }
  ma /= 64;
  mb /= 64;
  for (i = 0; i < 64; i++) {
    saa += (A[i] - ma) * (A[i] - ma);
    sbb += (B[i] - mb) * (B[i] - mb);
    sab += (A[i] - ma) * (B[i] - mb);
  }
  outBuf.Store4((b.y * blocks.x + b.x) * 16, asuint(float4(sab / sqrt(max(saa * sbb, 1e-9)), sqrt(saa / 64), sqrt(sbb / 64), ma - mb)));
}
)HLSL";
