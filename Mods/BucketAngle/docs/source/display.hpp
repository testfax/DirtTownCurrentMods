#pragma once
#include "cab.hpp"
namespace bucket {
// Draw records checked at startup. Copy the rest of the record intact.
// The engine still does the perspective, occlusion, lighting and shadows.
struct Pose {
    Vec x;float padX;
    Vec y;float padY;
    Vec z;float padZ;
    float unused[4];
    double position[4];
    Vec dir(Vec a) const{return x*a.x+y*a.y+z*a.z;}
    void move(Vec local){
        Vec change=dir(local);
        position[0]+=change.x;position[1]+=change.y;position[2]+=change.z;
    }
};
struct Item {
    Pose pose;
    uint8_t paint[0x1a];
    uint16_t range;
    uint8_t rest[0x120-0x7c];
};
struct ItemList {Item *first,*end,*limit;};
struct LivePart {
    const char* name;size_t len;uint8_t small[16];
    int parent; uint8_t pad[12];Vec pivot;float w;Quat rotation;
};
struct LiveMesh {
    LivePart *parts,*partEnd,*partLimit;
    uint8_t *ranges,*rangeEnd,*rangeLimit;
};
static_assert(sizeof(Pose)==0x60 && offsetof(Pose,position)==0x40);
static_assert(sizeof(Item)==0x120 && offsetof(Item,range)==0x7a);
static_assert(sizeof(LivePart)==0x50 && offsetof(LivePart,pivot)==0x30);
static_assert(offsetof(LiveMesh,ranges)==0x18);
inline bool panelRange(const LiveMesh& mesh,unsigned& start){
    if(!mesh.parts || !mesh.ranges)return false;
    size_t np=(uintptr_t(mesh.partEnd)-uintptr_t(mesh.parts))/sizeof(LivePart);
    size_t nr=(uintptr_t(mesh.rangeEnd)-uintptr_t(mesh.ranges))/44;
    if(!np || np>4096 || nr<Count || nr>65535)return false;
    const auto& part=mesh.parts[np-1];
    if(part.len!=sizeof(podName)-1 || !part.name ||
       memcmp(part.name,podName,sizeof(podName)-1)!=0)return false;
    start=unsigned(nr)-Count;
    return read<unsigned>(uintptr_t(mesh.ranges)+44*start)==np-1 &&
           read<unsigned>(uintptr_t(mesh.ranges)+44*(nr-1))==np-1;
}
inline unsigned arrange(Item* items,Reading reading,bool valid,bool automatic){
    // Only the suffix appended for the instrument is touched. The first
    // item is the fixed housing, attached to the rear frame by the game.
    if(!valid)return 1;
    unsigned n=2;
    float angle=indicated(reading.degrees);
    const Point tip=direction(angle);
    auto &pose=items[Pointer].pose;
    Vec x=pose.x,y=pose.y;
    // The tip is model +Y. The driver's left is model +X.
    pose.x=y*tip.x-x*tip.y;
    pose.y=x*(-tip.x)-y*tip.y;
    if(automatic)n++;
    items[n++]=items[Label+unsigned(reading.tool)];
    unsigned value=unsigned(floorf(fabsf(angle)*10+.5f));
    if(value)items[n++]=items[angle<0?Minus:Plus];
    // Each source digit follows all possible destinations in the record array.
    const unsigned color=value<=5?Mint:Amber;
    auto digit=[&](unsigned d,float px){
        items[n]=items[color+d];
        items[n++].pose.move({-px*scale*reduction,0,0});
    };
    if(value>=100)digit(value/100,tensX);
    digit(value/10%10,unitsX);digit(value%10,tenthsX);
    return n;
}
// Quantize kg directly in 10 kg steps (0.01 metric tonnes). Avoid leading
// zeros, overflow/wrap and stale material readings with an empty coupler.
inline unsigned payload(Item* items,unsigned n,float kg){
    if(!(kg>=0.f && kg<99995.f)){
        items[n++]=items[LoadMissing];
        return n;
    }
    unsigned v=unsigned(floorf(kg*.1f+.5f));
    // Center the complete number and unit together as its width changes.
    float shift=v<1000?8.5f:0.f;
    auto place=[&](unsigned glyph,float x){
        items[n]=items[glyph];
        items[n++].pose.move({(shift-x)*scale*reduction,0,0});
    };
    place(LoadDot,0);
    if(v>=1000)place(Load+v/1000,-38.f);
    place(Load+v/100%10,-21.f);
    place(Load+v/10%10,4.f);
    place(Load+v%10,21.f);
    return n;
}
inline bool display(uintptr_t game,uintptr_t machine,const LiveMesh* mesh,ItemList* list,
                    size_t prior,bool automatic){
    if(!mesh||!list||!list->first||!wheel(game,machine))return false;
    unsigned start;
    if(!panelRange(*mesh,start))return false;
    size_t count=(uintptr_t(list->end)-uintptr_t(list->first))/sizeof(Item);
    if(count>10000000 || prior>count || count-prior<Count || list->end>list->limit)return false;
    Item* items=list->end-Count;
    for(unsigned j=0;j<Count;j++)if(items[j].range!=start+j)return false;
    Reading r={};
    bool valid=sample(game,machine,r);
    unsigned n=arrange(items,r,valid,automatic);
    float kg=layout.payloadKg && read<uintptr_t>(machine+layout.attachment)?
             read<float>(machine+layout.payloadKg):-1.f;
    list->end=items+payload(items,n,kg);
    return true;
}
}
