#pragma once
#include "vehicle.hpp"

namespace bucket::controls {
// Dirt Town 0.2.0, build 5c25db8fe242. The menu, binding loader, reset and
// save paths share a registry. Both the regular getter and the autosave
// path can construct bindings. They use the same first registry query.
constexpr uint32_t initSite=0xcba9,getRegistry=0xa190;
constexpr uint32_t menuSite=0x11e05fc,contextSite=0x87e549,getBindings=0x2d500;
constexpr uint32_t defaultSite=0x23e32,parseSlot=0x75f0,parseSource=0x6410;
constexpr uint32_t inputSite=0x8a3b5d,collectInputs=0x72fc0;
constexpr uint32_t f1Site=0x125d844,f1Filter=0x7bc0;
constexpr uint32_t getSlot=0x8350,keyMask=0xb5d0,padMask=0x106d0,readSource=0x4280;
constexpr uint8_t loaderContext=3, loaderScope=6;
constexpr char name[]="loader.bucket_auto_level";
constexpr char label[]="Bucket Auto Level";
constexpr char help[]="Return to 0 degrees and stay level while lifting or lowering. Press again to turn off.";
constexpr char defaultKey[]="Left Alt + L";

template<typename T> struct Vector { T* first; T* end; T* cap; };
struct Control {
    const char *id;
    uint8_t kind,scope,reserved[6];
    const char *title,*hint,*section;
    uint8_t action,dispatch,axis,global,flags[4];
    const char *data[3];
    uint16_t machines;
    uint8_t options[22];
    int32_t owner;
    uint8_t custom[4];
};
// F1 checks vehicle scope first, then asks which controls it should
// format by registry index. Use the exact ID storage we registered, so
// another mod's similarly named entry cannot be picked up by this test.
inline bool f1Row(const Control& row){
    return row.id==name && row.scope==loaderScope && row.kind==0 && row.owner==-1;
}
struct Text {const char* str;size_t size;char local[16];};
// Default-key strings are read by the game after its 104 built-in rows.
// The registry stores non-owning pointers. Keep all backing storage alive.
struct Definition { uint8_t unused[0x88]; Vector<Text> keys,pad,stick; uint8_t tail[8]; };
struct Registry {Vector<Control> rows;uint8_t unused[0x68];Vector<Definition*> definitions;};
static_assert(sizeof(Control)==104 && offsetof(Control,machines)==0x48 && offsetof(Control,owner)==0x60);
static_assert(sizeof(Definition)==0xd8 && offsetof(Definition,keys)==0x88 && sizeof(Text)==32);
static_assert(offsetof(Registry,definitions)==0x80);
using Alloc=void*(*)(size_t);
using Free=void(*)(void*);
template<class T> inline bool check(const Vector<T>& v,size_t n){
    return v.first && (uintptr_t)v.end==(uintptr_t)v.first+n*sizeof(T) &&
           (uintptr_t)v.cap>=(uintptr_t)v.end && ((uintptr_t)v.cap-(uintptr_t)v.first)%sizeof(T)==0;
}
template<class T> inline T* reserve(const Vector<T>& v,size_t n,Alloc alloc){
    return v.end==v.cap?(T*)alloc((n+1)*sizeof(T)):v.first;
}
template<class T> inline T* append(Vector<T>& v,T* first,size_t n,T item){
    T* old=nullptr;
    if(first!=v.first){
        old=v.first;
        memcpy(first,old,n*sizeof(T));
        v.first=first;v.cap=first+n+1;
    }
    first[n]=item;
    v.end=first+n+1;
    return old;
}
struct View {size_t size;const char* str;};
struct Source {
    uint8_t type,pad;
    uint16_t code;
    uint8_t direction,device,modifier,pad1;
    int16_t modifierCode;
    uint8_t padding[6];uint64_t deviceId;
};
struct Slot {Source primary,alternate,negative,negativeAlt;};
struct DeviceSet {Slot device[3];};
struct Bindings {Vector<DeviceSet> current,defaults;Vector<Vector<uint8_t>> overrides;};
static_assert(sizeof(DeviceSet)==0x120 && offsetof(Bindings,overrides)==0x30);

// Match the initialized game sources exactly, including the empty slots.
// SDL scancodes for L and left Alt on this build are 15 and 226.
inline DeviceSet factoryBinding(){
    DeviceSet value{};
    for(auto &s:value.device){
        Source empty{};
        empty.modifierCode=-1;empty.direction=1;
        s={empty,empty,empty,empty};
    }
    auto& primary=value.device[0].primary;
    primary.type=1;primary.code=15;primary.modifier=1;primary.modifierCode=226;
    return value;
}
struct Switch {
    Text key{};
    Definition definition{};
    // A late load can encounter a complete stock binding table. Grow all
    // three parallel arrays before publishing the row. Reserve everything
    // first so an allocation failure leaves every old table untouched.
    int add(Registry* reg,Alloc alloc,Free release,Bindings* loaded=nullptr){
        if(!reg)return -1;
        auto &rows=reg->rows;
        auto &defs=reg->definitions;
        const size_t n=((uintptr_t)rows.end-(uintptr_t)rows.first)/sizeof(Control);
        if(n<104 || n>=8192 || !check(rows,n) || !check(defs,n))return -1;
        auto& lift=rows.first[16];
        auto& lock=rows.first[37];
        if(!lift.id || !lock.id || !lock.section || strcmp(lift.id,"loader.lift") ||
           lift.scope!=loaderScope || strcmp(lock.id,"machines.implement_lock") ||
           lock.kind!=0 || strcmp(lock.section,"SWITCHES"))return -1;
        for(size_t i=104;i<n;i++){
            if(rows.first[i].id && !strcmp(rows.first[i].id,name))
                return defs.first[i]==&definition?int(i):-1;
        }
        if(loaded && (!check(loaded->current,n) || !check(loaded->defaults,n) ||
                      !check(loaded->overrides,n)))return -1;
        auto* rowBuffer=reserve(rows,n,alloc);
        auto* defBuffer=reserve(defs,n,alloc);
        auto* active=loaded?reserve(loaded->current,n,alloc):nullptr;
        auto* defaults=loaded?reserve(loaded->defaults,n,alloc):nullptr;
        auto* overrides=loaded?reserve(loaded->overrides,n,alloc):nullptr;
        if(!rowBuffer || !defBuffer || (loaded && (!active || !defaults || !overrides))){
            if(rowBuffer && rowBuffer!=rows.first)release(rowBuffer);
            if(defBuffer && defBuffer!=defs.first)release(defBuffer);
            if(active && active!=loaded->current.first)release(active);
            if(defaults && defaults!=loaded->defaults.first)release(defaults);
            if(overrides && overrides!=loaded->overrides.first)release(overrides);
            return -1;
        }
        key.str=defaultKey;key.size=sizeof(defaultKey)-1;
        definition.keys={&key,&key+1,&key+1};
        // A custom button has kind 0. Leave the stock action/axis dispatch
        // flags clear. The mod reads only this row by index.
        Control row{};
        row.id=name;row.scope=lift.scope;row.title=label;row.hint=help;
        row.section=lock.section;row.owner=-1;
        if(loaded){
            DeviceSet binding=factoryBinding();
            auto* beforeActive=append(loaded->current,active,n,binding);
            auto* beforeDefaults=append(loaded->defaults,defaults,n,binding);
            // This moves only the vector headers. Device overrides remain owned
            // by the new array and keep their original allocated payloads.
            auto* beforeOverrides=append(loaded->overrides,overrides,n,{});
            if(beforeActive)release(beforeActive);
            if(beforeDefaults)release(beforeDefaults);
            if(beforeOverrides)release(beforeOverrides);
        }
        auto* oldDefs=append(defs,defBuffer,n,&definition);
        auto* oldRows=append(rows,rowBuffer,n,row);
        if(oldDefs)release(oldDefs);
        if(oldRows)release(oldRows);
        return int(n);
    }
};

using Lookup=const Slot*(*)(const Bindings*,int,uint8_t,uint16_t);
using Keys=void(*)(uint32_t*,const Bindings*,uint8_t,const void*);
using Pad=uint32_t(*)(const Bindings*,uint8_t,const void*);
using Resolve=float(*)(const Source*,const void*,int,int,const uint32_t*,int);
inline bool held(uintptr_t game,const Bindings* b,int index,uint8_t context,const void* input){
    if(context!=loaderContext || index<104 || !b || !input)return false;
    const auto n=(uintptr_t)b->current.end-(uintptr_t)b->current.first;
    if(!b->current.first || n%sizeof(DeviceSet) || n/sizeof(DeviceSet)<=unsigned(index) ||
       !check(b->overrides,n/sizeof(DeviceSet)))return false;
    // Ask the same game functions as the stock switches for device overrides,
    // modifier priority and button state. No SDL or Windows polling.
    for(uint8_t device=0;device<3;device++){
        auto* slot=((Lookup)(game+getSlot))(b,index,device,uint16_t(0x100|context));
        if(!slot || (!slot->primary.type && !slot->alternate.type))continue;
        uint32_t mask[17]={};
        if(device==0 && read<uintptr_t>((uintptr_t)input))
            ((Keys)(game+keyMask))(mask+1,b,context,input);
        if(device==1 && read<uintptr_t>((uintptr_t)input+0x18))
            mask[0]=((Pad)(game+padMask))(b,context,(const void*)read<uintptr_t>((uintptr_t)input+0x18));
        auto sample=(Resolve)(game+readSource);
        if((slot->primary.type && sample(&slot->primary,input,0,0,mask,0)>=.5f) ||
           (slot->alternate.type && sample(&slot->alternate,input,0,0,mask,0)>=.5f))return true;
    }
    return false;
}
}
