#include "window_drag.h"

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>

#include <cstring>
#include <memory>
#include <string>

namespace {

std::wstring Utf8ToWide(const std::string& text) {
  if (text.empty()) return std::wstring();
  int chars = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (chars <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(chars), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, wide.data(), chars);
  while (!wide.empty() && wide.back() == L'\0') wide.pop_back();
  return wide;
}

HGLOBAL BuildHdrop(const std::wstring& path) {
  const size_t chars = path.size() + 2;
  const SIZE_T bytes = sizeof(DROPFILES) + chars * sizeof(wchar_t);
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, bytes);
  if (mem == nullptr) return nullptr;
  auto* drop = static_cast<DROPFILES*>(GlobalLock(mem));
  if (drop == nullptr) {
    GlobalFree(mem);
    return nullptr;
  }
  drop->pFiles = sizeof(DROPFILES);
  drop->fWide = TRUE;
  auto* dest = reinterpret_cast<wchar_t*>(reinterpret_cast<char*>(drop) +
                                          sizeof(DROPFILES));
  memcpy(dest, path.c_str(), path.size() * sizeof(wchar_t));
  GlobalUnlock(mem);
  return mem;
}

class FormatEnumerator : public IEnumFORMATETC {
 public:
  explicit FormatEnumerator(FORMATETC format) : format_(format) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IEnumFORMATETC) {
      *object = static_cast<IEnumFORMATETC*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return InterlockedIncrement(&refs_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    LONG refs = InterlockedDecrement(&refs_);
    if (refs == 0) delete this;
    return static_cast<ULONG>(refs);
  }

  HRESULT STDMETHODCALLTYPE Next(ULONG count, FORMATETC* out, ULONG* fetched) override {
    if (out == nullptr) return E_POINTER;
    ULONG wrote = 0;
    if (index_ == 0 && count > 0) {
      out[0] = format_;
      index_ = 1;
      wrote = 1;
    }
    if (fetched != nullptr) *fetched = wrote;
    return wrote == count ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Skip(ULONG count) override {
    index_ += count;
    return index_ <= 1 ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Reset() override {
    index_ = 0;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Clone(IEnumFORMATETC** out) override {
    if (out == nullptr) return E_POINTER;
    auto* copy = new FormatEnumerator(format_);
    copy->index_ = index_;
    *out = copy;
    return S_OK;
  }

 private:
  FORMATETC format_;
  ULONG index_ = 0;
  LONG refs_ = 1;
};

class FileDataObject : public IDataObject {
 public:
  explicit FileDataObject(std::wstring path) : path_(std::move(path)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDataObject) {
      *object = static_cast<IDataObject*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return InterlockedIncrement(&refs_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    LONG refs = InterlockedDecrement(&refs_);
    if (refs == 0) delete this;
    return static_cast<ULONG>(refs);
  }

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* format, STGMEDIUM* medium) override {
    if (!Accepts(format) || medium == nullptr) return DV_E_FORMATETC;
    HGLOBAL mem = BuildHdrop(path_);
    if (mem == nullptr) return E_OUTOFMEMORY;
    medium->tymed = TYMED_HGLOBAL;
    medium->hGlobal = mem;
    medium->pUnkForRelease = nullptr;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GetDataHere(FORMATETC*, STGMEDIUM*) override {
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE QueryGetData(FORMATETC* format) override {
    return Accepts(format) ? S_OK : DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetCanonicalFormatEtc(FORMATETC*, FORMATETC* out) override {
    if (out != nullptr) out->ptd = nullptr;
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE SetData(FORMATETC*, STGMEDIUM*, BOOL) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE EnumFormatEtc(DWORD direction,
                                          IEnumFORMATETC** enumerator) override {
    if (enumerator == nullptr) return E_POINTER;
    if (direction != DATADIR_GET) {
      *enumerator = nullptr;
      return E_NOTIMPL;
    }
    FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    *enumerator = new FormatEnumerator(format);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DAdvise(FORMATETC*, DWORD, IAdviseSink*, DWORD*) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

  HRESULT STDMETHODCALLTYPE DUnadvise(DWORD) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

  HRESULT STDMETHODCALLTYPE EnumDAdvise(IEnumSTATDATA**) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

 private:
  static bool Accepts(const FORMATETC* format) {
    return format != nullptr && format->cfFormat == CF_HDROP &&
           (format->tymed & TYMED_HGLOBAL) != 0 &&
           format->dwAspect == DVASPECT_CONTENT;
  }

  std::wstring path_;
  LONG refs_ = 1;
};

class FileDropSource : public IDropSource {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** object) override {
    if (object == nullptr) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropSource) {
      *object = static_cast<IDropSource*>(this);
      AddRef();
      return S_OK;
    }
    *object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return InterlockedIncrement(&refs_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    LONG refs = InterlockedDecrement(&refs_);
    if (refs == 0) delete this;
    return static_cast<ULONG>(refs);
  }

  HRESULT STDMETHODCALLTYPE QueryContinueDrag(BOOL escape, DWORD keys) override {
    if (escape) return DRAGDROP_S_CANCEL;
    if ((keys & MK_LBUTTON) == 0) return DRAGDROP_S_DROP;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GiveFeedback(DWORD) override {
    return DRAGDROP_S_USEDEFAULTCURSORS;
  }

 private:
  LONG refs_ = 1;
};

bool StartFileDrag(const std::string& path) {
  std::wstring wide = Utf8ToWide(path);
  if (wide.empty()) return false;
  HRESULT ole = OleInitialize(nullptr);
  bool balance = SUCCEEDED(ole);
  auto* data = new FileDataObject(std::move(wide));
  auto* source = new FileDropSource();
  DWORD effect = DROPEFFECT_NONE;
  HRESULT drag = DoDragDrop(data, source, DROPEFFECT_COPY, &effect);
  data->Release();
  source->Release();
  if (balance) OleUninitialize();
  return drag == DRAGDROP_S_DROP || drag == DRAGDROP_S_CANCEL;
}

}  // namespace

void RegisterWindowDrag(flutter::FlutterEngine* engine) {
  if (engine == nullptr) return;
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      channel;
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "devinorium/window_drag",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "start") {
          result->NotImplemented();
          return;
        }
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        const std::string* path = nullptr;
        if (args != nullptr) {
          auto found = args->find(flutter::EncodableValue("path"));
          if (found != args->end()) path = std::get_if<std::string>(&found->second);
        }
        bool started = path != nullptr && StartFileDrag(*path);
        if (channel != nullptr) {
          channel->InvokeMethod("ended",
                                std::make_unique<flutter::EncodableValue>());
        }
        result->Success(flutter::EncodableValue(started));
      });
}
