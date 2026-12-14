#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include "modloader.h"
#include "display.hpp"
#include "controls.hpp"
#include <stdlib.h>

namespace {
using namespace bucket;
constexpr char MOD[]="BucketAngle";
const MLApi *ml;
uintptr_t game;
Dial dial{};
// Only the loader occupied by this player can receive corrections. Never
// dereference a cached pointer. Compare it to the current callback's machine.
using ActivateBody=void(*)(uintptr_t,uint32_t,bool);
using Hydraulics=void(*)(uintptr_t,uintptr_t,float,float,float,float,float);
void* original=nullptr;
alignas(8) volatile LONG64 armed=0;
volatile LONG available=0;
uintptr_t active(){return (uintptr_t)InterlockedCompareExchange64(&armed,0,0);}
// The input tick publishes a fresh activation even if two key presses
// arrive between physics steps. Only the loader simulation advances the
// timer. Never issue a delayed command to a replacement attachment.
alignas(8) volatile LONG64 startTool=0;
volatile LONG activation=0;
void arm(uintptr_t value){
    InterlockedExchange64(&armed,0);
    uintptr_t tool=value?read<uintptr_t>(value+dt020::attachment):0;
    InterlockedExchange64(&startTool,LONG64(tool));
    InterlockedIncrement(&activation);
    if(value)InterlockedExchange64(&armed,LONG64(value));
}
uintptr_t requestedTool(){return uintptr_t(InterlockedCompareExchange64(&startTool,0,0));}

void runHydraulics(uintptr_t m,uintptr_t physics,float lift,float tilt,float auxiliary,float gain,float dt){
    float out=tilt;
    if(m && active()==m){
        __try {
            static LONG seen=0;
            static ReturnToZero initial{};
            LONG seq=InterlockedCompareExchange(&activation,0,0);
            uintptr_t tool=requestedTool();
            if(seq!=seen){seen=seq;initial={tool,0.f};}
            if(initial.tool!=tool)initial.stop();
            out=correction(game,m,lift,tilt,gain,dt,&initial);
            if(active()!=m || seq!=InterlockedCompareExchange(&activation,0,0))out=tilt;
            // In the idle branch the game skips its normal body activation
            // before the hydraulic call. Repeat the native pair for the
            // new input, so a parked loader can respond with no lift input.
            if(physics && out!=tilt && lift==0.f && auxiliary==0.f){
                auto activate=(ActivateBody)(game+dt020::activateBody);
                activate(physics,read<uint32_t>(m+dt020::frontBody),true);
                activate(physics,read<uint32_t>(m+dt020::rearBody),true);
            }
        }
        __except(EXCEPTION_EXECUTE_HANDLER){arm(0);out=tilt;}
    }
    // The native function is always called exactly once, including manual override.
    ((Hydraulics)original)(m,physics,lift,out,auxiliary,gain,dt);
}
controls::Switch autoSwitch{};
volatile LONG actionRow=-1,pending=0,heldLast=0;
void *oldInit=nullptr,*oldPoll=nullptr,*oldDefault=nullptr;
void *oldMenu=nullptr,*oldContext=nullptr,*oldF1Filter=nullptr;
volatile LONG menuLogged=0,contextChecked=0;
using ParseSlot=bool(*)(uint8_t,uint8_t,const controls::View*,int,controls::Slot*);
using ParseSource=bool(*)(uint8_t,const controls::View*,controls::Source*);
bool parseDefault(uint8_t device,uint8_t kind,const controls::View* text,int alt,controls::Slot* slot){
    // The outer button parser refuses a modifier on a switch. For our
    // own default only, ask the game to parse the complete key combination.
    // This happens before the game copies defaults and reads user overrides.
    if(device==0 && kind==0 && alt==0 && text && slot &&
       text->str==autoSwitch.key.str && text->size==autoSwitch.key.size && text->size){
        auto source=slot->primary;
        if(!((ParseSource)(game+controls::parseSource))(device,text,&source))
            source=controls::factoryBinding().device[0].primary;
        slot->primary=source;
        return true;
    }
    return ((ParseSlot)oldDefault)(device,kind,text,alt,slot);
}
using GetRegistry=controls::Registry*(*)();
using GetBindings=controls::Bindings*(*)();
using F1Filter=bool(*)(const controls::Control*);
// The panel's second pass handles just a fixed set of stock switches.
// Admit our row in the first pass so the game's own slot lookup, key
// labels, layout and F1 minimize behavior are used for the active device.
bool includeF1Control(const controls::Control* row){
    if(controls::f1Row(*row))return true;
    return ((F1Filter)oldF1Filter)(row);
}
using Poll=void*(*)(void*,const controls::Bindings*,uint8_t,const void*,void*,void*,void*,float);
int installSwitch(controls::Registry* reg,controls::Bindings* loaded){
    int index=-1;
    __try {
        index=autoSwitch.add(reg,(controls::Alloc)(game+dt020::allocate),
                                 (controls::Free)(game+dt020::release),loaded);
    } __except(EXCEPTION_EXECUTE_HANDLER){index=-1;}
    LONG before=InterlockedExchange(&actionRow,index);
    if(index>=0 && index!=before)
        ml->Log(MOD,"Registered Loader / Switches / Bucket Auto Level, row %d (%s).",
                index,loaded?"existing bindings":"initialization");
    return index;
}
controls::Registry* registryForInit(){
    auto* reg=((GetRegistry)oldInit)();
    installSwitch(reg,nullptr);
    return reg;
}
// Verify against the live registry before the menu takes its row span.
// Skip all writes for an existing row, including one explicitly unbound.
void ensureSwitch(controls::Bindings* b,bool menu){
    if(!b)return;
    __try {
        auto* reg=((GetRegistry)(game+controls::getRegistry))();
        int index=installSwitch(reg,b);
        if(index<0){
            if(!InterlockedExchange(&menuLogged,-1))
                ml->Log(MOD,"Loader switch registration failed. Using the mod shortcut.");
            return;
        }
        if(menu && !InterlockedExchange(&menuLogged,1))
            ml->Log(MOD,"Controls menu read Bucket Auto Level at row %d.",index);
    } __except(EXCEPTION_EXECUTE_HANDLER){
        InterlockedExchange(&actionRow,-1);
    }
}
controls::Bindings* menuBindings(){
    auto* b=((GetBindings)oldMenu)();
    ensureSwitch(b,true);
    return b;
}
controls::Bindings* contextBindings(){
    auto* b=((GetBindings)oldContext)();
    if(b && !InterlockedCompareExchange(&contextChecked,1,0))ensureSwitch(b,false);
    return b;
}
void* pollControls(void* out,const controls::Bindings* bindings,uint8_t context,const void* input,
                   void* arg5,void* arg6,void* arg7,float dt){
    int row=InterlockedCompareExchange(&actionRow,0,0);
    if(row>=0){
        bool down=false;
        __try {down=controls::held(game,bindings,row,context,input);}
        __except(EXCEPTION_EXECUTE_HANDLER){down=false;}
        LONG previous=InterlockedExchange(&heldLast,down?1:0);
        if(context!=controls::loaderContext)InterlockedExchange(&pending,0);
        else if(down && !previous)InterlockedExchange(&pending,1);
    }
    return ((Poll)oldPoll)(out,bindings,context,input,arg5,arg6,arg7,dt);
}
void tick(uintptr_t site){
    __try {
        bool native=InterlockedCompareExchange(&actionRow,0,0)>=0;
        bool pressed=native?InterlockedExchange(&pending,0)!=0:ml->KeyPressed(MOD,"auto level")!=0;
        if(!pressed && !active())return;
        uintptr_t m=site?ml->Controlled(site):0;
        if(!wheel(game,m) || read<int>(site+dt020::playerMode)!=2){arm(0);return;}
        if(active()!=m)arm(0);
        if(!pressed && !active())return;
        if(!InterlockedCompareExchange(&available,0,0)){
            arm(0);
            if(pressed)ml->Toast("Auto level unavailable on this build");
            return;
        }
        int player=0;
        if(ml->Session(&player) && (player<0 || ml->Simulator(site,m)!=player)){
            arm(0);
            if(pressed)ml->Toast("Auto level needs local control of this loader");
            return;
        }
        if(!pressed && requestedTool()!=read<uintptr_t>(m+dt020::attachment))
            InterlockedExchange64(&startTool,0);
        if(pressed){
            bool on=active()!=m;
            arm(on?m:0);
            ml->Toast(!on?"Auto level OFF":requestedTool()?
                      "Auto level ON - returning to 0 degrees":"Auto level ON - no attachment");
        }
    } __except(EXCEPTION_EXECUTE_HANDLER){arm(0);}
}
// The game's private file buffer uses the 64-bit libstdc++ string layout.
// Use the same CRT allocator as the game's string operator new and delete.
struct Buffer { uint8_t* data;size_t size;size_t capacity;uintptr_t unused; };
using ReadMesh=bool(*)(const void*,Buffer*);
using DrawLoader=void(*)(uintptr_t,const LiveMesh*,uint32_t,uintptr_t,uintptr_t,uintptr_t,ItemList*);
using ReadCoarse=bool(*)(const void*,uint64_t,LiveMesh*,void*);
using GameAlloc=void*(*)(size_t);
using GameFree=void(*)(void*);
void *oldReader=nullptr,*oldDraw=nullptr,*oldCoarse=nullptr;
volatile LONG posted=0,fitNotice=0;
void modify(Buffer& file){
    if(!file.data || file.data==(uint8_t*)&file.capacity || file.size>file.capacity)return;
    Asset a{};
    Fit mount{};
    if(!a.parse(file.data,file.size))return;
    if(!fit(a,mount)){
        if(a.find("cab_lever_lift")>=0 && !InterlockedExchange(&fitNotice,1))
            ml->Log(MOD,"No usable cab roof on this model. Left the original mesh intact.");
        return;
    }
    size_t n=file.size+addedBytes(a,dial);
    uint8_t* data=(uint8_t*)((GameAlloc)(game+dt020::allocate))(n+1);
    if(!data)return;
    assemble(a,dial,mount,data);data[n]=0;
    auto* before=file.data;
    file.data=data;file.size=n;file.capacity=n;
    ((GameFree)(game+dt020::release))(before);
    ml->Log(MOD,"Mounted overhead instrument on %s at %.3f %.3f %.3f m.",
            mount.metal?"roof":"cab volume",double(mount.roof.x),double(mount.roof.y),double(mount.roof.z));
}
bool loadMesh(const void* path,Buffer* out){
    bool result=((ReadMesh)oldReader)(path,out);
    if(result && out){
        __try {modify(*out);}
        __except(EXCEPTION_EXECUTE_HANDLER){ml->Log(MOD,"Unable to fit the overhead gauge to this model.");}
    }
    return result;
}
// The stock DIGC file contains two lower-detail runs per ORIGINAL range.
// During this synchronous load only, present its matching range prefix.
// The file hash and native checks are unchanged. The new instrument has
// no coarse triangles and is only detailed up close.
bool loadCoarse(const void* file,uint64_t hash,LiveMesh* mesh,void* error){
    auto originalReader=(ReadCoarse)oldCoarse;
    unsigned start=0;
    if(!mesh || !panelRange(*mesh,start))return originalReader(file,hash,mesh,error);
    auto end=mesh->rangeEnd;
    bool ok=false;
    __try {
        mesh->rangeEnd=mesh->ranges+44*start;
        ok=originalReader(file,hash,mesh,error);
    } __finally {
        mesh->rangeEnd=end;
    }
    return ok;
}
void drawLoader(uintptr_t spec,const LiveMesh* mesh,uint32_t model,uintptr_t frames,
                uintptr_t mask,uintptr_t machine,ItemList* list){
    size_t prior=list?(uintptr_t(list->end)-uintptr_t(list->first))/sizeof(Item):0;
    ((DrawLoader)oldDraw)(spec,mesh,model,frames,mask,machine,list);
    __try {
        if(display(game,machine,mesh,list,prior,active()==machine) &&
           !InterlockedCompareExchange(&posted,1,0))
            ml->Log(MOD,"First 3D cab instrument submitted with the wheel loader.");
    } __except(EXCEPTION_EXECUTE_HANDLER){arm(0);}
}
bool matches(){
    static const unsigned char pose[]={0xc5,0xf8,0x10,0x9b,0x60,0x12,0x00,0x00};
    static const unsigned char memory[]={0xff,0x25,0x1a,0x2c,0x85,0,0x90,0x90,0xff,0x25,0x1a,0x2c,0x85,0};
    static const unsigned char payload[]={0xc5,0x7a,0x10,0x86,0x80,0x12,0,0};
    return !memcmp(ml->game+dt020::release,memory,sizeof memory)
        && !memcmp(ml->game+0x10cd008,payload,sizeof payload)
        && read<uint8_t>(game+0x3316b7)==0xe8 && read<int32_t>(game+0x3316b8)==int(dt020::activateBody-0x3316bc)
        && read<uint8_t>(game+0x3316cb)==0xe8 && read<int32_t>(game+0x3316cc)==int(dt020::activateBody-0x3316d0)
        && !memcmp(ml->game+0x3314ec,pose,sizeof pose)
        && read<uintptr_t>(game+dt020::wheelLoader+0x18)==game+0x330f30
        && read<uintptr_t>(game+dt020::wheelLoader+0x1e0)==game+0x32b030
        && read<uintptr_t>(game+dt020::toolInterface+0x70)==game+0x1b92320;
}
}
extern "C" BOOL WINAPI DllMain(HINSTANCE,DWORD reason,LPVOID){
    if(reason!=DLL_PROCESS_ATTACH)return TRUE;
    ml=MLBind();
    if(!ml||ml->version<5)return TRUE;
    if(!ml->engine||!ml->game||!ml->game_id||strcmp(ml->game_id,"5c25db8fe242")){
        ml->Log(MOD,"This mod requires Dirt Town 0.2.0 build 5c25db8fe242.");
        return TRUE;
    }
    game=(uintptr_t)ml->game;
    __try {
        if(!matches()||!ml->HookCall||!dial.build()){
            ml->Log(MOD,"Cab layout or mesh check failed. Mod inactive.");return TRUE;
        }
        bool lod=ml->HookCall(MOD,dt020::coarseCall,dt020::readCoarse,(void*)loadCoarse,&oldCoarse)&&oldCoarse;
        if(!lod)ml->Log(MOD,"Stock distance mesh support unavailable.");
        bool roof=ml->HookCall(MOD,dt020::loaderDrawCall,dt020::drawParts,(void*)drawLoader,&oldDraw) &&
                  oldDraw && ml->HookCall(MOD,dt020::meshReadCall,dt020::readFile,(void*)loadMesh,&oldReader) && oldReader;
        bool ready=ml->Session&&ml->Simulator&&ml->Subscribe(MOD,ML_TICK,(void*)tick) &&
                   ml->HookCall(MOD,dt020::hydraulicCall,dt020::hydraulicUpdate,
                                (void*)runHydraulics,&original) && original;
        InterlockedExchange(&available,ready?1:0);
        // Never skip the menu hook just because bindings already exist.
        bool poll=ml->HookCall(MOD,controls::inputSite,controls::collectInputs,
                               (void*)pollControls,&oldPoll) && oldPoll;
        bool menu=poll && ml->HookCall(MOD,controls::menuSite,controls::getBindings,
                                       (void*)menuBindings,&oldMenu) && oldMenu;
        bool context=poll && ml->HookCall(MOD,controls::contextSite,controls::getBindings,
                                         (void*)contextBindings,&oldContext) && oldContext;
        bool init=poll && ml->HookCall(MOD,controls::defaultSite,controls::parseSlot,
                                      (void*)parseDefault,&oldDefault) && oldDefault &&
                          ml->HookCall(MOD,controls::initSite,controls::getRegistry,
                                      (void*)registryForInit,&oldInit) && oldInit;
        bool f1=poll && ml->HookCall(MOD,controls::f1Site,controls::f1Filter,
                                    (void*)includeF1Control,&oldF1Filter) && oldF1Filter;
        ml->Log(MOD,"Bucket Auto Level hooks: init=%d menu=%d context=%d input=%d F1=%d.",init,menu,context,poll,f1);
        ml->Log(MOD,"v1.3.2 overhead mount %s. Auto level %s.",
                roof?"ready":"unavailable",ready?"available, initially off":"unavailable");
    } __except(EXCEPTION_EXECUTE_HANDLER){arm(0);ml->Log(MOD,"Could not initialize the cab instrument.");}
    return TRUE;
}
