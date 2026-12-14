#pragma once
#include "soil.hpp"

namespace bucket::soil {
// Optional discovery, separate from terrain pressure and grain settlement.
// Identify the one coupled-grain update in the same simulation tick. The
// "active" query must be the identical one used by the F8 machine report.
struct RestLayout {
    uint32_t site,push,active,physics,groups,parts,forces;
    uint32_t excavators,bucket,index,body,resting,owners,local,seat;
    bool ready() const {return site && push && active;}
};
inline RestLayout locateRest(const discovery::Image& im,const Layout& l){
    using namespace discovery;
    if(!l.ready())return {};
    RestLayout r{};
    auto tick=im.function(l.mergeSite);
    r.site=im.find(tick,"ba020000004c89f1e8........4c89f1|e8........4c89f1e8........498b8e........4d8b8e");
    if(!r.site || r.site>=l.mergeSite || !im.target(r.site-8) ||
       im.u32(r.site+16)!=l.machines || im.u32(r.site+23)!=l.machines+8)return {};
    auto f=im.function(r.push=im.target(r.site));
    auto groups=im.find(f,"4c8dbe|........4c89f9e8........488bbe........488bae........c5c857f64c8da0f80000004839ef");
    auto slots=im.find(f,"4c8b96|........488b8e........49b8abaaaaaaaaaaaaaa49b9398ee3388ee3388e488b5d40");
    auto forces=im.find(f,"488b96|........488b86........4829d048c1f802490fafc14839c30f83........488d045b458b742448488d3cc1443937");
    // Body vector offsets 0 and 8, group stride 128, force stride 36.
    // The original routine records the part loads before iterating bodies.
    auto check=im.find(f,"c57a7f642460c5fa7f442470e8........8b9424800000004c89f9|e8........84c074..");
    if(!groups || !slots || !forces || !check || !(groups<slots && slots<forces && forces<check) ||
       !im.find(f,"807d70000f84........8b55484c89f9") ||
       !im.find(f,"488b5d00488b7d084839df0f84........c4413057c9c4437904c209") ||
       !im.find(f,"c5fa10448214c5f814c8c5fa1044820cc4e3792144821010c5f816c1c4e379040c82a48b5704") ||
       !im.at(f,check+9+im.u8(check+8),"8b94248000000041b8010000004c89f9e8........") ||
       !im.at(f,check+17,"4883c3044839df0f85........4883ed8048396c2440"))return {};
    r.physics=im.u32(groups);r.groups=im.u32(groups+22);
    r.parts=im.u32(slots+7);r.forces=im.u32(forces);
    r.active=im.target(check);
    if(!r.active || im.u32(groups+15)!=r.groups+8 || im.u32(slots)!=r.parts+8 ||
       im.u32(forces+7)!=r.forces+8 || !r.physics || r.physics>=l.machines ||
       r.parts<l.tools || r.groups<r.parts+24 || r.groups>0x100000 ||
       r.forces<l.machines+24 || r.forces>=r.parts || ((r.groups|r.parts|r.forces|r.physics)&7))return {};
    auto built=im.function(l.depositSite);
    auto out=im.find(built,"4c89ae|........488d96........4889f9e8........");
    auto source=im.find(built,"ba0a0000004889f1|e8........4889f9488d96........e8........");
    if(!source || im.target(source)!=im.target(r.site-8) || im.u32(source+11)!=r.forces ||
       !out || im.u32(out)!=r.groups+8 || im.u32(out+7)!=r.groups+24)return {};

    auto report=im.function(im.find(im.text,"c5ca5a..........c4c1f97ec1c5ca5a..........896c24..c5f910e8c5f25ac9"));
    auto label=[&](uint32_t lea,const char* name){
        return im.at(report,lea,"488d15........") && im.stringAt(im.rodata,lea+7+im.u32(lea+3),name);
    };
    auto sleep=im.find(report,"4889e98b10|e8........488b8c24........440fb6c0488d15........e8........498b87........488b8c24........488d15........440fb60418");
    auto seat=im.find(report,"4183bf|........020f85........41399f........0f94c0e9........");
    auto own=im.find(report,"498b87|........418b97........3914980f95c20fb6d20f84........");
    auto parts=im.find(report,"4d8baf|........4d3baf........0f84........49beabaaaaaaaaaaaaaa31ed");
    auto groups2=im.find(report,"498b8f|........498b87........4839c10f84........4889ca4829c2");
    auto slotName=im.find(report,"4839c1488b8c24........4989e8|488d15........0f95c00fb6c0");
    if(!sleep || !seat || !own || !parts || !groups2 || !slotName ||
       im.target(sleep)!=r.active || !label(sleep+17,"\nactive %d\n") || !label(sleep+44,"resting %d\n") ||
       !label(slotName,"grain_slot %zu body %u part %u coupled %d\n") ||
       im.u32(parts)!=r.parts || im.u32(parts+7)!=r.parts+8 ||
       im.u32(groups2)!=r.groups+8 || im.u32(groups2+7)!=r.groups ||
       own+26+im.u32(own+22)!=seat-3)return {};
    r.resting=im.u32(sleep+32);r.seat=im.u32(seat+14);r.owners=im.u32(own);r.local=im.u32(own+7);
    if(r.seat<l.machines || r.seat+4!=im.u32(seat) || r.owners!=r.local+4 ||
       r.local<r.seat || r.owners>=r.forces || r.resting<l.tick || r.resting>=r.parts ||
       ((r.owners|r.resting)&7) || (r.seat&3))return {};

    // Both the joint report and coupler report must identify the same list.
    auto joint=im.find(report,"4889f24c89f9|e8........4989c44885c00f84........c57a1005........c5ba5980........488d15");
    auto tool=im.find(report,"4889f24c89f9|e8........48898424........4989c54885c00f84........498daf........4889c14889eae8........");
    auto index=im.find(report,"488b80|........450fb6ad........4885c074..8b90........488d8c24");
    auto desc=im.find(report,"8b8424........4489642440|488d15........44896c2438");
    if(!joint || !tool || !index || !desc || index<=tool || desc<=index || desc-tool>256 ||
       !label(joint+33,"joints slew %.3f boom %.3f stick %.3f bucket %.3f thumb %.3f\n") ||
       !label(desc,"coupler bucket %s fitted %d wedge %.2f coupler_play %.3f tool_play %.3f lying %d thumb_grip %d tool_touch %d\n") ||
       im.u32(tool+28)!=r.physics || im.target(joint)!=im.target(tool))return {};
    auto thunk=im.target(joint);
    if(!thunk || !im.at(im.function(thunk),thunk,"488b89........e9........"))return {};
    r.excavators=im.u32(thunk+3);
    const uint32_t lookup=thunk+12+im.u32(thunk+8);
    auto match=im.function(lookup);
    if(match.begin!=lookup || !im.at(match,lookup,"5756534c8b014c8b49084d29c149c1f9034889d6") ||
       !im.find(match,"498b0cd0") || !im.find(match,"4839f10f84........488d4201") ||
       !im.find(match,"4889c8c5f8775b5e5fc3") ||
       !r.excavators || r.excavators>=l.machines || (r.excavators&7))return {};
    auto contact=im.function(im.target(tool+38));
    auto first=im.find(contact,"488b81|........4889cb4889d74885c00f84........31ed80b9........000f85........8b90........448b83........4889f9e8");
    auto second=im.find(contact,"488b83|........8b90........e8........31d2");
    if(!first || !second)return {};
    r.bucket=im.u32(index);r.index=im.u32(index+19);r.body=im.u32(second+6);
    if(im.u32(first)!=r.bucket || im.u32(second)!=r.bucket || im.u32(first+36)!=r.body ||
       r.bucket<=l.tread || r.bucket>=0x10000 || (r.bucket&7) || r.index<=l.tread ||
       r.index>0x10000 || r.body<=r.index || r.body>0x10000 || ((r.body|r.index)&3))return {};
    return r;
}

// These are the game's grain reaction descriptors for a single physics
// pass. Neither the persistent bodies nor the simulated grains are edited.
struct ReactionGroup {
    Vec recipients;
    uint8_t pad[40];
    uint64_t first;
    uint32_t body;
    uint8_t data[36];
    uint8_t independent,tail[15];
};
struct Part {uint32_t body,index;uint8_t data[16];};
struct Force {
    float x,y,z;
    float sq() const {return x*x+y*y+z*z;}
    Force operator+(Force b) const {return {x+b.x,y+b.y,z+b.z};}
    Force operator-(Force b) const {return {x-b.x,y-b.y,z-b.z};}
};
struct Reaction {Force a,b,other;};
static_assert(sizeof(ReactionGroup)==128 && offsetof(ReactionGroup,first)==64 &&
              offsetof(ReactionGroup,body)==72 && offsetof(ReactionGroup,independent)==112 &&
              sizeof(Part)==24 && sizeof(Reaction)==36);
using Active=bool(*)(uintptr_t,uint32_t);
struct BucketRest {
    static constexpr unsigned maxGroups=512;
    struct History {
        uintptr_t machine,tool;
        uint32_t body,seen,age;
        Force reference;
        bool steady(uintptr_t m,uintptr_t b,uint32_t id,uint32_t tick,Force force){
            // Require a persistent light downward load. A new load or
            // cumulative drift from the original force re-arms the delay.
            if(machine!=m || tool!=b || body!=id || tick<seen || tick-seen>1 ||
               (force-reference).sq()>1500.f*1500.f){
                *this={m,b,id,tick,0,force};
                return false;
            }
            if(tick>seen && age<stableTicks)++age;
            seen=tick;
            return age==stableTicks;
        }
    };
    History loads[maxSlots];
    alignas(32) ReactionGroup copy[maxGroups];
    uintptr_t world,borrowed;
    Vec original;
    uint32_t lastTick,armed,quiet;
    void reset(){
        if(world)memset(loads,0,sizeof loads);
        world=0;lastTick=armed=quiet=0;
    }
    void restore(){
        if(!borrowed)return;
        auto address=borrowed;borrowed=0;
        if(fetch<Vec>(address).first==uintptr_t(copy))memcpy((void*)address,&original,sizeof original);
    }
    // Sum exactly the two force components reported for each F8 part.
    // Ignore impacts, strong lateral motion and offsetting large loads.
    static bool light(const ReactionGroup& g,const View<Part>& parts,const View<Reaction>& forces,Force& sum){
        if(g.first>=parts.size || g.first>=forces.size)return false;
        uint32_t first=uint32_t(g.first);
        if(first && parts.get(first-1).body==g.body)return false;
        float total=0;
        sum={};
        for(uint32_t i=first;i<parts.size && parts.get(i).body==g.body;i++){
            if(i>=forces.size || i-first>=128)return false;
            auto v=forces.get(i);
            auto f=v.a+v.b;
            total+=sqrtf(f.sq());
            sum=sum+f;
        }
        return total<15000.f && sum.y<0 && sum.sq()<=6000.f*6000.f &&
               sum.x*sum.x+sum.z*sum.z<1800.f*1800.f;
    }
    static bool sleeping(uintptr_t physics,const ReactionGroup& group,Active active){
        View<uint32_t> targets{};
        if(!targets.open(uintptr_t(&group.recipients),64) || !targets.size ||
           group.body==UINT32_MAX || active(physics,group.body))return false;
        for(uint32_t i=0;i<targets.size;i++){
            auto id=targets.get(i);
            if(id==UINT32_MAX || active(physics,id))return false;
        }
        return true;
    }
    bool prepare(uintptr_t site,const Layout& l,const RestLayout& r,Active active,int session,int player){
        if(borrowed)return false;
        if(!r.ready() || !active || !owner(session,player) || !pointer(site,8)){reset();return false;}
        auto tick=fetch<uint32_t>(site+l.tick);
        if(world!=site || tick<lastTick || tick-lastTick>1)reset();
        world=site;lastTick=tick;armed=quiet=0;
        View<uintptr_t> machines{},exc{};
        View<int32_t> owners{};
        View<uint8_t> resting{};
        View<ReactionGroup> groups{};
        View<Part> parts{};
        View<Reaction> forces{};
        auto list=fetch<uintptr_t>(site+r.excavators);
        if(!pointer(list,8) || !exc.open(list,maxSlots) || !exc.size ||
           !groups.open(site+r.groups,maxGroups) || !groups.size ||
           !machines.open(site+l.machines,maxSlots) || !machines.size ||
           !owners.open(site+r.owners,maxSlots) || owners.size!=machines.size ||
           !resting.open(site+r.resting,maxSlots) || resting.size!=machines.size ||
           !parts.open(site+r.parts,maxRefs) || !forces.open(site+r.forces,maxRefs))return false;
        auto local=fetch<int32_t>(site+r.local);
        if(local!=0)return false;
        auto seat=fetch<uint32_t>(site+r.seat);
        for(uint32_t i=0;i<exc.size;i++){
            uintptr_t m=exc.get(i);
            if(!pointer(m,8))continue;
            uint32_t slot=0;
            while(slot<machines.size && machines.get(slot)!=m)++slot;
            if(slot==machines.size || slot==seat || resting.get(slot)!=1 || owners.get(slot)!=local ||
               !Stop::still(m,l,false))continue;
            auto tool=fetch<uintptr_t>(m+r.bucket);
            if(!pointer(tool,8))continue;
            uint32_t bucket=0;
            while(bucket<machines.size && machines.get(bucket)!=tool)++bucket;
            if(bucket>=machines.size || bucket==seat || owners.get(bucket)!=local || resting.get(bucket)!=1 ||
               fetch<uint32_t>(tool+r.index)!=bucket)continue;
            auto id=fetch<uint32_t>(tool+r.body);
            for(uint32_t j=0;j<groups.size;j++){
                auto g=groups.get(j);
                if(g.independent || g.body!=id)continue;
                Force sum{};
                if(!light(g,parts,forces,sum) || !loads[slot].steady(m,tool,id,tick,sum))break;
                ++armed;
                // Never force a body to sleep. Only a load on a group
                // which the physics engine already put to sleep qualifies.
                if(!sleeping(site+r.physics,g,active))break;
                if(!quiet)memcpy(copy,(const void*)groups.first,groups.size*sizeof(ReactionGroup));
                copy[j].recipients.end=copy[j].recipients.first;
                ++quiet;
                break;
            }
        }
        if(!quiet)return false;
        // Substitute a read-only view for this call only. The native pass
        // still records the bucket forces and handles all other groups.
        auto begin=uintptr_t(copy),end=begin+groups.size*sizeof(ReactionGroup);
        Vec view{begin,end,end};
        original=fetch<Vec>(site+r.groups);
        borrowed=site+r.groups;
        memcpy((void*)borrowed,&view,sizeof view);
        return true;
    }
};
}
