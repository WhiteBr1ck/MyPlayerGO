// SPDX-License-Identifier: MIT
// xefg-worker.exe: makes the frame between two with Intel XeSS Frame
// Generation, on any vendor's card, for the vsvfx.dll that started it (the
// protocol is vsvfx/vfg_ipc.h). It is the only program that loads Intel's
// libraries. It lives in its starter's job, which ends it.
//
// XeSS-FG only works as a swap chain, but takes the DXGI factory it makes that
// from as an argument: it is given one of ours, whose swap chain is a set of
// textures that are read when they are "presented". Intel's libraries are
// neither changed nor hooked.
//
// XEFG_TEST=<folder>: a line per frame goes to stats.csv there; with
// XEFG_MOTION=1 the motion vectors to motion.raw (2 MB a frame).

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <d3d12.h>
#include <d3dcompiler.h>
#include <dxgi1_6.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

#include "../vsvfx/vfg_ipc.h"
#include "xefg_shaders.h"
#include "xell/xell.h"
#include "xell/xell_d3d12.h"
#include "xess_fg/xefg_swapchain.h"
#include "xess_fg/xefg_swapchain_d3d12.h"
#include "xess_fg/xefg_swapchain_debug.h"

namespace {

[[noreturn]] void fail(const std::string& what, long code) {
  char n[32];
  std::snprintf(n, sizeof(n), " (0x%08lx)", static_cast<unsigned long>(code));
  throw std::runtime_error(what + n);
}
void need(HRESULT hr, const char* what) {
  if (FAILED(hr)) fail(what, hr);
}
// Intel's libraries: below zero is an error, above a warning.
void intel(int r, const char* what) {
  if (r < 0) fail(what, r);
}

double now() {
  static const double f = [] { LARGE_INTEGER q; QueryPerformanceFrequency(&q); return 1000.0 / double(q.QuadPart); }();
  LARGE_INTEGER t;
  QueryPerformanceCounter(&t);
  return double(t.QuadPart) * f;
}

/* ---------- Direct3D ---------- */

ID3D12Device* gDevice;
ID3D12RootSignature* gRoot;

ID3D12Resource* buffer(UINT64 size, D3D12_HEAP_TYPE type) {
  D3D12_HEAP_PROPERTIES hp{};
  hp.Type = type;
  D3D12_RESOURCE_DESC d{};
  d.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
  d.Width = size;
  d.Height = d.DepthOrArraySize = d.MipLevels = 1;
  d.SampleDesc.Count = 1;
  d.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
  if (type == D3D12_HEAP_TYPE_DEFAULT) d.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
  ID3D12Resource* r = nullptr;
  need(gDevice->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &d,
           type == D3D12_HEAP_TYPE_UPLOAD ? D3D12_RESOURCE_STATE_GENERIC_READ
           : type == D3D12_HEAP_TYPE_READBACK ? D3D12_RESOURCE_STATE_COPY_DEST : D3D12_RESOURCE_STATE_COMMON,
           nullptr, IID_PPV_ARGS(&r)), "no memory for a buffer");
  return r;
}

ID3D12Resource* texture(UINT w, UINT h, DXGI_FORMAT f, D3D12_RESOURCE_STATES s, D3D12_RESOURCE_FLAGS fl) {
  D3D12_HEAP_PROPERTIES hp{};
  hp.Type = D3D12_HEAP_TYPE_DEFAULT;
  D3D12_RESOURCE_DESC d{};
  d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
  d.Width = w;
  d.Height = h;
  d.DepthOrArraySize = d.MipLevels = 1;
  d.Format = f;
  d.SampleDesc.Count = 1;
  d.Flags = fl;
  ID3D12Resource* r = nullptr;
  need(gDevice->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &d, s, nullptr, IID_PPV_ARGS(&r)), "no memory for a texture");
  return r;
}

constexpr auto kRead = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;
constexpr auto kWrite = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;

// A texture of the worker's own, and what it is used for now.
struct Tex {
  ID3D12Resource* r = nullptr;
  UINT w = 0, h = 0;
  D3D12_RESOURCE_STATES state = kRead;
  void make(UINT width, UINT height, DXGI_FORMAT f) {
    w = width;
    h = height;
    r = texture(w, h, f, state, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
  }
};

// What the shaders are told (their cbuffer).
struct Constants {
  uint32_t W, H, cW, cH;
  uint32_t yStride, uvStride, subW, subH;
  uint32_t bytes, yBytes, uvBytes, div;
  uint32_t lw, lh, coarsest, spare;
  float yOff, yInv, cOff, cInv;
  float mRV, mGU, mGV, mBU;
  float kr, kg, kb, uDen;
  float vDen, yGain, cGain, maxVal;
};
static_assert(sizeof(Constants) == 32 * 4);

// Commands for one queue, run and waited for in one go.
class Pass {
  ID3D12CommandQueue* q;
  ID3D12CommandAllocator* a = nullptr;
  ID3D12Fence* f = nullptr;
  ID3D12DescriptorHeap* heap = nullptr;
  HANDLE e = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  UINT64 v = 0;
  UINT used = 0, step = 0;
  static constexpr UINT kViews = 256;

 public:
  ID3D12GraphicsCommandList* l = nullptr;

  explicit Pass(ID3D12CommandQueue* queue) : q(queue) {
    need(gDevice->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&a)), "command allocator");
    need(gDevice->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, a, nullptr, IID_PPV_ARGS(&l)), "command list");
    need(gDevice->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&f)), "fence");
    D3D12_DESCRIPTOR_HEAP_DESC d{D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, kViews, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, 0};
    need(gDevice->CreateDescriptorHeap(&d, IID_PPV_ARGS(&heap)), "descriptor heap");
    step = gDevice->GetDescriptorHandleIncrementSize(d.Type);
    begin();
  }
  void begin() {
    used = 0;
    l->SetDescriptorHeaps(1, &heap);
    l->SetComputeRootSignature(gRoot);
  }
  void run() {
    need(l->Close(), "command list");
    ID3D12CommandList* ls[] = {l};
    q->ExecuteCommandLists(1, ls);
    need(q->Signal(f, ++v), "signal");
    need(f->SetEventOnCompletion(v, e), "fence");
    WaitForSingleObject(e, INFINITE); // the starter ends a worker that hangs
    need(gDevice->GetDeviceRemovedReason(), "the card was lost");
    a->Reset();
    l->Reset(a, nullptr);
    begin();
  }
  void move(ID3D12Resource* r, D3D12_RESOURCE_STATES from, D3D12_RESOURCE_STATES to) {
    if (from == to) return;
    D3D12_RESOURCE_BARRIER b{};
    b.Transition.pResource = r;
    b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    b.Transition.StateBefore = from;
    b.Transition.StateAfter = to;
    l->ResourceBarrier(1, &b);
  }
  void use(Tex& t, D3D12_RESOURCE_STATES s) {
    move(t.r, t.state, s);
    t.state = s;
  }
  // Runs a shader over w x h threads: reads the textures a, b, c, writes to
  // out or outBuf.
  void go(ID3D12PipelineState* p, const Constants& c, UINT w, UINT h, ID3D12Resource* yuv, ID3D12Resource* ta, ID3D12Resource* tb,
          ID3D12Resource* tc, ID3D12Resource* out, ID3D12Resource* outBuf) {
    auto cpu = heap->GetCPUDescriptorHandleForHeapStart();
    auto gpu = heap->GetGPUDescriptorHandleForHeapStart();
    cpu.ptr += SIZE_T(used) * step;
    gpu.ptr += UINT64(used) * step;
    used += 4;
    if (used > kViews) fail("too many views", 0);
    for (ID3D12Resource* t : {ta, tb, tc}) {
      D3D12_SHADER_RESOURCE_VIEW_DESC d{};
      d.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
      d.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING;
      d.Format = t ? t->GetDesc().Format : DXGI_FORMAT_R8G8B8A8_UNORM;
      d.Texture2D.MipLevels = 1;
      gDevice->CreateShaderResourceView(t, &d, cpu);
      cpu.ptr += step;
    }
    D3D12_UNORDERED_ACCESS_VIEW_DESC u{};
    u.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
    u.Format = out ? out->GetDesc().Format : DXGI_FORMAT_R8G8B8A8_UNORM;
    gDevice->CreateUnorderedAccessView(out, nullptr, &u, cpu);
    l->SetPipelineState(p);
    l->SetComputeRoot32BitConstants(0, sizeof(c) / 4, &c, 0);
    if (yuv) l->SetComputeRootShaderResourceView(1, yuv->GetGPUVirtualAddress());
    if (outBuf) l->SetComputeRootUnorderedAccessView(2, outBuf->GetGPUVirtualAddress());
    l->SetComputeRootDescriptorTable(3, gpu);
    l->Dispatch((w + 7) / 8, (h + 7) / 8, 1);
  }
};

// The shaders, by name.
struct Shaders {
  ID3D12PipelineState *ToRgb, *ToY, *ToUv, *ToLuma, *Halve, *Search, *Dense, *Compare, *Grain;

  void make() {
    HMODULE m = LoadLibraryExW(L"d3dcompiler_47.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    auto compile = m ? reinterpret_cast<decltype(&D3DCompile)>(reinterpret_cast<void*>(GetProcAddress(m, "D3DCompile"))) : nullptr;
    if (!compile) fail("no d3dcompiler_47.dll", long(GetLastError()));

    D3D12_DESCRIPTOR_RANGE ranges[2]{};
    ranges[0] = {D3D12_DESCRIPTOR_RANGE_TYPE_SRV, 3, 1, 0, 0};
    ranges[1] = {D3D12_DESCRIPTOR_RANGE_TYPE_UAV, 1, 1, 0, 3};
    D3D12_ROOT_PARAMETER p[4]{};
    p[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
    p[0].Constants.Num32BitValues = sizeof(Constants) / 4;
    p[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_SRV;
    p[2].ParameterType = D3D12_ROOT_PARAMETER_TYPE_UAV;
    p[3].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
    p[3].DescriptorTable.NumDescriptorRanges = 2;
    p[3].DescriptorTable.pDescriptorRanges = ranges;
    D3D12_STATIC_SAMPLER_DESC s{};
    s.Filter = D3D12_FILTER_MIN_MAG_LINEAR_MIP_POINT;
    s.AddressU = s.AddressV = s.AddressW = D3D12_TEXTURE_ADDRESS_MODE_CLAMP;
    D3D12_ROOT_SIGNATURE_DESC d{4, p, 1, &s, D3D12_ROOT_SIGNATURE_FLAG_NONE};
    ID3DBlob *blob = nullptr, *errors = nullptr;
    need(D3D12SerializeRootSignature(&d, D3D_ROOT_SIGNATURE_VERSION_1, &blob, &errors), "root signature");
    need(gDevice->CreateRootSignature(0, blob->GetBufferPointer(), blob->GetBufferSize(), IID_PPV_ARGS(&gRoot)), "root signature");

    const std::pair<const char*, ID3D12PipelineState**> all[] = {
        {"ToRgb", &ToRgb}, {"ToY", &ToY}, {"ToUv", &ToUv}, {"ToLuma", &ToLuma},
        {"Halve", &Halve}, {"Search", &Search}, {"Dense", &Dense}, {"Compare", &Compare}, {"Grain", &Grain}};
    for (auto& [name, to] : all) {
      ID3DBlob* code = nullptr;
      errors = nullptr;
      if (FAILED(compile(kShaders, sizeof(kShaders) - 1, name, nullptr, nullptr, name, "cs_5_1", D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &code, &errors)))
        throw std::runtime_error(std::string(name) + ": " + (errors ? static_cast<const char*>(errors->GetBufferPointer()) : "not compiled"));
      D3D12_COMPUTE_PIPELINE_STATE_DESC c{};
      c.pRootSignature = gRoot;
      c.CS = {code->GetBufferPointer(), code->GetBufferSize()};
      need(gDevice->CreateComputePipelineState(&c, IID_PPV_ARGS(to)), name);
      code->Release();
    }
  }
};

// Called on the library's thread with every picture it presents.
void onPresent(ID3D12Resource* picture, ID3D12CommandQueue* queue);

/* ---------- The swap chain that shows nothing ---------- */

class Chain final : public IDXGISwapChain4 {
  std::atomic<ULONG> refs{1};
  ID3D12CommandQueue* queue;
  IDXGIFactory2* parent;
  HWND hwnd;
  DXGI_SWAP_CHAIN_DESC1 desc;
  std::vector<ID3D12Resource*> bufs;
  UINT cur = 0, presents = 0, latency = 3;
  HANDLE waitable = CreateSemaphoreW(nullptr, 1, 16, nullptr);

  void make() {
    for (UINT i = 0; i < desc.BufferCount; i++)
      bufs.push_back(texture(desc.Width, desc.Height, desc.Format, D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET));
  }

 public:
  Chain(ID3D12CommandQueue* q, IDXGIFactory2* p, HWND w, const DXGI_SWAP_CHAIN_DESC1& d)
      : queue(q), parent(p), hwnd(w), desc(d) {
    queue->AddRef();
    make();
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** out) override {
    if (id == __uuidof(IUnknown) || id == __uuidof(IDXGIObject) || id == __uuidof(IDXGIDeviceSubObject) ||
        id == __uuidof(IDXGISwapChain) || id == __uuidof(IDXGISwapChain1) || id == __uuidof(IDXGISwapChain2) ||
        id == __uuidof(IDXGISwapChain3) || id == __uuidof(IDXGISwapChain4)) {
      *out = static_cast<IDXGISwapChain4*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
  ULONG STDMETHODCALLTYPE Release() override { return --refs; } // lives as long as the program
  HRESULT STDMETHODCALLTYPE SetPrivateData(REFGUID, UINT, const void*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE SetPrivateDataInterface(REFGUID, const IUnknown*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetPrivateData(REFGUID, UINT*, void*) override { return DXGI_ERROR_NOT_FOUND; }
  HRESULT STDMETHODCALLTYPE GetParent(REFIID id, void** p) override { return parent->QueryInterface(id, p); }
  HRESULT STDMETHODCALLTYPE GetDevice(REFIID id, void** p) override { return gDevice->QueryInterface(id, p); }

  HRESULT STDMETHODCALLTYPE Present(UINT, UINT flags) override {
    if (flags & DXGI_PRESENT_TEST) return S_OK;
    // What was drawn is on this queue, ahead of what is recorded now.
    onPresent(bufs[cur], queue);
    cur = (cur + 1) % desc.BufferCount;
    presents++;
    ReleaseSemaphore(waitable, 1, nullptr);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetBuffer(UINT i, REFIID id, void** p) override {
    return i < bufs.size() ? bufs[i]->QueryInterface(id, p) : DXGI_ERROR_INVALID_CALL;
  }
  HRESULT STDMETHODCALLTYPE SetFullscreenState(BOOL, IDXGIOutput*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetFullscreenState(BOOL* f, IDXGIOutput** o) override {
    if (f) *f = FALSE;
    if (o) *o = nullptr;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetDesc(DXGI_SWAP_CHAIN_DESC* d) override {
    *d = {};
    d->BufferDesc.Width = desc.Width;
    d->BufferDesc.Height = desc.Height;
    d->BufferDesc.Format = desc.Format;
    d->SampleDesc = desc.SampleDesc;
    d->BufferUsage = desc.BufferUsage;
    d->BufferCount = desc.BufferCount;
    d->OutputWindow = hwnd;
    d->Windowed = TRUE;
    d->SwapEffect = desc.SwapEffect;
    d->Flags = desc.Flags;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE ResizeBuffers(UINT, UINT, UINT, DXGI_FORMAT, UINT) override { return DXGI_ERROR_INVALID_CALL; }
  HRESULT STDMETHODCALLTYPE ResizeTarget(const DXGI_MODE_DESC*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetContainingOutput(IDXGIOutput** o) override {
    *o = nullptr;
    return DXGI_ERROR_NOT_FOUND;
  }
  HRESULT STDMETHODCALLTYPE GetFrameStatistics(DXGI_FRAME_STATISTICS* s) override {
    *s = {};
    s->PresentCount = s->PresentRefreshCount = s->SyncRefreshCount = presents;
    QueryPerformanceCounter(&s->SyncQPCTime);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetLastPresentCount(UINT* n) override { *n = presents; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetDesc1(DXGI_SWAP_CHAIN_DESC1* d) override { *d = desc; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetFullscreenDesc(DXGI_SWAP_CHAIN_FULLSCREEN_DESC* d) override {
    *d = {};
    d->Windowed = TRUE;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetHwnd(HWND* h) override { *h = hwnd; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetCoreWindow(REFIID, void** p) override { *p = nullptr; return DXGI_ERROR_INVALID_CALL; }
  HRESULT STDMETHODCALLTYPE Present1(UINT s, UINT f, const DXGI_PRESENT_PARAMETERS*) override { return Present(s, f); }
  BOOL STDMETHODCALLTYPE IsTemporaryMonoSupported() override { return FALSE; }
  HRESULT STDMETHODCALLTYPE GetRestrictToOutput(IDXGIOutput** o) override { *o = nullptr; return S_OK; }
  HRESULT STDMETHODCALLTYPE SetBackgroundColor(const DXGI_RGBA*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetBackgroundColor(DXGI_RGBA* c) override { *c = {}; return S_OK; }
  HRESULT STDMETHODCALLTYPE SetRotation(DXGI_MODE_ROTATION) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetRotation(DXGI_MODE_ROTATION* r) override { *r = DXGI_MODE_ROTATION_IDENTITY; return S_OK; }
  HRESULT STDMETHODCALLTYPE SetSourceSize(UINT, UINT) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetSourceSize(UINT* w, UINT* h) override { *w = desc.Width; *h = desc.Height; return S_OK; }
  HRESULT STDMETHODCALLTYPE SetMaximumFrameLatency(UINT n) override { latency = n; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetMaximumFrameLatency(UINT* n) override { *n = latency; return S_OK; }
  HANDLE STDMETHODCALLTYPE GetFrameLatencyWaitableObject() override {
    HANDLE h = nullptr;
    DuplicateHandle(GetCurrentProcess(), waitable, GetCurrentProcess(), &h, 0, FALSE, DUPLICATE_SAME_ACCESS);
    return h;
  }
  HRESULT STDMETHODCALLTYPE SetMatrixTransform(const DXGI_MATRIX_3X2_F*) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetMatrixTransform(DXGI_MATRIX_3X2_F* m) override { *m = {1, 0, 0, 1, 0, 0}; return S_OK; }
  UINT STDMETHODCALLTYPE GetCurrentBackBufferIndex() override { return cur; }
  HRESULT STDMETHODCALLTYPE CheckColorSpaceSupport(DXGI_COLOR_SPACE_TYPE, UINT* s) override {
    *s = DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE SetColorSpace1(DXGI_COLOR_SPACE_TYPE) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE ResizeBuffers1(UINT, UINT, UINT, DXGI_FORMAT, UINT, const UINT*, IUnknown* const*) override {
    return DXGI_ERROR_INVALID_CALL;
  }
  HRESULT STDMETHODCALLTYPE SetHDRMetaData(DXGI_HDR_METADATA_TYPE, UINT, void*) override { return S_OK; }
};

class Factory final : public IDXGIFactory5 {
  IDXGIFactory5* real;
  std::atomic<ULONG> refs{1};

 public:
  explicit Factory(IDXGIFactory5* f) : real(f) {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** out) override {
    if (id == __uuidof(IUnknown) || id == __uuidof(IDXGIObject) || id == __uuidof(IDXGIFactory) ||
        id == __uuidof(IDXGIFactory1) || id == __uuidof(IDXGIFactory2) || id == __uuidof(IDXGIFactory3) ||
        id == __uuidof(IDXGIFactory4) || id == __uuidof(IDXGIFactory5)) {
      *out = static_cast<IDXGIFactory5*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
  ULONG STDMETHODCALLTYPE Release() override { return --refs; }
  HRESULT STDMETHODCALLTYPE SetPrivateData(REFGUID g, UINT n, const void* d) override { return real->SetPrivateData(g, n, d); }
  HRESULT STDMETHODCALLTYPE SetPrivateDataInterface(REFGUID g, const IUnknown* u) override { return real->SetPrivateDataInterface(g, u); }
  HRESULT STDMETHODCALLTYPE GetPrivateData(REFGUID g, UINT* n, void* d) override { return real->GetPrivateData(g, n, d); }
  HRESULT STDMETHODCALLTYPE GetParent(REFIID i, void** p) override { return real->GetParent(i, p); }
  HRESULT STDMETHODCALLTYPE EnumAdapters(UINT i, IDXGIAdapter** a) override { return real->EnumAdapters(i, a); }
  HRESULT STDMETHODCALLTYPE MakeWindowAssociation(HWND, UINT) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetWindowAssociation(HWND* h) override { return real->GetWindowAssociation(h); }
  HRESULT STDMETHODCALLTYPE CreateSwapChain(IUnknown*, DXGI_SWAP_CHAIN_DESC*, IDXGISwapChain**) override {
    return DXGI_ERROR_UNSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE CreateSoftwareAdapter(HMODULE m, IDXGIAdapter** a) override { return real->CreateSoftwareAdapter(m, a); }
  HRESULT STDMETHODCALLTYPE EnumAdapters1(UINT i, IDXGIAdapter1** a) override { return real->EnumAdapters1(i, a); }
  BOOL STDMETHODCALLTYPE IsCurrent() override { return real->IsCurrent(); }
  BOOL STDMETHODCALLTYPE IsWindowedStereoEnabled() override { return FALSE; }
  HRESULT STDMETHODCALLTYPE CreateSwapChainForHwnd(IUnknown* dev, HWND w, const DXGI_SWAP_CHAIN_DESC1* d,
                                                   const DXGI_SWAP_CHAIN_FULLSCREEN_DESC*, IDXGIOutput*, IDXGISwapChain1** out) override {
    ID3D12CommandQueue* q = nullptr;
    need(dev->QueryInterface(IID_PPV_ARGS(&q)), "swap chain queue");
    *out = new Chain(q, this, w, *d);
    q->Release();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE CreateSwapChainForCoreWindow(IUnknown*, IUnknown*, const DXGI_SWAP_CHAIN_DESC1*, IDXGIOutput*, IDXGISwapChain1**) override { return DXGI_ERROR_UNSUPPORTED; }
  HRESULT STDMETHODCALLTYPE GetSharedResourceAdapterLuid(HANDLE h, LUID* l) override { return real->GetSharedResourceAdapterLuid(h, l); }
  HRESULT STDMETHODCALLTYPE RegisterStereoStatusWindow(HWND, UINT, DWORD*) override { return DXGI_ERROR_UNSUPPORTED; }
  HRESULT STDMETHODCALLTYPE RegisterStereoStatusEvent(HANDLE, DWORD*) override { return DXGI_ERROR_UNSUPPORTED; }
  void STDMETHODCALLTYPE UnregisterStereoStatus(DWORD) override {}
  HRESULT STDMETHODCALLTYPE RegisterOcclusionStatusWindow(HWND, UINT, DWORD*) override { return DXGI_ERROR_UNSUPPORTED; }
  HRESULT STDMETHODCALLTYPE RegisterOcclusionStatusEvent(HANDLE, DWORD*) override { return DXGI_ERROR_UNSUPPORTED; }
  void STDMETHODCALLTYPE UnregisterOcclusionStatus(DWORD) override {}
  HRESULT STDMETHODCALLTYPE CreateSwapChainForComposition(IUnknown*, const DXGI_SWAP_CHAIN_DESC1*, IDXGIOutput*, IDXGISwapChain1**) override { return DXGI_ERROR_UNSUPPORTED; }
  UINT STDMETHODCALLTYPE GetCreationFlags() override { return real->GetCreationFlags(); }
  HRESULT STDMETHODCALLTYPE EnumAdapterByLuid(LUID l, REFIID i, void** p) override { return real->EnumAdapterByLuid(l, i, p); }
  HRESULT STDMETHODCALLTYPE EnumWarpAdapter(REFIID i, void** p) override { return real->EnumWarpAdapter(i, p); }
  HRESULT STDMETHODCALLTYPE CheckFeatureSupport(DXGI_FEATURE f, void* d, UINT n) override { return real->CheckFeatureSupport(f, d, n); }
};

/* ---------- XeSS Frame Generation ---------- */

struct Intel {
#define FN(f) decltype(&::f) f = nullptr
  FN(xellD3D12CreateContext);
  FN(xellSetSleepMode);
  FN(xellAddMarkerData);
  FN(xellSleep);
  FN(xefgSwapChainD3D12CreateContext);
  FN(xefgSwapChainSetLatencyReduction);
  FN(xefgSwapChainD3D12InitFromSwapChainDesc);
  FN(xefgSwapChainD3D12GetSwapChainPtr);
  FN(xefgSwapChainSetEnabled);
  FN(xefgSwapChainD3D12TagFrameResource);
  FN(xefgSwapChainTagFrameConstants);
  FN(xefgSwapChainSetPresentId);
  FN(xefgSwapChainGetLastPresentStatus);
  FN(xefgSwapChainEnableDebugFeature);
#undef FN

  void load(const std::wstring& dir) {
    SetDllDirectoryW(dir.c_str());
    HMODULE ll = LoadLibraryExW((dir + L"\\libxell.dll").c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    HMODULE xf = LoadLibraryExW((dir + L"\\libxess_fg.dll").c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!ll || !xf) fail("cannot load Intel's libraries", long(GetLastError()));
#define FN(m, f)                                                                              \
  f = reinterpret_cast<decltype(f)>(reinterpret_cast<void*>(GetProcAddress(m, #f)));          \
  if (!f) fail("no " #f, 0)
    FN(ll, xellD3D12CreateContext);
    FN(ll, xellSetSleepMode);
    FN(ll, xellAddMarkerData);
    FN(ll, xellSleep);
    FN(xf, xefgSwapChainD3D12CreateContext);
    FN(xf, xefgSwapChainSetLatencyReduction);
    FN(xf, xefgSwapChainD3D12InitFromSwapChainDesc);
    FN(xf, xefgSwapChainD3D12GetSwapChainPtr);
    FN(xf, xefgSwapChainSetEnabled);
    FN(xf, xefgSwapChainD3D12TagFrameResource);
    FN(xf, xefgSwapChainTagFrameConstants);
    FN(xf, xefgSwapChainSetPresentId);
    FN(xf, xefgSwapChainGetLastPresentStatus);
    FN(xf, xefgSwapChainEnableDebugFeature);
#undef FN
  }
};

/* ---------- The worker ---------- */

// A cut: two pictures hardly alike, or not very and all of a sudden. Wild
// movement stays low for many frames; repeating one of them there does no
// harm, a mix of two shots does.
constexpr float kCut = 0.5f, kSudden = 0.62f, kDrop = 0.3f;

class Worker {
  uint8_t* base;
  const vfg::Format format;
  const vfg::Layout layout;
  const DXGI_FORMAT rgbFormat;
  Intel in;
  Shaders cs{};
  ID3D12CommandQueue* queue = nullptr;
  Pass *pass = nullptr, *after = nullptr;
  IDXGISwapChain4* chain = nullptr;
  xefg_swapchain_handle_t fg = nullptr;
  xell_context_handle_t ll = nullptr;
  Constants k{};

  // Of the last two frames, the later at [at].
  int at = 0;
  ID3D12Resource *up = nullptr, *yuv[2]{};
  uint8_t* upMem = nullptr;
  std::vector<Tex> luma[2], flow, patch;
  Tex rgb[2], grainy, depth;
  ID3D12Resource *made = nullptr, *back = nullptr, *blocks = nullptr, *blocksBack = nullptr;
  uint8_t *backMem = nullptr, *blocksMem = nullptr;
  size_t level = 0; // where cuts are looked for
  HANDLE taken = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  std::string takeError;
  uint32_t id = 0;
  bool have = false;

  FILE *stats = nullptr, *motion = nullptr;
  ID3D12Resource* motionBack = nullptr;
  double t[6]{};
  float alike = 1;

 public:
  Worker(uint8_t* b, const vfg::Format& f)
      : base(b), format(f), layout(f), rgbFormat(f.bits > 8 ? DXGI_FORMAT_R10G10B10A2_UNORM : DXGI_FORMAT_R8G8B8A8_UNORM) {}

  void init(const std::wstring& dir, LUID card) {
    in.load(dir);
    IDXGIFactory5* real = nullptr;
    need(CreateDXGIFactory2(0, IID_PPV_ARGS(&real)), "DXGI");
    IDXGIAdapter1* adapter = nullptr;
    if ((!card.LowPart && !card.HighPart) || FAILED(real->EnumAdapterByLuid(card, IID_PPV_ARGS(&adapter))))
      need(real->EnumAdapters1(0, &adapter), "no graphics card");
    need(D3D12CreateDevice(adapter, D3D_FEATURE_LEVEL_12_0, IID_PPV_ARGS(&gDevice)), "no Direct3D 12 on this card");
    D3D12_FEATURE_DATA_SHADER_MODEL sm{D3D_SHADER_MODEL_6_4};
    if (FAILED(gDevice->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL, &sm, sizeof(sm))) || sm.HighestShaderModel < D3D_SHADER_MODEL_6_4)
      fail("the card lacks Shader Model 6.4", long(sm.HighestShaderModel));
    D3D12_COMMAND_QUEUE_DESC qd{};
    need(gDevice->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue)), "command queue");
    cs.make();
    pass = new Pass(queue);

    k.W = format.width;
    k.H = format.height;
    k.cW = k.W >> format.subW;
    k.cH = k.H >> format.subH;
    k.yStride = uint32_t(layout.yStride);
    k.uvStride = uint32_t(layout.uvStride);
    k.subW = format.subW;
    k.subH = format.subH;
    k.bytes = format.bytes;
    k.yBytes = uint32_t(layout.yBytes);
    k.uvBytes = uint32_t(layout.uvBytes);
    k.div = 1;
    while (k.W / k.div > 960) k.div *= 2;

    up = buffer(layout.frameBytes, D3D12_HEAP_TYPE_UPLOAD);
    need(up->Map(0, nullptr, reinterpret_cast<void**>(&upMem)), "map");
    for (auto& y : yuv) y = buffer(layout.frameBytes, D3D12_HEAP_TYPE_DEFAULT);
    for (auto& x : rgb) x.make(k.W, k.H, rgbFormat);
    grainy.make(k.W, k.H, format.bits > 8 ? DXGI_FORMAT_R16G16B16A16_UNORM : DXGI_FORMAT_R10G10B10A2_UNORM);
    UINT w = k.W / k.div, h = k.H / k.div;
    for (int n = 0; n < 6 && (n == 0 || std::min(w, h) >= 16); n++, w /= 2, h /= 2) {
      for (auto& l : luma) l.emplace_back().make(w, h, DXGI_FORMAT_R16_FLOAT);
      flow.emplace_back().make(w, h, DXGI_FORMAT_R16G16_FLOAT);
      patch.emplace_back().make((w + 5) / 4, (h + 5) / 4, DXGI_FORMAT_R16G16_FLOAT);
    }
    level = std::min<size_t>(2, flow.size() - 1);
    depth.make(flow[0].w, flow[0].h, DXGI_FORMAT_R32_FLOAT); // all zeros: any constant does
    made = buffer(layout.frameBytes, D3D12_HEAP_TYPE_DEFAULT);
    back = buffer(layout.frameBytes, D3D12_HEAP_TYPE_READBACK);
    need(back->Map(0, nullptr, reinterpret_cast<void**>(&backMem)), "map");
    const UINT64 n = UINT64(std::max(1u, flow[level].w / 8)) * std::max(1u, flow[level].h / 8) * 16;
    blocks = buffer(n, D3D12_HEAP_TYPE_DEFAULT);
    blocksBack = buffer(n, D3D12_HEAP_TYPE_READBACK);
    need(blocksBack->Map(0, nullptr, reinterpret_cast<void**>(&blocksMem)), "map");
    if (const char* test = std::getenv("XEFG_TEST")) {
      stats = std::fopen((std::string(test) + "\\stats.csv").c_str(), "w");
      if (std::getenv("XEFG_MOTION")) motion = std::fopen((std::string(test) + "\\motion.raw").c_str(), "wb");
      motionBack = buffer(UINT64(pitch(flow[0].w * 4)) * flow[0].h, D3D12_HEAP_TYPE_READBACK);
      DXGI_ADAPTER_DESC1 d{};
      adapter->GetDesc1(&d);
      if (stats) std::fprintf(stats, "# %ls, vectors %ux%u\ncut,alike,copy_in,convert_flow,xess,copy_out,all\n", d.Description, flow[0].w, flow[0].h);
    }
    start(real);

    // Two frames of nothing: what is only set up at the first run is paid for
    // here and not by the film.
    setColour(1, false);
    std::memset(base + layout.frameA, 0, 2 * layout.frameBytes);
    make(vfg::kBoth, 1, false);
    have = false;
  }

  void make(uint32_t what, uint32_t matrix, bool fullRange) {
    if (what == vfg::kNone && have) return; // the section still holds it
    setColour(matrix, fullRange);
    if (what != vfg::kNext || !have) feed(layout.frameA, true);
    feed(layout.frameB, false);
    have = true;
  }

  // The library's thread: the made frame, back to YUV.
  void take(ID3D12Resource* picture, ID3D12CommandQueue* q) {
    try {
      if (!after) after = new Pass(q);
      after->move(picture, D3D12_RESOURCE_STATE_PRESENT, kRead);
      after->move(made, D3D12_RESOURCE_STATE_COMMON, kWrite);
      after->use(grainy, kWrite);
      after->go(cs.Grain, at_(flow[0]), k.W, k.H, nullptr, picture, rgb[at ^ 1].r, flow[0].r, grainy.r, nullptr);
      after->use(grainy, kRead);
      after->go(cs.ToY, k, k.yStride / 4, k.H, nullptr, grainy.r, nullptr, nullptr, nullptr, made);
      after->go(cs.ToUv, k, k.uvStride / 4, k.cH, nullptr, grainy.r, nullptr, nullptr, nullptr, made);
      after->move(picture, kRead, D3D12_RESOURCE_STATE_PRESENT);
      after->move(made, kWrite, D3D12_RESOURCE_STATE_COPY_SOURCE);
      after->l->CopyBufferRegion(back, 0, made, 0, layout.frameBytes);
      after->run();
    } catch (const std::exception& e) {
      takeError = e.what();
    }
    SetEvent(taken);
  }

 private:
  static UINT pitch(UINT bytes) { return (bytes + 255) & ~255u; }

  void setColour(uint32_t matrix, bool fullRange) {
    const auto p = vfg::makeColorParams(format.bits, matrix, fullRange);
    k.yOff = p.yOff;
    k.yInv = p.yInv;
    k.cOff = p.cOff;
    k.cInv = p.cInv;
    k.mRV = p.mRV;
    k.mGU = p.mGU;
    k.mGV = p.mGV;
    k.mBU = p.mBU;
    k.kr = p.kr;
    k.kg = p.kg;
    k.kb = p.kb;
    k.uDen = p.uDenInv;
    k.vDen = p.vDenInv;
    k.yGain = p.yGain;
    k.cGain = p.cGain;
    k.maxVal = p.maxVal;
  }

  void start(IDXGIFactory5* real) {
    // Never shown.
    HWND hwnd = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, L"STATIC", L"", WS_POPUP, 0, 0, int(k.W), int(k.H), nullptr, nullptr, nullptr, nullptr);
    if (!hwnd) fail("no window", long(GetLastError()));
    intel(in.xefgSwapChainD3D12CreateContext(gDevice, &fg), "XeSS-FG doesn't run on this card");
    intel(in.xellD3D12CreateContext(gDevice, &ll), "XeLL");
    xell_sleep_params_t sp{};
    sp.bLowLatencyMode = 1;
    intel(in.xellSetSleepMode(ll, &sp), "XeLL sleep mode");
    intel(in.xefgSwapChainSetLatencyReduction(fg, ll), "XeLL with XeSS-FG");
    DXGI_SWAP_CHAIN_DESC1 d{};
    d.Width = k.W;
    d.Height = k.H;
    d.Format = rgbFormat;
    d.SampleDesc.Count = 1;
    d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    d.BufferCount = 3;
    d.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    d.Flags = DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING;
    xefg_swapchain_d3d12_init_params_t ip{};
    ip.maxInterpolatedFrames = 1;
    ip.uiMode = XEFG_SWAPCHAIN_UI_MODE_NONE;
    intel(in.xefgSwapChainD3D12InitFromSwapChainDesc(fg, hwnd, &d, nullptr, queue, new Factory(real), &ip), "XeSS-FG's swap chain");
    intel(in.xefgSwapChainD3D12GetSwapChainPtr(fg, IID_PPV_ARGS(&chain)), "XeSS-FG's swap chain");
    intel(in.xefgSwapChainSetEnabled(fg, 1), "XeSS-FG");
    // The film's own frames aren't wanted back, nor paced.
    intel(in.xefgSwapChainEnableDebugFeature(fg, XEFG_SWAPCHAIN_DEBUG_FEATURE_SHOW_ONLY_INTERPOLATION, 1, nullptr), "made frames only");
  }

  Constants at_(const Tex& x, bool coarsest = false) const {
    Constants c = k;
    c.lw = x.w;
    c.lh = x.h;
    c.coarsest = coarsest;
    return c;
  }

  // Vectors from the later picture to the earlier one, and what they say
  // about a cut between the two.
  void addFlow() {
    auto &cur = luma[at], &old = luma[at ^ 1];
    for (size_t n = flow.size(); n-- > 0;) {
      const bool coarsest = n + 1 == flow.size();
      const Constants c = at_(cur[n], coarsest);
      pass->use(patch[n], kWrite);
      pass->go(cs.Search, c, patch[n].w, patch[n].h, nullptr, cur[n].r, old[n].r, coarsest ? nullptr : flow[n + 1].r, patch[n].r, nullptr);
      pass->use(patch[n], kRead);
      pass->use(flow[n], kWrite);
      pass->go(cs.Dense, c, flow[n].w, flow[n].h, nullptr, cur[n].r, old[n].r, patch[n].r, flow[n].r, nullptr);
      pass->use(flow[n], kRead);
    }
    pass->move(blocks, D3D12_RESOURCE_STATE_COMMON, kWrite);
    pass->go(cs.Compare, at_(cur[level]), cur[level].w / 8, cur[level].h / 8, nullptr, cur[level].r, old[level].r, flow[level].r, nullptr, blocks);
    pass->move(blocks, kWrite, D3D12_RESOURCE_STATE_COPY_SOURCE);
    pass->l->CopyResource(blocksBack, blocks);
    if (motion) {
      D3D12_TEXTURE_COPY_LOCATION s{}, d{};
      s.pResource = flow[0].r;
      s.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
      d.pResource = motionBack;
      d.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
      d.PlacedFootprint.Footprint = {DXGI_FORMAT_R16G16_FLOAT, flow[0].w, flow[0].h, 1, pitch(flow[0].w * 4)};
      pass->use(flow[0], D3D12_RESOURCE_STATE_COPY_SOURCE);
      pass->l->CopyTextureRegion(&d, 0, 0, 0, &s, nullptr);
      pass->use(flow[0], kRead);
    }
  }

  // How alike the two pictures are along the vectors, 0 to 1: the blocks'
  // correlation, by how much there is in them.
  float likeness() const {
    const auto* b = reinterpret_cast<const float*>(blocksMem);
    const size_t n = size_t(flow[level].w / 8) * (flow[level].h / 8);
    double sum = 0, all = 0;
    for (size_t i = 0; i < n; i++, b += 4) {
      const double w = std::max(b[1], b[2]);
      if (w < 0.01) continue; // flat in both, or noise in the dark
      sum += w * std::max(0.f, b[0]);
      all += w;
    }
    return all > 0 ? float(sum / all) : 1;
  }

  void feed(uint64_t from, bool first) {
    t[0] = now();
    std::memcpy(upMem, base + from, layout.frameBytes);
    t[1] = now();
    at ^= 1;
    pass->l->CopyBufferRegion(yuv[at], 0, up, 0, layout.frameBytes);
    pass->move(yuv[at], D3D12_RESOURCE_STATE_COPY_DEST, kRead);
    pass->use(rgb[at], kWrite);
    pass->go(cs.ToRgb, k, k.W, k.H, yuv[at], nullptr, nullptr, nullptr, rgb[at].r, nullptr);
    pass->use(rgb[at], D3D12_RESOURCE_STATE_COPY_SOURCE);
    pass->use(rgb[at ^ 1], kRead); // for its grain
    ID3D12Resource* bb = nullptr;
    need(chain->GetBuffer(chain->GetCurrentBackBufferIndex(), IID_PPV_ARGS(&bb)), "back buffer");
    pass->move(bb, D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_DEST);
    pass->l->CopyResource(bb, rgb[at].r);
    pass->move(bb, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PRESENT);
    auto& l = luma[at];
    pass->use(l[0], kWrite);
    pass->go(cs.ToLuma, at_(l[0]), l[0].w, l[0].h, yuv[at], nullptr, nullptr, nullptr, l[0].r, nullptr);
    pass->use(l[0], kRead);
    for (size_t n = 1; n < l.size(); n++) {
      pass->use(l[n], kWrite);
      pass->go(cs.Halve, at_(l[n]), l[n].w, l[n].h, nullptr, l[n - 1].r, nullptr, nullptr, l[n].r, nullptr);
      pass->use(l[n], kRead);
    }
    if (!first) addFlow();
    pass->run();
    bb->Release();
    t[2] = now();
    const float before = alike;
    alike = first ? 1 : likeness();
    const bool cut = alike < kCut || (alike < kSudden && before - alike > kDrop);

    const bool came = present(first || cut);
    t[3] = now();
    if (first) return;
    if (!came) {
      // A cut, or nothing made: the earlier frame again, as it is.
      pass->move(yuv[at ^ 1], D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_COPY_SOURCE);
      pass->l->CopyBufferRegion(back, 0, yuv[at ^ 1], 0, layout.frameBytes);
      pass->run();
    }
    std::memcpy(base + layout.frameOut, backMem, layout.frameBytes);
    t[4] = now();
    if (stats) {
      std::fprintf(stats, "%d,%.4f,%.2f,%.2f,%.2f,%.2f,%.2f\n", cut ? 1 : came ? 0 : 2, alike, t[1] - t[0], t[2] - t[1], t[3] - t[2], t[4] - t[3], t[4] - t[0]);
      std::fflush(stats);
      uint8_t* p = nullptr;
      if (motion && SUCCEEDED(motionBack->Map(0, nullptr, reinterpret_cast<void**>(&p)))) {
        for (UINT y = 0; y < flow[0].h; y++) std::fwrite(p + size_t(y) * pitch(flow[0].w * 4), 4, flow[0].w, motion);
        motionBack->Unmap(0, nullptr);
        std::fflush(motion); // the starter just ends the worker
      }
    }
  }

  // Hands the frame in the back buffer to XeSS-FG; says whether one came out.
  bool present(bool reset) {
    const uint32_t n = ++id;
    in.xellSleep(ll, n);
    for (auto m : {XELL_SIMULATION_START, XELL_SIMULATION_END, XELL_RENDERSUBMIT_START}) in.xellAddMarkerData(ll, n, m);
    xefg_swapchain_d3d12_resource_data_t r{};
    r.validity = XEFG_SWAPCHAIN_RV_UNTIL_NEXT_PRESENT;
    r.resourceSize = {flow[0].w, flow[0].h};
    r.incomingState = kRead;
    r.type = XEFG_SWAPCHAIN_RES_MOTION_VECTOR;
    r.pResource = flow[0].r;
    intel(in.xefgSwapChainD3D12TagFrameResource(fg, nullptr, n, &r), "motion vectors");
    r.type = XEFG_SWAPCHAIN_RES_DEPTH;
    r.pResource = depth.r;
    intel(in.xefgSwapChainD3D12TagFrameResource(fg, nullptr, n, &r), "depth");
    // A camera that doesn't move: 60 degrees, near 0.1, far 1000.
    xefg_swapchain_frame_constant_data_t c{};
    for (int i = 0; i < 4; i++) c.viewMatrix[i * 5] = 1;
    c.projectionMatrix[5] = 1.7320508f;
    c.projectionMatrix[0] = 1.7320508f * float(k.H) / float(k.W);
    c.projectionMatrix[10] = 1000.f / 999.9f;
    c.projectionMatrix[11] = 1;
    c.projectionMatrix[14] = -100.f / 999.9f;
    c.motionVectorScaleX = c.motionVectorScaleY = 1;
    c.resetHistory = reset;
    intel(in.xefgSwapChainTagFrameConstants(fg, n, &c), "frame constants");
    intel(in.xefgSwapChainSetPresentId(fg, n), "present id");
    in.xellAddMarkerData(ll, n, XELL_RENDERSUBMIT_END);
    in.xellAddMarkerData(ll, n, XELL_PRESENT_START);
    ResetEvent(taken);
    need(chain->Present(0, DXGI_PRESENT_ALLOW_TEARING), "present");
    in.xellAddMarkerData(ll, n, XELL_PRESENT_END);
    xefg_swapchain_present_status_t s{};
    in.xefgSwapChainGetLastPresentStatus(fg, &s);
    intel(s.frameGenResult, "frame generation");
    if (reset || !s.framesPresented) return false;
    WaitForSingleObject(taken, INFINITE); // a thread of the library's presents
    if (!takeError.empty()) throw std::runtime_error(takeError);
    return true;
  }
};

Worker* gWorker;
void onPresent(ID3D12Resource* picture, ID3D12CommandQueue* queue) { gWorker->take(picture, queue); }

} // namespace

// xefg-worker.exe <section> <request event> <reply event> <folder of Intel's libraries>
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  if (__argc != 5) return 2;
  auto handle = [](const wchar_t* s) { return reinterpret_cast<HANDLE>(static_cast<uintptr_t>(_wcstoui64(s, nullptr, 10))); };
  HANDLE section = handle(__wargv[1]), request = handle(__wargv[2]), reply = handle(__wargv[3]);
  // A crash ends the process and shows no dialog; the player goes on without.
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);

  auto* base = static_cast<uint8_t*>(MapViewOfFile(section, FILE_MAP_ALL_ACCESS, 0, 0, 0));
  if (!base) return 3;
  auto& h = *reinterpret_cast<vfg::Header*>(base);
  if (h.magic != vfg::kMagic) return 4;

  Worker worker(base, h.format);
  gWorker = &worker;
  bool ready = false;
  for (;;) {
    // The window's messages are taken too, or Windows holds it for hung.
    const DWORD w = MsgWaitForMultipleObjects(1, &request, FALSE, INFINITE, QS_ALLINPUT);
    MSG m;
    while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&m);
    if (w == WAIT_OBJECT_0 + 1) continue;
    if (w != WAIT_OBJECT_0) return 5;
    std::string err;
    try {
      if (h.command == vfg::kInit && !ready) {
        worker.init(__wargv[4], LUID{h.adapterLow, h.adapterHigh});
        ready = true;
      } else if (h.command == vfg::kGenerate && ready && h.multi == 2 && h.index == 1) {
        worker.make(h.upload, h.matrix, h.fullRange != 0);
      } else {
        err = "bad request (XeSS-FG makes one frame between two)";
      }
    } catch (const std::exception& e) {
      err = e.what();
    }
    if (!err.empty()) lstrcpynA(h.error, err.c_str(), sizeof(h.error));
    h.status = err.empty() ? 0 : -1;
    SetEvent(reply);
  }
}
