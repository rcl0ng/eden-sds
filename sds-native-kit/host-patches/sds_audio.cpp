/** @file sds_audio.cpp Per-player process loopback for Windows 11, with no desktop mix fallback. */
#include "sds.h"
#include "sds_routes.h"
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>
#include <fstream>
#include <thread>
#include <deque>
#include <chrono>
#include <atomic>
#include <algorithm>
#include <cmath>
#include <cstdint>
namespace sds {
using Microsoft::WRL::ComPtr;
using Clock=std::chrono::steady_clock;
using namespace std::chrono_literals;
namespace {
  /// Completion event and COM lifetime for an outstanding WASAPI activation.
  struct Completion final : IActivateAudioInterfaceCompletionHandler, IAgileObject {
    std::atomic<ULONG> refs{1};
    HANDLE done=CreateEventW(nullptr,FALSE,FALSE,nullptr);
    HRESULT result=E_FAIL;
    ComPtr<IUnknown> unknown;
    ~Completion(){CloseHandle(done);}
    ULONG STDMETHODCALLTYPE AddRef() override{return ++refs;}
    ULONG STDMETHODCALLTYPE Release() override{auto n=--refs;if(!n) delete this;return n;}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void **pp) override{
      if(!pp)return E_POINTER;
      *pp=nullptr;
      if(id==__uuidof(IUnknown)||id==__uuidof(IActivateAudioInterfaceCompletionHandler))
        *pp=static_cast<IActivateAudioInterfaceCompletionHandler*>(this);
      else if(id==__uuidof(IAgileObject))*pp=static_cast<IAgileObject*>(this);
      else return E_NOINTERFACE;
      AddRef();return S_OK;
    }
    HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation *op) override{
      auto status=op->GetActivateResult(&result,&unknown);
      if(FAILED(status))result=status;
      SetEvent(done);return S_OK;
    }
  };
  /// One capture per Moonlight audio thread. Every source switch discards pending PCM.
  struct Loop {
    HRESULT com=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    ComPtr<IAudioClient> client;
    ComPtr<IAudioCaptureClient> feed;
    std::deque<float> pending;
    HANDLE process=nullptr;
    DWORD pid=0;
    int channels=2;
    uint64_t framesSeen=0,nonzeroSamples=0,silentFrames=0;
    float peak=0;
    Clock::time_point report=Clock::now();
    void log(const std::string &text){
      std::ofstream("config/audio"+std::to_string(player)+".log",std::ios::app)
        <<"SDS-Audio3 P"<<player<<" PID "<<pid<<" "<<text<<"\n";
    }
    void stats(){
      if(!pid)return;
      log("frames="+std::to_string(framesSeen)+" nonzero-samples="+std::to_string(nonzeroSamples)+
        " silent-frames="+std::to_string(silentFrames)+" peak="+std::to_string(peak));
    }
    Clock::time_point next=Clock::now(),poll{},retry{};
    void clear(){
      stats();
      framesSeen=nonzeroSamples=silentFrames=0;peak=0;report=Clock::now();
      feed.Reset();if(client)client->Stop();client.Reset();
      if(process)CloseHandle(process);
      process=nullptr;pending.clear();pid=0;
    }
    ~Loop(){clear();if(SUCCEEDED(com))CoUninitialize();}
    /// Activate only the selected process tree. Mirror the Windows SDK activation struct layout.
    HRESULT open(DWORD target){
      process=OpenProcess(SYNCHRONIZE|PROCESS_QUERY_LIMITED_INFORMATION,FALSE,target);
      if(!process)return E_ACCESSDENIED;
      WCHAR path[1024]{};DWORD n=1024;
      if(!QueryFullProcessImageNameW(process,0,path,&n))return E_FAIL;
      int role=absoluteRole(path);
      bool owned=audioProcess(player,target);
      if(role!=player || !owned){
        log("route denied target="+std::to_string(target)+" role="+std::to_string(role)+" owned="+std::to_string(owned));
        return E_ACCESSDENIED;
      }
      struct Params {DWORD type,pid,mode;} param{1,target,0};
      PROPVARIANT arg{};arg.vt=VT_BLOB;arg.blob.cbSize=sizeof(param);arg.blob.pBlobData=(BYTE*)&param;
      ComPtr<Completion> cb;cb.Attach(new Completion);
      ComPtr<IActivateAudioInterfaceAsyncOperation> op;
      HRESULT r=ActivateAudioInterfaceAsync(L"VAD\\Process_Loopback",__uuidof(IAudioClient),&arg,cb.Get(),&op);
      if(FAILED(r))return r;
      if(WaitForSingleObject(cb->done,1800)!=WAIT_OBJECT_0)return E_PENDING;
      if(FAILED(cb->result))return cb->result;
      if(!cb->unknown || FAILED(cb->unknown.As(&client)))return E_NOINTERFACE;
      WAVEFORMATEX fmt{WAVE_FORMAT_PCM,2,48000,192000,4,16,0};
      r=client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_LOOPBACK|AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM,200000,0,&fmt,nullptr);
      if(FAILED(r))return r;
      r=client->GetService(IID_PPV_ARGS(&feed));if(FAILED(r))return r;
      pid=target;r=client->Start();
      if(SUCCEEDED(r))log("process capture started (stereo 48000 Hz); desktop mix excluded");
      return r;
    }
    /// Pace silence while no game is running, and use bounded buffering during gameplay.
    void run(std::vector<float>& out){
      auto now=Clock::now();
      if(now>=poll){
        poll=now+150ms;
        DWORD target=audioTarget(player);
        if(target!=pid || (process&&WaitForSingleObject(process,0)!=WAIT_TIMEOUT)){
          clear();
          if(target && now>=retry){
            HRESULT r=open(target);
            std::ofstream("config/audio"+std::to_string(player)+".log",std::ios::app)<<"PID "<<target<<" WASAPI 0x"<<std::hex<<r<<"\n";
            if(FAILED(r)){clear();retry=now+1500ms;}
          }
        }
      }
      if(feed){
        for(int k=0;k<8;k++){
          BYTE *bytes=nullptr;UINT32 frames=0;DWORD flags=0;
          HRESULT r=feed->GetBuffer(&bytes,&frames,&flags,nullptr,nullptr);
          if(FAILED(r)){log("GetBuffer failed HRESULT="+std::to_string((unsigned long)r));clear();break;}
          if(!frames)break;
          framesSeen+=frames;
          if((flags&AUDCLNT_BUFFERFLAGS_SILENT)||!bytes)silentFrames+=frames;
          for(UINT32 i=0;i<frames*2;i++){
            float value=(flags&AUDCLNT_BUFFERFLAGS_SILENT)||!bytes?0.0f:reinterpret_cast<short*>(bytes)[i]/32768.0f;
            if(value!=0){++nonzeroSamples;peak=std::max(peak,std::abs(value));}
            pending.push_back(value);
          }
          feed->ReleaseBuffer(frames);
        }
      }
      if(feed && now-report>=10s){stats();report=now;}
      while(pending.size()>9600)pending.pop_front();
      for(size_t i=0;i<out.size()&&!pending.empty();++i){out[i]=pending.front();pending.pop_front();}
      if(now-next>30ms)next=Clock::now();
      next+=std::chrono::microseconds(out.size()*1000000/96000);
      std::this_thread::sleep_until(next);
    }
  };
}
void samples(std::vector<float>& out){thread_local Loop loop;loop.run(out);}
}
