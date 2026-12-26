// SPDX-License-Identifier: MIT
// Starts a worker and asks it for frames: the side of vfg_ipc.h that
// vsvfx.dll and xefg-bench.exe have in common.
#pragma once

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dxgi1_4.h>

#include <cstring>
#include <string>
#include <utility>
#include <vector>

#include "vfg_ipc.h"

namespace vfg {

constexpr DWORD kStartLimitMs = 20000; // loading the model, first use
constexpr DWORD kFrameLimitMs = 1000;  // one frame: past this the worker is stuck

// The card this process draws on: the one it has memory on (Windows counts
// that per process). Inside mpv that is mpv's card, whatever its settings and
// Windows' choice for its program were; without any, the first one.
inline LUID cardInUse() {
  LUID best{};
  HMODULE dxgi = LoadLibraryExW(L"dxgi.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!dxgi) return best;
  auto create = reinterpret_cast<decltype(&CreateDXGIFactory1)>(reinterpret_cast<void*>(GetProcAddress(dxgi, "CreateDXGIFactory1")));
  IDXGIFactory1* factory = nullptr;
  if (create && SUCCEEDED(create(__uuidof(IDXGIFactory1), reinterpret_cast<void**>(&factory)))) {
    UINT64 most = 0;
    IDXGIAdapter1* a = nullptr;
    for (UINT i = 0; factory->EnumAdapters1(i, &a) == S_OK; i++) {
      DXGI_ADAPTER_DESC1 d{};
      a->GetDesc1(&d);
      IDXGIAdapter3* a3 = nullptr;
      UINT64 used = 0;
      if (SUCCEEDED(a->QueryInterface(__uuidof(IDXGIAdapter3), reinterpret_cast<void**>(&a3)))) {
        for (auto group : {DXGI_MEMORY_SEGMENT_GROUP_LOCAL, DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL}) {
          DXGI_QUERY_VIDEO_MEMORY_INFO m{};
          if (SUCCEEDED(a3->QueryVideoMemoryInfo(0, group, &m))) used += m.CurrentUsage;
        }
        a3->Release();
      }
      if (i == 0 || used > most) best = d.AdapterLuid;
      if (used > most) most = used;
      a->Release();
    }
    factory->Release();
  }
  FreeLibrary(dxgi);
  return best;
}

inline void closeHandle(HANDLE& h) {
  if (h) CloseHandle(h);
  h = nullptr;
}

// Worker is one worker process, for one frame format. Its job ends it with
// this object, and with its starter however that ends.
class Worker {
 public:
  enum State { kStarting, kReady, kFailed };

  const std::wstring exe, vfxDir;
  const Format format;
  const Layout layout;

  // vfxDir holds the vendor's libraries; card is the one in use, unless given.
  Worker(std::wstring e, std::wstring v, const Format& f, const LUID* c = nullptr)
      : exe(std::move(e)), vfxDir(std::move(v)), format(f), layout(f), card_(c ? *c : cardInUse()) {
    if (!start()) state_ = kFailed;
  }

  ~Worker() {
    if (process_) {
      TerminateJobObject(job_, 0);
      WaitForSingleObject(process_, 1000);
    }
    if (base_) UnmapViewOfFile(base_);
    closeHandle(process_);
    closeHandle(job_);
    closeHandle(section_);
    closeHandle(request_);
    closeHandle(reply_);
  }

  Worker(const Worker&) = delete;
  Worker& operator=(const Worker&) = delete;

  uint8_t* base() const { return base_; }
  Header& header() const { return *reinterpret_cast<Header*>(base_); }

  // Asks without waiting whether the start is through.
  State state() {
    if (state_ == kStarting) {
      if (finished(0)) {
        state_ = kReady;
      } else if (exited() || header().status != 0 || GetTickCount64() - began_ > kStartLimitMs) {
        state_ = kFailed;
      }
    } else if (state_ == kReady && exited()) {
      state_ = kFailed;
    }
    return state_;
  }

  bool generate() {
    header().command = kGenerate;
    header().status = -1;
    SetEvent(request_);
    if (finished(kFrameLimitMs)) return true;
    state_ = kFailed;
    return false;
  }

  std::string error() const {
    if (!base_) return "could not start";
    const char* e = header().error;
    return std::string(e, strnlen(e, sizeof(header().error)));
  }

 private:
  const LUID card_;
  State state_ = kStarting;
  HANDLE job_ = nullptr, process_ = nullptr, section_ = nullptr, request_ = nullptr, reply_ = nullptr;
  uint8_t* base_ = nullptr;
  ULONGLONG began_ = 0;

  bool exited() const { return WaitForSingleObject(process_, 0) == WAIT_OBJECT_0; }

  bool finished(DWORD wait) {
    HANDLE both[] = {reply_, process_};
    return WaitForMultipleObjects(2, both, FALSE, wait) == WAIT_OBJECT_0 && header().status == 0;
  }

  bool start() {
    job_ = CreateJobObjectW(nullptr, nullptr);
    request_ = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    reply_ = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    section_ = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE,
                                  static_cast<DWORD>(layout.total >> 32), static_cast<DWORD>(layout.total), nullptr);
    if (!job_ || !request_ || !reply_ || !section_) return false;
    base_ = static_cast<uint8_t*>(MapViewOfFile(section_, FILE_MAP_ALL_ACCESS, 0, 0, 0));
    if (!base_) return false;

    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags =
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
    if (!SetInformationJobObject(job_, JobObjectExtendedLimitInformation, &limits, sizeof(limits))) return false;

    header().magic = kMagic;
    header().format = format;
    header().command = kInit;
    header().adapterLow = card_.LowPart;
    header().adapterHigh = card_.HighPart;
    if (!spawn()) return false;
    began_ = GetTickCount64();
    SetEvent(request_);
    return true;
  }

  // Starts the process with just these three handles, in the job before it
  // runs its first instruction.
  bool spawn() {
    HANDLE give[] = {section_, request_, reply_};
    SIZE_T size = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
    std::vector<uint8_t> room(size);
    auto* list = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(room.data());
    if (!InitializeProcThreadAttributeList(list, 1, 0, &size)) return false;

    std::wstring line = L"\"" + exe + L"\"";
    for (HANDLE h : give) {
      SetHandleInformation(h, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
      line += L" " + std::to_wstring(reinterpret_cast<uintptr_t>(h));
    }
    line += L" \"" + vfxDir + L"\"";

    STARTUPINFOEXW si{};
    si.StartupInfo.cb = sizeof(si);
    si.lpAttributeList = list;
    PROCESS_INFORMATION pi{};
    const bool ok =
        UpdateProcThreadAttribute(list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, give, sizeof(give), nullptr, nullptr) &&
        CreateProcessW(exe.c_str(), line.data(), nullptr, nullptr, TRUE,
                       CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT, nullptr, nullptr, &si.StartupInfo, &pi);
    for (HANDLE h : give) SetHandleInformation(h, HANDLE_FLAG_INHERIT, 0);
    DeleteProcThreadAttributeList(list);
    if (!ok) return false;

    process_ = pi.hProcess;
    const bool runs = AssignProcessToJobObject(job_, process_) && ResumeThread(pi.hThread) != DWORD(-1);
    if (!runs) TerminateProcess(process_, 1);
    CloseHandle(pi.hThread);
    return runs;
  }
};

} // namespace vfg
