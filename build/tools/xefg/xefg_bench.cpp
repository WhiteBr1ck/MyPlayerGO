// SPDX-License-Identifier: MIT
// xefg-bench.exe: asks a worker for frames the way the filter in mpv does,
// and times it.
//
//   xefg-bench <worker.exe> <folder of its libraries> <w> <h> <8|10> <pairs> [in.yuv out.yuv]
//
// Without files it makes a picture that moves; in.yuv is planar 4:2:0 in the
// size given (16 bits per sample for 10), out.yuv gets the made frames. The
// first card is used. Before the rest: --card N takes another, --fps 24 asks
// at a film's pace instead of as fast as it goes (a card that is hardly busy
// clocks itself down, and is slower then).
#include "../vsvfx/vfg_client.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>

static double now() {
  LARGE_INTEGER t, f;
  QueryPerformanceCounter(&t);
  QueryPerformanceFrequency(&f);
  return 1000.0 * double(t.QuadPart) / double(f.QuadPart);
}

// Frame i of a pattern that slides, with a square that goes the other way.
static void draw(uint8_t* to, const vfg::Format& f, const vfg::Layout& l, int i) {
  const int scale = f.bits > 8 ? 4 : 1;
  for (int p = 0; p < 3; p++) {
    const int w = int(p ? f.width / 2 : f.width), h = int(p ? f.height / 2 : f.height), s = p ? 2 : 1;
    uint8_t* row = to + (p == 0 ? 0 : p == 1 ? l.yBytes : l.yBytes + l.uvBytes);
    for (int y = 0; y < h; y++, row += p ? l.uvStride : l.yStride)
      for (int x = 0; x < w; x++) {
        const int X = x * s + i * 9, Y = y * s + i * 3;
        int v = 128 + ((X * 7 ^ Y * 5) >> 3 & 31) + int(40 * std::sin(X * 0.021) * std::cos(Y * 0.017));
        if (!p && std::abs(x - int(f.width) * 3 / 4 + i * 14) < 60 && std::abs(y - int(f.height) / 2) < 60) v = 220;
        if (p) v = 128 + (v - 128) / 4;
        if (f.bytes == 1) row[x] = uint8_t(v);
        else reinterpret_cast<uint16_t*>(row)[x] = uint16_t(v * scale);
      }
  }
}

static bool planes(FILE* file, uint8_t* at, const vfg::Format& f, const vfg::Layout& l, bool in) {
  for (int p = 0; p < 3; p++) {
    const size_t w = size_t(p ? f.width / 2 : f.width) * f.bytes, h = p ? f.height / 2 : f.height;
    uint8_t* row = at + (p == 0 ? 0 : p == 1 ? l.yBytes : l.yBytes + l.uvBytes);
    for (size_t y = 0; y < h; y++, row += p ? l.uvStride : l.yStride)
      if ((in ? std::fread(row, 1, w, file) : std::fwrite(row, 1, w, file)) != w) return false;
  }
  return true;
}

int wmain(int argc, wchar_t** argv) {
  int card = -1;
  double fps = 0;
  for (; argc > 2 && !wcsncmp(argv[1], L"--", 2); argc -= 2, argv += 2) {
    if (!wcscmp(argv[1], L"--card")) card = _wtoi(argv[2]);
    if (!wcscmp(argv[1], L"--fps")) fps = _wtof(argv[2]);
  }
  if (argc < 7) {
    std::fprintf(stderr, "xefg-bench [--card N] [--fps N] <worker.exe> <folder of its libraries> <w> <h> <8|10> <pairs> [in.yuv out.yuv]\n");
    return 2;
  }
  vfg::Format f{};
  f.width = uint32_t(_wtoi(argv[3]));
  f.height = uint32_t(_wtoi(argv[4]));
  f.bits = uint32_t(_wtoi(argv[5]));
  f.bytes = f.bits > 8 ? 2 : 1;
  f.subW = f.subH = 1;
  const int pairs = _wtoi(argv[6]);
  FILE *in = argc > 8 ? _wfopen(argv[7], L"rb") : nullptr, *out = argc > 8 ? _wfopen(argv[8], L"wb") : nullptr;
  if (argc > 8 && (!in || !out)) return 2;

  LUID use = vfg::cardInUse();
  IDXGIFactory4* factory = nullptr;
  if (SUCCEEDED(CreateDXGIFactory1(__uuidof(IDXGIFactory4), reinterpret_cast<void**>(&factory)))) {
    IDXGIAdapter1* a = nullptr;
    for (int i = 0; factory->EnumAdapters1(UINT(i), &a) == S_OK; i++) {
      DXGI_ADAPTER_DESC1 d{};
      a->GetDesc1(&d);
      if (i == card) use = d.AdapterLuid;
      std::printf("card %d: %ls%s\n", i, d.Description, d.AdapterLuid.LowPart == use.LowPart && d.AdapterLuid.HighPart == use.HighPart ? "  <- used" : "");
      a->Release();
    }
  }

  // Libraries are only loaded from a full path.
  wchar_t exe[MAX_PATH], dir[MAX_PATH];
  if (!GetFullPathNameW(argv[1], MAX_PATH, exe, nullptr) || !GetFullPathNameW(argv[2], MAX_PATH, dir, nullptr)) return 2;
  const double t0 = now();
  vfg::Worker w(exe, dir, f, card >= 0 ? &use : nullptr);
  while (w.state() == vfg::Worker::kStarting) Sleep(5);
  if (w.state() != vfg::Worker::kReady) {
    std::printf("the worker did not start: %s\n", w.error().c_str());
    return 1;
  }
  std::printf("worker ready after %.0f ms\n", now() - t0);
  const auto& l = w.layout;
  std::vector<std::vector<uint8_t>> made;
  if (!in)
    for (int i = 0; i < 8; i++) draw(made.emplace_back(l.frameBytes).data(), f, l, i);
  std::vector<uint8_t> next(l.frameBytes);
  if (in && !planes(in, w.base() + l.frameA, f, l, true)) return 2;
  if (!in) std::memcpy(w.base() + l.frameA, made[0].data(), l.frameBytes);
  std::vector<double> ms;
  const double t1 = now();
  for (int i = 1; i <= pairs; i++) {
    // Back and forth over the drawn frames.
    const int j = i % 14 < 8 ? i % 14 : 14 - i % 14;
    if (in && !planes(in, next.data(), f, l, true)) break;
    const uint8_t* from = in ? next.data() : made[size_t(j)].data();
    if (fps > 0) Sleep(DWORD(std::max(0.0, t1 + i * 1000 / fps - now())));
    const double t = now();
    std::memcpy(w.base() + l.frameB, from, l.frameBytes);
    auto& h = w.header();
    h.upload = i == 1 ? vfg::kBoth : vfg::kNext;
    h.multi = 2;
    h.index = 1;
    h.matrix = f.bits > 8 ? 9 : 1;
    h.fullRange = 0;
    if (!w.generate()) {
      std::printf("pair %d failed: %s\n", i, w.error().c_str());
      return 1;
    }
    std::memcpy(next.data(), w.base() + l.frameOut, l.frameBytes);
    ms.push_back(now() - t);
    if (out) planes(out, next.data(), f, l, false);
  }
  if (ms.size() < 3) return 1;
  ms.erase(ms.begin()); // two frames in one
  std::sort(ms.begin(), ms.end());
  double sum = 0;
  for (double m : ms) sum += m;
  std::printf("%ux%u, %u bits, %zu pairs: median %.2f ms, mean %.2f, 99%% %.2f, slowest %.2f (a film of 24 frames a second leaves 41.7)\n", f.width, f.height,
              f.bits, ms.size(), ms[ms.size() / 2], sum / double(ms.size()), ms[ms.size() * 99 / 100], ms.back());
  if (out) std::fclose(out);
  return 0;
}
