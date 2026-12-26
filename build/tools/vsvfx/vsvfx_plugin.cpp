// SPDX-License-Identifier: MIT
// vsvfx.dll: a VapourSynth filter that puts frames made by a worker between
// the clip's own: NVIDIA Video Frame Generation (vfg-worker.exe) or Intel XeSS
// Frame Generation (xefg-worker.exe). Neither vendor's libraries are ever
// loaded here (mpv's process); frames travel through shared memory. Whenever
// the worker isn't there (still loading, crashed, stuck) the earlier frame is
// shown again instead, so playback never depends on it.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <atomic>
#include <climits>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "include/vapoursynth/VSHelper4.h"
#include "include/vapoursynth/VapourSynth4.h"
#include "vfg_client.h"

namespace {

using vfg::Worker;

HMODULE gModule = nullptr;

constexpr DWORD kKeepMs = 3000; // how long an unused worker is kept
constexpr int kMaxFailures = 3; // for one size of frames; then no more are started

std::atomic<int> gFailures{0};

// What was too much for one film may be fine for a smaller one, or once the
// user asks for it again (attempt, a number the script passes on).
void newAttempt(const vfg::Format& f, int64_t attempt) {
  static std::mutex lock;
  static vfg::Format last{};
  static int64_t lastAttempt = 0;
  const std::lock_guard<std::mutex> hold(lock);
  if (!(last == f) || lastAttempt != attempt) gFailures = 0;
  last = f;
  lastAttempt = attempt;
}

std::wstring wide(const char* s) {
  const int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
  if (n <= 1) return {};
  std::wstring out(n - 1, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s, -1, out.data(), n);
  return out;
}

/* ---------- Keeping it over a seek ---------- */

// mpv tears the whole script down on every seek and builds it again. The
// worker outlives that for a few seconds, so the model isn't loaded anew
// after each one.
std::mutex gKeptLock;
std::unique_ptr<Worker> gKept;
PTP_TIMER gKeptTimer = nullptr;

void CALLBACK dropKept(PTP_CALLBACK_INSTANCE, void*, PTP_TIMER) {
  std::unique_ptr<Worker> old;
  std::lock_guard<std::mutex> lock(gKeptLock);
  old = std::move(gKept);
}

void keepWorker(std::unique_ptr<Worker> w) {
  if (!w || w->state() == Worker::kFailed) return;
  std::lock_guard<std::mutex> lock(gKeptLock);
  if (!gKeptTimer) gKeptTimer = CreateThreadpoolTimer(dropKept, nullptr, nullptr);
  if (!gKeptTimer) return;
  gKept = std::move(w);
  ULARGE_INTEGER due;
  due.QuadPart = static_cast<ULONGLONG>(-static_cast<LONGLONG>(kKeepMs) * 10000);
  FILETIME ft{due.LowPart, due.HighPart};
  SetThreadpoolTimer(gKeptTimer, &ft, 0, 0);
}

std::unique_ptr<Worker> takeWorker(const std::wstring& exe, const std::wstring& vfxDir, const vfg::Format& f) {
  std::unique_ptr<Worker> w;
  {
    std::lock_guard<std::mutex> lock(gKeptLock);
    w = std::move(gKept);
  }
  if (w && w->exe == exe && w->vfxDir == vfxDir && w->format == f && w->state() != Worker::kFailed) return w;
  w.reset(); // the old one's GPU memory goes before the new one asks for its own
  return std::make_unique<Worker>(exe, vfxDir, f);
}

/* ---------- The filter ---------- */

struct Filter {
  VSNode* node = nullptr;
  VSVideoInfo vi{};
  int sourceFrames = 0;
  int multi = 2;
  int64_t fpsNum = 0, fpsDen = 0; // the film's rate, 0 when unknown
  std::wstring exe, vfxDir;
  vfg::Format format{};

  std::mutex lock;
  std::unique_ptr<Worker> worker;
  int pair = -2; // the pair on the GPU
};

void copyPlanes(const VSAPI* vs, const VSFrame* src, uint8_t* to, const vfg::Layout& l) {
  const uint64_t at[] = {0, l.yBytes, l.yBytes + l.uvBytes};
  for (int p = 0; p < 3; p++) {
    vsh::bitblt(to + at[p], static_cast<ptrdiff_t>(p ? l.uvStride : l.yStride), vs->getReadPtr(src, p),
                vs->getStride(src, p),
                static_cast<size_t>(vs->getFrameWidth(src, p)) * vs->getVideoFrameFormat(src)->bytesPerSample,
                vs->getFrameHeight(src, p));
  }
}

void copyPlanes(const VSAPI* vs, const uint8_t* from, VSFrame* dst, const vfg::Layout& l) {
  const uint64_t at[] = {0, l.yBytes, l.yBytes + l.uvBytes};
  for (int p = 0; p < 3; p++) {
    vsh::bitblt(vs->getWritePtr(dst, p), vs->getStride(dst, p), from + at[p],
                static_cast<ptrdiff_t>(p ? l.uvStride : l.yStride),
                static_cast<size_t>(vs->getFrameWidth(dst, p)) * vs->getVideoFrameFormat(dst)->bytesPerSample,
                vs->getFrameHeight(dst, p));
  }
}

// mpv adds these durations up into timestamps. It hands them over in whole
// microseconds, so a film of a steady rate would drift from its sound; its
// exact rate is used instead.
void setDuration(const Filter& d, const VSAPI* vs, VSFrame* f) {
  VSMap* props = vs->getFramePropertiesRW(f);
  int e1 = 0, e2 = 0;
  int64_t num = vs->mapGetInt(props, "_DurationNum", 0, &e1);
  int64_t den = vs->mapGetInt(props, "_DurationDen", 0, &e2);
  if (e1 || e2 || num <= 0 || den <= 0) return;
  if (d.fpsNum > 0 && std::fabs(double(num) / double(den) - double(d.fpsDen) / double(d.fpsNum)) < 2e-6) {
    num = d.fpsDen;
    den = d.fpsNum;
  }
  vsh::muldivRational(&num, &den, 1, d.multi);
  vs->mapSetInt(props, "_DurationNum", num, maReplace);
  vs->mapSetInt(props, "_DurationDen", den, maReplace);
}

// The film's rate as a fraction: whole, or over 1001 or 1000.
void setRate(Filter& d, double fps) {
  if (!(fps >= 1 && fps <= 1000)) return;
  for (int base : {1, 1001, 1000}) {
    const double n = fps * base;
    if (std::fabs(n - std::round(n)) < 2e-3) {
      d.fpsNum = static_cast<int64_t>(std::round(n));
      d.fpsDen = base;
      return;
    }
  }
}

// mpv's frame properties: _ColorSpace is the H.273 matrix, _ColorRange 1 for
// limited and 0 for full.
bool readColour(const VSAPI* vs, const VSFrame* f, uint32_t& matrix, uint32_t& full) {
  const VSMap* props = vs->getFramePropertiesRO(f);
  int err = 0;
  const int64_t m = vs->mapGetInt(props, "_ColorSpace", 0, &err);
  float kr, kb;
  if (err || !vfg::lumaWeights(static_cast<uint32_t>(m), kr, kb)) return false;
  matrix = static_cast<uint32_t>(m);
  const int64_t r = vs->mapGetInt(props, "_ColorRange", 0, &err);
  full = !err && r == 0;
  return true;
}

// Makes frame index of the pair a, b into the section; false when a has to
// stand in for it. The filter's lock is held.
bool generate(Filter& d, const VSAPI* vs, VSCore* core, const VSFrame* a, const VSFrame* b, int pair, int index) {
  uint32_t matrix = 0, full = 0, matrixB = 0, fullB = 0;
  if (!readColour(vs, a, matrix, full) || !readColour(vs, b, matrixB, fullB) || matrix != matrixB || full != fullB)
    return false;

  if (!d.worker) {
    if (gFailures >= kMaxFailures) return false;
    d.worker = takeWorker(d.exe, d.vfxDir, d.format);
    d.pair = -2;
  }
  Worker& w = *d.worker;
  const Worker::State state = w.state();
  if (state == Worker::kStarting) return false;

  bool ok = state == Worker::kReady;
  if (ok) {
    vfg::Header& h = w.header();
    h.upload = pair == d.pair ? vfg::kNone : pair == d.pair + 1 ? vfg::kNext : vfg::kBoth;
    if (h.upload == vfg::kBoth) copyPlanes(vs, a, w.base() + w.layout.frameA, w.layout);
    if (h.upload != vfg::kNone) copyPlanes(vs, b, w.base() + w.layout.frameB, w.layout);
    h.multi = static_cast<uint32_t>(d.multi);
    h.index = static_cast<uint32_t>(index);
    h.matrix = matrix;
    h.fullRange = full;
    ok = w.generate();
  }
  if (!ok) {
    gFailures++;
    vs->logMessage(mtWarning, ("vsvfx: the worker failed: " + w.error()).c_str(), core);
    d.worker.reset();
    return false;
  }
  d.pair = pair;
  return true;
}

const VSFrame* VS_CC getFrame(int n, int reason, void* data, void**, VSFrameContext* ctx, VSCore* core,
                              const VSAPI* vs) {
  auto& d = *static_cast<Filter*>(data);
  const int pair = n / d.multi, index = n % d.multi;
  const bool between = index != 0 && pair + 1 < d.sourceFrames;

  if (reason == arInitial) {
    vs->requestFrameFilter(pair, d.node, ctx);
    if (between) vs->requestFrameFilter(pair + 1, d.node, ctx);
    return nullptr;
  }
  if (reason != arAllFramesReady) return nullptr;

  const VSFrame* a = vs->getFrameFilter(pair, d.node, ctx);
  VSFrame* out = nullptr;
  if (between) {
    const VSFrame* b = vs->getFrameFilter(pair + 1, d.node, ctx);
    std::lock_guard<std::mutex> lock(d.lock);
    if (generate(d, vs, core, a, b, pair, index)) {
      // The properties are a's: HDR metadata among them.
      out = vs->newVideoFrame(vs->getVideoFrameFormat(a), vs->getFrameWidth(a, 0), vs->getFrameHeight(a, 0), a, core);
      copyPlanes(vs, d.worker->base() + d.worker->layout.frameOut, out, d.worker->layout);
    }
    vs->freeFrame(b);
  }
  if (!out) out = vs->copyFrame(a, core);
  vs->freeFrame(a);
  setDuration(d, vs, out);
  return out;
}

void VS_CC freeFilter(void* data, VSCore*, const VSAPI* vs) {
  auto* d = static_cast<Filter*>(data);
  keepWorker(std::move(d->worker));
  vs->freeNode(d->node);
  delete d;
}

void VS_CC createFilter(const VSMap* in, VSMap* out, void*, VSCore* core, const VSAPI* vs) {
  auto d = std::make_unique<Filter>();
  int err = 0;
  d->multi = vsh::int64ToIntS(vs->mapGetInt(in, "multi", 0, nullptr));
  d->exe = wide(vs->mapGetData(in, "worker", 0, nullptr));
  d->vfxDir = wide(vs->mapGetData(in, "vfx_dir", 0, nullptr));
  const double fps = vs->mapGetFloat(in, "fps", 0, &err);
  if (!err) setRate(*d, fps);
  if (d->multi < 2 || d->multi > 8) {
    vs->mapSetError(out, "Interpolate: multi must be 2 to 8");
    return;
  }

  d->node = vs->mapGetNode(in, "clip", 0, nullptr);
  d->vi = *vs->getVideoInfo(d->node);
  const VSVideoFormat& f = d->vi.format;
  if (!vsh::isConstantVideoFormat(&d->vi) || f.colorFamily != cfYUV || f.sampleType != stInteger ||
      f.subSamplingW > 1 || f.subSamplingH > 1) {
    vs->freeNode(d->node);
    vs->mapSetError(out, "Interpolate: takes integer YUV of a constant format, 4:2:0 to 4:4:4");
    return;
  }
  d->format = {uint32_t(d->vi.width),       uint32_t(d->vi.height),   uint32_t(f.bitsPerSample),
               uint32_t(f.bytesPerSample), uint32_t(f.subSamplingW), uint32_t(f.subSamplingH)};
  d->sourceFrames = d->vi.numFrames;
  d->vi.numFrames = d->sourceFrames > INT_MAX / d->multi ? INT_MAX : d->sourceFrames * d->multi;
  if (d->vi.fpsNum > 0 && d->vi.fpsDen > 0) vsh::muldivRational(&d->vi.fpsNum, &d->vi.fpsDen, d->multi, 1);

  int noAttempt = 0;
  newAttempt(d->format, vs->mapGetInt(in, "attempt", 0, &noAttempt));
  if (gFailures < kMaxFailures) d->worker = takeWorker(d->exe, d->vfxDir, d->format);

  VSFilterDependency deps[] = {{d->node, rpGeneral}};
  Filter* p = d.release();
  vs->createVideoFilter(out, "Interpolate", &p->vi, getFrame, freeFilter, fmParallelRequests, deps, 1, p, core);
}

} // namespace

BOOL WINAPI DllMain(HINSTANCE module, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    gModule = module;
    DisableThreadLibraryCalls(module);
  }
  return TRUE;
}

VS_EXTERNAL_API(void) VapourSynthPluginInit2(VSPlugin* plugin, const VSPLUGINAPI* api) {
  // VapourSynth unloads its plugins with each script; the kept worker and its
  // timer need this one to stay.
  HMODULE pinned;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN | GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
                     reinterpret_cast<LPCWSTR>(gModule), &pinned);
  api->configPlugin("com.myplayergo.vsvfx", "vsvfx", "AI frame generation in a process of its own",
                    VS_MAKE_VERSION(1, 0), VAPOURSYNTH_API_VERSION, 0, plugin);
  api->registerFunction("Interpolate", "clip:vnode;multi:int;worker:data;vfx_dir:data;fps:float:opt;attempt:int:opt;", "clip:vnode;",
                        createFilter, nullptr, plugin);
}
