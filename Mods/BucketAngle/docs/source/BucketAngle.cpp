#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include "modloader.h"
#include "display.hpp"
#include "controls.hpp"
#include "discovery.hpp"
#include "bucket_rest.hpp"
#include <stdlib.h>

namespace {
using namespace bucket;
constexpr char MOD[]="BucketAngle";
const MLApi *ml;
uintptr_t game;
controls::Alloc gameAlloc=nullptr;
controls::Free gameFree=nullptr;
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
    uintptr_t tool=value?read<uintptr_t>(value+layout.attachment):0;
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
                auto activate=(ActivateBody)(game+layout.activateBody);
                activate(physics,read<uint32_t>(m+layout.frontBody),true);
                activate(physics,read<uint32_t>(m+layout.rearBody),true);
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
        if(!((ParseSource)(game+layout.parseSource))(device,text,&source))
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
        index=autoSwitch.add(reg,gameAlloc,gameFree,loaded);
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
        auto* reg=((GetRegistry)(game+layout.getRegistry))();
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
        if(!wheel(game,m) || read<int>(site+layout.playerMode)!=2){arm(0);return;}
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
        if(!pressed && requestedTool()!=read<uintptr_t>(m+layout.attachment))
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
using ReadMesh=uintptr_t(*)(const void*,Buffer*);
using DrawLoader=void(*)(uintptr_t,const LiveMesh*,uint32_t,uintptr_t,uintptr_t,uintptr_t,ItemList*);
using ReadCoarse=bool(*)(const void*,uint64_t,LiveMesh*,void*);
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
    uint8_t* data=(uint8_t*)gameAlloc(n+1);
    if(!data)return;
    assemble(a,dial,mount,data);data[n]=0;
    auto* before=file.data;
    file.data=data;file.size=n;file.capacity=n;
    gameFree(before);
    ml->Log(MOD,"Mounted overhead instrument on %s at %.3f %.3f %.3f m.",
            mount.metal?"roof":"cab volume",double(mount.roof.x),double(mount.roof.y),double(mount.roof.z));
}
uintptr_t loadMesh(const void* path,Buffer* out){
    // Mod Loader forwards the full return register. The game tests AL.
    uintptr_t result=((ReadMesh)oldReader)(path,out);
    if((result&0xff) && out){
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
// Only recognize a redirected reader when the destination is executable
// code in the same loaded DLL as the Mod Loader API. Never call it directly.
bool loaderOwnsReader(uintptr_t address){
    MEMORY_BASIC_INFORMATION api{},reader{};
    if(!VirtualQuery((const void*)ml->HookCall,&api,sizeof api) ||
       !VirtualQuery((const void*)address,&reader,sizeof reader))return false;
    constexpr DWORD code=PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
    return reader.State==MEM_COMMIT && reader.Type==MEM_IMAGE && api.AllocationBase &&
           reader.AllocationBase==api.AllocationBase && !(reader.Protect&PAGE_GUARD) &&
           (reader.Protect&code)!=0;
}
soil::Layout dirt{};
soil::Settlement settling{};
soil::RestLayout restLayout{};
// All discovery happens here, before the first subscription or hook.
// The module is already mapped and relocated by Windows.
bool resolve(){
    if(game!=(uintptr_t)GetModuleHandleW(nullptr))return false;
    const auto* dos=(const IMAGE_DOS_HEADER*)game;
    if(dos->e_magic!=IMAGE_DOS_SIGNATURE || dos->e_lfanew<64 || dos->e_lfanew>0x10000)return false;
    const auto* nt=(const IMAGE_NT_HEADERS64*)(game+dos->e_lfanew);
    discovery::Image im{};
    if(!im.init(ml->game,nt->OptionalHeader.SizeOfImage,game))return false;
    layout=discovery::discover(im,loaderOwnsReader);
    __try {dirt=soil::locate(im);}
    __except(EXCEPTION_EXECUTE_HANDLER){dirt={};}
    __try {settling=soil::locateSettlement(im,dirt);}
    __except(EXCEPTION_EXECUTE_HANDLER){settling={};}
    __try {restLayout=soil::locateRest(im,dirt);}
    __except(EXCEPTION_EXECUTE_HANDLER){restLayout={};}
    if(layout.mallocIAT && layout.freeIAT){
        gameAlloc=read<controls::Alloc>(game+layout.mallocIAT);
        gameFree=read<controls::Free>(game+layout.freeIAT);
    }
    return layout.instruments || layout.autoLevel;
}
template<class T>bool install(uint32_t site,uint32_t dest,T replacement,void** saved){
    return site && dest && ml->HookCall(MOD,site,dest,(void*)replacement,saved) && *saved;
}
// World updates are single-threaded in the supported builds. Keep the two
// callbacks serialized and pass through on reentry, faults or partial install.
soil::Guard parking{};
using SoilStep=void(*)(uintptr_t);
void *oldMerge=nullptr,*oldDeposit=nullptr;
void *oldEarly=nullptr,*oldPhase=nullptr;
volatile LONG grainsOn=0,grainThread=0;
bool retained=false,sideSeen=false,exitSeen=false,pairedSeen=false,blend=true;
bool dampBanks=true,watchSeen=false,reportedPulse=false;
bool settleBanks=true,roomSeen=false,fillSeen=false,dozerSeen=false;
uint32_t lastPulseTick=0;
// These two sites are nested in the normal deposit call. Only handle the
// currently active host or single player pass on its own simulation thread.
void preserveLoose(uintptr_t site){
    if(InterlockedCompareExchange(&grainThread,0,0)!=LONG(GetCurrentThreadId()))return;
    __try {
        auto n=parking.retain(site,dirt,settling,(soil::Surface)(game+dirt.getCell));
        if(n && !retained){
            retained=true;
            ml->Log(MOD,"Dirt Physics deferred %u elevated grain conversions in the first batch at tick %u.",n,parking.loose.tick);
        }
    } __except(EXCEPTION_EXECUTE_HANDLER){
        InterlockedExchange(&grainThread,0);
        InterlockedExchange(&grainsOn,0);
        ml->Log(MOD,"Dirt Physics loose grain handling stopped after an invalid request.");
    }
}
void earlySettle(uintptr_t site){
    preserveLoose(site);
    ((SoilStep)oldEarly)(site);
}
void settlePhase(uintptr_t site,uint32_t phase){
    if(phase==5)preserveLoose(site);
    ((void(*)(uintptr_t,uint32_t))oldPhase)(site,phase);
}
volatile LONG soilOn=0,soilBusy=0;
bool guarded=false,tracks=false,capped=false,unavailable=false,guest=false;
void soilFault(){
    InterlockedExchange(&grainThread,0);
    InterlockedExchange(&soilOn,0);
    parking.reset();
    ml->Log(MOD,"Dirt Physics stopped after an invalid soil access. Cab and auto level unchanged.");
}
void undoSoil(){
    __try {parking.changes.undo();}
    __except(EXCEPTION_EXECUTE_HANDLER){soilFault();}
}
void beforeSoil(uintptr_t site,bool merge){
    __try {
        int player=-1;
        int session=ml->Session(&player);
        if(!soil::owner(session,player)){
            parking.reset();
            if(!guest)ml->Log(MOD,"Dirt Physics passive on this client. The host owns the ground.");
            guest=true;
            return;
        }
        guest=false;
        if(merge){
            if(!parking.prepare(site,dirt,(soil::Surface)(game+dirt.getCell),blend,dampBanks,settleBanks)){
                parking.release(site,dirt);
                if(!unavailable)ml->Log(MOD,"Dirt Physics skipped an unverified grid or contact list.");
                unavailable=true;
                return;
            }
            if(!tracks && parking.last().rollers){
                tracks=true;
                ml->Log(MOD,"Dirt Physics anchored tracks at tick %u. Rollers %u, total protected cells %u.",
                    parking.last().site.tick,parking.last().rollers,parking.last().held);
            }
            if(!pairedSeen && parking.last().paired){
                pairedSeen=true;
                ml->Log(MOD,"Dirt Physics underbody protection ready at tick %u.",parking.last().site.tick);
            }
            if(!exitSeen && parking.last().exits){
                exitSeen=true;
                ml->Log(MOD,"Dirt Physics drive-off protection active at tick %u.",parking.last().site.tick);
            }
            if(!sideSeen && parking.last().sideCount){
                sideSeen=true;
                ml->Log(MOD,"Dirt Physics compact pile blend active at tick %u. Exterior cells %u.",
                        parking.last().site.tick,parking.last().sideCount);
            }
            const auto& bank=parking.last();
            if(!dozerSeen && bank.dozerEdges){
                dozerSeen=true;
                ml->Log(MOD,"Dirt Physics dozer bank taper active at tick %u. Exterior cells %u, rear cells %u.",
                        bank.site.tick,bank.dozerEdges,soil::Guard::rearEdges(bank));
            }
            if(!roomSeen && bank.opened){
                roomSeen=true;
                ml->Log(MOD,"Dirt Physics bank settling opened at tick %u. Higher ground alongside the track.",bank.site.tick);
            }
            if(!fillSeen && bank.aboveProfile){
                fillSeen=true;
                ml->Log(MOD,"Dirt Physics bank fill observed at tick %u. Exterior surface above the initial limit.",bank.site.tick);
            }
            if(!watchSeen && bank.watching){
                watchSeen=true;
                ml->Log(MOD,"Dirt Physics pile damping ready. Monitoring %u cells beside parked tracks.",bank.watching);
            }
            if(bank.pulses && (!reportedPulse || bank.site.tick-lastPulseTick>=300)){
                reportedPulse=true;lastPulseTick=bank.site.tick;
                auto p=soil::Guard::cellCenter(bank.site,bank.pulseId);
                ml->Log(MOD,"Dirt Physics pile damping at tick %u. X %.3f Z %.3f, low %.3f m, peak %.3f m. Cells currently limited %u.",
                    bank.site.tick,p.x,p.z,bank.pulseLow,bank.pulseHigh,bank.limited);
            }
            if(!guarded && parking.last().held){
                guarded=true;
                ml->Log(MOD,"Dirt Physics protecting %u stationary contact cells.",parking.last().held);
            }
        }else{
            bool loose=InterlockedCompareExchange(&grainsOn,0,0)!=0;
            parking.deposit(site,dirt,loose);
            if(loose && parking.loose.size)
                InterlockedExchange(&grainThread,LONG(GetCurrentThreadId()));
            if(!capped && parking.changes.count){
                capped=true;
                ml->Log(MOD,"Dirt Physics applied parked limits during soil deposition.");
            }
        }
    } __except(EXCEPTION_EXECUTE_HANDLER){
        undoSoil();
        soilFault();
    }
}
void soilStep(uintptr_t site,bool merge){
    auto native=(SoilStep)(merge?oldMerge:oldDeposit);
    if(!InterlockedCompareExchange(&soilOn,0,0) || InterlockedCompareExchange(&soilBusy,1,0)){
        native(site);
        return;
    }
    __try {
        beforeSoil(site,merge);
        native(site);
    } __finally {
        InterlockedExchange(&grainThread,0);
        parking.loose.finish();
        undoSoil();
        InterlockedExchange(&soilBusy,0);
    }
}
void pressureStep(uintptr_t world){soilStep(world,true);}
void depositStep(uintptr_t world){soilStep(world,false);}
// Separate hook for the grain-to-body reaction, before the pressure
// pass. A failure here must not disable the ground or instrument hooks.
soil::BucketRest bucketRest{};
void* oldReaction=nullptr;
volatile LONG restOn=0,restBusy=0;
bool restSeen=false,quietSeen=false;
void restFault(){
    InterlockedExchange(&restOn,0);
    ml->Log(MOD,"Dirt Physics excavator rest stopped after an invalid physics input.");
}
void prepareRest(uintptr_t site){
    __try {
        int player=-1;
        int session=ml->Session(&player);
        bucketRest.prepare(site,dirt,restLayout,(soil::Active)(game+restLayout.active),session,player);
    } __except(EXCEPTION_EXECUTE_HANDLER){restFault();}
}
void restoreRest(){
    __try {bucketRest.restore();}
    __except(EXCEPTION_EXECUTE_HANDLER){restFault();}
}
void reactionStep(uintptr_t site){
    auto native=(SoilStep)oldReaction;
    if(!InterlockedCompareExchange(&soilOn,0,0) || !InterlockedCompareExchange(&restOn,0,0) ||
       InterlockedCompareExchange(&restBusy,1,0)){
        native(site);
        return;
    }
    __try {
        prepareRest(site);
        native(site);
    } __finally {
        restoreRest();
        InterlockedExchange(&restBusy,0);
    }
    if(!restSeen && bucketRest.armed){
        restSeen=true;
        ml->Log(MOD,"Dirt Physics steady excavator bucket load at tick %u.",bucketRest.lastTick);
    }
    if(!quietSeen && bucketRest.quiet){
        quietSeen=true;
        ml->Log(MOD,"Dirt Physics skipped a sleeping excavator bucket push at tick %u.",bucketRest.lastTick);
    }
}
void startSoil(){
    __try {
        char configured[32]{};
        if(ml->Setting)ml->Setting(MOD,"dirt physics",configured,sizeof configured);
        configured[sizeof configured-1]=0;
        if(*configured && strcmp(configured,"1") && _stricmp(configured,"on") && _stricmp(configured,"true")){
            ml->Log(MOD,"Dirt Physics off in BucketAngle.ini.");
            return;
        }
        if(!dirt.ready() || !ml->Session){
            ml->Log(MOD,"Dirt Physics off. Soil layout or session API unverified.");
            return;
        }
        if(!install(dirt.mergeSite,dirt.merge,pressureStep,&oldMerge) ||
           !install(dirt.depositSite,dirt.deposit,depositStep,&oldDeposit)){
            ml->Log(MOD,"Dirt Physics off. Both soil hooks are required.");
            return;
        }
        char loose[32]{};
        if(ml->Setting)ml->Setting(MOD,"loose dirt",loose,sizeof loose);
        loose[sizeof loose-1]=0;
        bool enabled=!*loose || !_stricmp(loose,"on") || !_stricmp(loose,"true") || !strcmp(loose,"1");
        char profile[32]{};
        if(ml->Setting)ml->Setting(MOD,"pile blend",profile,sizeof profile);
        profile[sizeof profile-1]=0;
        blend=!*profile || !_stricmp(profile,"on") || !_stricmp(profile,"true") || !strcmp(profile,"1");
        char damping[32]{};
        if(ml->Setting)ml->Setting(MOD,"pile damping",damping,sizeof damping);
        damping[sizeof damping-1]=0;
        dampBanks=!*damping || !_stricmp(damping,"on") || !_stricmp(damping,"true") || !strcmp(damping,"1");
        char bank[32]{};
        if(ml->Setting)ml->Setting(MOD,"bank settling",bank,sizeof bank);
        bank[sizeof bank-1]=0;
        settleBanks=!*bank || !_stricmp(bank,"on") || !_stricmp(bank,"true") || !strcmp(bank,"1");
        bool grains=enabled && settling.ready() &&
            install(settling.earlySite,settling.early,earlySettle,&oldEarly) &&
            install(settling.phaseSite,settling.phase,settlePhase,&oldPhase);
        InterlockedExchange(&grainsOn,grains?1:0);
        ml->Log(MOD,"Dirt Physics track edges tapered. Loose grains %s.",
                grains?"ready":enabled?"unavailable on this layout":"off in settings");
        if(!blend)ml->Log(MOD,"Dirt Physics pile blend off in settings.");
        if(blend && settleBanks && !dirt.dozers)
            ml->Log(MOD,"Dirt Physics dozer list unverified. Using the standard tracked profile.");
        char rest[32]{};
        if(ml->Setting)ml->Setting(MOD,"excavator rest",rest,sizeof rest);
        rest[sizeof rest-1]=0;
        bool requested=!*rest || !_stricmp(rest,"on") || !_stricmp(rest,"true") || !strcmp(rest,"1");
        bool ready=requested && restLayout.ready() &&
            install(restLayout.site,restLayout.push,reactionStep,&oldReaction);
        InterlockedExchange(&restOn,ready?1:0);
        ml->Log(MOD,"Dirt Physics excavator rest %s.",
                ready?"ready":requested?"unavailable on this layout":"off in settings");
        InterlockedExchange(&soilOn,1);
        ml->Log(MOD,"Dirt Physics ready. Single player and host, %u stationary ticks.",soil::stableTicks);
    } __except(EXCEPTION_EXECUTE_HANDLER){soilFault();}
}
void start(){
    LARGE_INTEGER freq{},before{},after{};
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&before);
    bool usable=resolve();
    QueryPerformanceCounter(&after);
    ml->Log(MOD,"v2.1.9 game %s. Startup discovery %.2f ms. Cab=%d payload=%d labels=%d hydraulics=%d controls=%d F1=%d.",
            ml->game_id?ml->game_id:"unknown",
            freq.QuadPart?1000.0*(after.QuadPart-before.QuadPart)/freq.QuadPart:0.0,
            layout.instruments,layout.payloadKg!=0,layout.toolInterface!=0,layout.autoLevel,
            layout.controls,layout.f1Site!=0);
    ml->Log(MOD,"Cab checks: reader=%s draw=%d distance=%d heap=%d.",
            layout.loaderReader?"Mod Loader":layout.readFile?"game":"unverified",
            layout.drawParts!=0,layout.readCoarse!=0,gameAlloc && gameFree);
    startSoil();
    if(!usable){
        ml->Log(MOD,"Wheel loader layout unavailable. Gauges and auto level off.");
        return;
    }
    // Hook the mesh reader last so that partial setup cannot append geometry
    // without a matching draw callback and distance-mesh reader.
    bool roof=layout.instruments && gameAlloc && gameFree && dial.build() &&
        install(layout.coarseCall,layout.readCoarse,loadCoarse,&oldCoarse) &&
        install(layout.loaderDrawCall,layout.drawParts,drawLoader,&oldDraw) &&
        install(layout.meshReadCall,layout.readFile,loadMesh,&oldReader);
    if(roof)ml->Log(MOD,"Cab hooks ready. Waiting for the wheel loader model.");
    else ml->Log(MOD,"Cab instruments unavailable. Leaving the original mesh intact.");
    if(roof && !layout.payloadKg)ml->Log(MOD,"Payload field unverified. Showing dashes.");
    bool ready=layout.autoLevel && ml->Session && ml->Simulator && ml->Controlled &&
        ml->Toast && ml->KeyPressed && ml->Subscribe && ml->Subscribe(MOD,ML_TICK,(void*)tick) &&
        install(layout.hydraulicCall,layout.hydraulicUpdate,runHydraulics,&original);
    InterlockedExchange(&available,ready?1:0);
    if(!ready){
        ml->Log(MOD,"Auto level off. Hydraulics or local simulation checks unavailable.");
        return;
    }
    // Without a verified controls ABI, the normal loader shortcut still works.
    // Install the default parser before any callback that can add the new row.
    bool poll=layout.controls && gameAlloc && gameFree &&
        install(layout.inputSite,layout.collectInputs,pollControls,&oldPoll) &&
        install(layout.defaultSite,layout.parseSlot,parseDefault,&oldDefault);
    bool menu=poll && install(layout.menuSite,layout.getBindings,menuBindings,&oldMenu);
    bool context=poll && install(layout.contextSite,layout.getBindings,contextBindings,&oldContext);
    bool init=poll && install(layout.initSite,layout.getRegistry,registryForInit,&oldInit);
    bool f1=(menu || context || init) && install(layout.f1Site,layout.f1Filter,includeF1Control,&oldF1Filter);
    if(!(menu || context || init))ml->Log(MOD,"Native control unavailable. Using the mod shortcut.");
    ml->Log(MOD,"Bucket Auto Level hooks: init=%d menu=%d context=%d input=%d F1=%d.",init,menu,context,poll,f1);
    ml->Log(MOD,"Overhead mount %s. Auto level available, initially off.",roof?"ready":"unavailable");
}
}
extern "C" BOOL WINAPI DllMain(HINSTANCE,DWORD reason,LPVOID){
    if(reason!=DLL_PROCESS_ATTACH)return TRUE;
    ml=MLBind();
    if(!ml || ml->version<5 || !ml->Log)return TRUE;
    if(!ml->engine || !ml->game || !ml->HookCall){
        ml->Log(MOD,"Mod Loader engine support is required for this game build.");
        return TRUE;
    }
    game=(uintptr_t)ml->game;
    __try {start();}
    __except(EXCEPTION_EXECUTE_HANDLER){
        arm(0);
        ml->Log(MOD,"Startup stopped after an unexpected layout or loader error.");
    }
    return TRUE;
}
