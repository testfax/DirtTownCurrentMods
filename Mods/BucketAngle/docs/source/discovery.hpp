#pragma once
#include "image.hpp"
#include "profile.hpp"

namespace bucket::discovery {
// A short index of literal four-byte prefixes lets all global patterns share
// a single pass over .text. Always verify the complete pattern, including on
// hash collisions. A second candidate invalidates the result.
struct Query {
    Pattern sig;
    Unique hits{};
    uint8_t next=0;
    uint32_t expected=0;
    Pattern parent;
    constexpr Query(const char* s,uint32_t callee=0,const char* caller=""):
        sig(s),expected(callee),parent(caller){}
};
template<size_t N> void scan(const Image& im,Query (&q)[N]){
    static_assert(N<255);
    uint8_t heads[16384]{};
    auto hash=[](uint32_t x){return (x*2654435761u)>>18;};
    for(size_t j=0;j<N;j++){
        auto& p=q[j].sig;
        if(p.n<4 || p.mask[0]!=255 || p.mask[1]!=255 || p.mask[2]!=255 || p.mask[3]!=255)continue;
        uint32_t key;
        memcpy(&key,p.value,4);
        auto& head=heads[hash(key)];
        q[j].next=head;head=uint8_t(j+1);
    }
    for(uint32_t i=im.text.begin;i+4<=im.text.end;i++){
        uint32_t key;
        memcpy(&key,im.bytes+i,4);
        for(uint8_t j=heads[hash(key)];j;){
            auto& item=q[j-1];
            if(im.at(im.text,i,item.sig)){
                auto r=i+item.sig.mark;
                auto owner=im.function(r);
                if(owner.contains(i,item.sig.n) &&
                   (!item.expected || im.target(r)==item.expected) &&
                   (!item.parent.n || im.at(owner,owner.begin,item.parent)))item.hits.add(r);
            }
            j=item.next;
        }
    }
}
inline bool hook(const Image& im,uint32_t site,uint32_t& call,uint32_t& dest,
                 const Pattern& prologue){
    uint32_t t=im.target(site);
    if(!t || !im.function(site).contains(site,5) ||
       !im.at(im.function(t),t,prologue))return false;
    call=site;dest=t;
    return true;
}
using ReaderOwner=bool(*)(uintptr_t);
// With file overrides, Mod Loader 4 installs its reader before native plugins.
// The mesh call still points to the game entry. Keep that destination so the
// loader continues to choose between the override and the original asset.
inline void meshReader(const Image& im,uint32_t site,Profile& p,ReaderOwner ownedByLoader){
    if(hook(im,site,p.meshReadCall,p.readFile,
            "4157415641554154555756534881ec........488dbc24........4989cc488d742470"))return;
    uint32_t t=im.target(site);
    if(!ownedByLoader || !t || !im.function(site).contains(site,5))return;
    auto fn=im.function(t);
    // The loader replaces 19 bytes. Verify its entry format, the intact
    // reader body immediately after it, and ownership of the destination.
    if(!im.at(fn,t,"ff2500000000................9090909090") ||
       !im.at(fn,t+19,"488dbc24800000004989cc488d7424704889d348897c2470c68424800000000048c744247800000000e8"))return;
    auto handler=im.read<uintptr_t>(t+6);
    if(!handler || !ownedByLoader(handler))return;
    p.meshReadCall=site;p.readFile=t;p.loaderReader=true;
}
inline bool field(uint32_t v,uint32_t low,uint32_t high,uint32_t align=4){
    return v>=low && v<=high && v%align==0;
}
inline bool machine(uint32_t v,uint32_t align=4){return field(v,0x400,0x3000,align);}

// Check an independent store to each field recovered from a load or copy.
// A changed displacement in only one path is insufficient evidence.
inline bool stored(const Image& im,Span f,const Pattern& op,uint32_t offset){
    for(uint32_t i=f.begin;i+op.n+4<=f.end;i++)
        if(im.at(f,i,op) && im.u32(i+op.n)==offset)return true;
    return false;
}

// Identify the wheel loader via its pose update, then validate the two
// neighboring virtual methods. The tool interface is optional (label only).
inline Span tables(const Image& im,Profile& p,uint32_t poseCopy){
    Span motion=im.function(poseCopy);
    if(!motion || !motion.contains(poseCopy,12))return {};
    Unique wheel,tool;
    uint32_t kind=0;
    for(uint32_t v=im.rodata.begin+16;v+112<=im.rodata.end;v+=8){
        if(im.read<uint64_t>(v-8))continue;
        int64_t adjust=im.read<int64_t>(v-16);
        if(!adjust && im.ptr(v+32)==motion.begin){
            uint32_t step=im.ptr(v+24),release=im.ptr(v+16);
            if(im.at(im.text,step,"41554154555756534881ec") &&
               im.at(im.text,release,"4154555756534883ec604889ce") &&
               im.function(step).begin==step)wheel.add(v);
        }
        if(adjust>=-0x4000 && adjust<=-0x100){
            uint32_t owner=im.ptr(v+16),getter=im.ptr(v+40);
            if(!im.at(im.text,owner,"488d81........c3") ||
               im.read<int32_t>(owner+3)!=adjust ||
               !im.at(im.text,getter,"8079..01740a8b415cc3"))continue;
            uint32_t tag=im.u8(getter+2);
            for(uint32_t i=7;i<=9;i++){
                auto other=im.ptr(v+i*8);
                if(im.at(im.text,other,"4889c80fb64a..84c9741580f9") && im.u8(other+6)==tag &&
                   field(tag,0x10,0x78,1)){tool.add(v);kind=tag;break;}
            }
        }
    }
    p.wheelLoader=wheel.get();p.toolInterface=tool.get();p.kind=p.toolInterface?kind:0;
    if(!p.wheelLoader)return {};
    auto step=im.function(im.ptr(p.wheelLoader+24));
    // Copy from the empty coupler into the displayed attachment pose.
    p.couplerPose=im.u32(poseCopy);
    p.orientation=im.u32(poseCopy+8);
    uint32_t mount=im.find(motion,"c4e26998c1c5f81183|........4885c90f84");
    uint32_t attached=im.find(motion,"c4e37904d024488b8b|........c5e059ddc4e37904e13f");
    p.attachment=im.u32(attached);
    if(!machine(p.orientation,16) || !machine(p.attachment,8) ||
       !stored(im,motion,"c5f81183",p.orientation) ||
       !machine(p.couplerPose,16) || im.u32(mount)!=p.couplerPose ||
       p.attachment+8>p.couplerPose || p.couplerPose+16>p.orientation)return {};
    return step;
}
inline bool drawLayout(const Image& im,const Profile& p){
    if(!p.drawParts || !p.readFile || !p.readCoarse || !p.mallocIAT || !p.freeIAT)return false;
    auto draw=im.function(p.drawParts),lod=im.function(p.readCoarse);
    // Fixed draw-record stride and range index, live part and range sizes.
    return im.find(draw,"6644897b7a") && im.find(draw,"4881c620010000c5fe7f86e0feffff") &&
           im.find(draw,"4883c650") && im.find(draw,"4d6bc72c") && im.find(lod,"44494743");
}
inline bool bodies(const Image& im,Span step,Profile& p){
    // The two native wake calls must be adjacent, target the same function,
    // and immediately precede hydraulics. Some builds spill two XMM registers.
    uint32_t site=p.hydraulicCall;
    if(!step.contains(site,5))return false;
    Span before{site>step.begin+180?site-180:step.begin,site};
    uint32_t rear=im.find(before,"8b93|........41b8010000004889..e8........c5fa10");
    if(!rear || rear<before.begin+7)return false;
    uint32_t front=im.find({before.begin,rear-2},"8b93|........41b8010000004889");
    if(!front || (rear-front!=20 && rear-front!=32))return false;
    uint32_t a=im.target(rear-7),b=im.target(rear+13);
    if(!a || a!=b || !im.at(im.function(a),a,"56534883ec28488b4128488b58384881c3"))return false;
    p.frontBody=im.u32(front);p.rearBody=im.u32(rear);p.activateBody=a;
    return machine(p.frontBody) && p.rearBody==p.frontBody+4;
}
inline bool actuators(const Image& im,Span f,Profile& p){
    auto joints=im.find(f,"49837d|..000f84........");
    if(!joints || joints<f.begin+14)return false;
    auto spherical=im.find({joints-14,joints},"49837d|..00");
    p.hingeJoint=im.u8(joints);p.sphericalJoint=im.u8(spherical);
    auto ram=im.find(f,"488b83|........488b8b........c5fa1058..488b014c8d8424");
    if(!ram || im.u32(ram)!=p.hydraulics || im.u32(ram+7)!=p.attachment)return false;
    p.sphericalTarget=im.u8(ram+15);
    // Older builds keep coupling on the ram (r13). Newer ones load it
    // directly from the machine (rbx). Never mix operands from both paths.
    auto here=im.find(f,"8b93|........85d20f8e........c5fa1083");
    auto nested=im.find(f,"418b55|..85d20f8e........c4c13a59");
    auto shortTarget=im.find(f,"c5fa5c40|..c5fa5ec1c5f82ff8");
    auto longTarget=im.find(f,"c4c17a5c85|........c5fa103d");
    if(here && shortTarget && !nested && !longTarget){
        p.couplingSteps=im.u32(here);p.hingeTarget=im.u8(shortTarget);
        auto second=im.find(f,"8b83|........85c00f8e........c4c13a");
        if(!second || im.u32(second)!=p.couplingSteps || !machine(p.couplingSteps))return false;
    }else if(nested && longTarget && !here && !shortTarget){
        p.couplingOnRam=true;p.couplingSteps=im.u8(nested);p.hingeTarget=im.u32(longTarget);
        if(!field(p.couplingSteps,0x20,0x80))return false;
    }else return false;
    return field(p.hingeJoint,8,0x40,8) && field(p.sphericalJoint,p.hingeJoint+8,0x48,8) &&
           field(p.sphericalTarget,p.sphericalJoint+8,0x100) &&
           field(p.hingeTarget,p.sphericalTarget+4,0x180);
}
inline bool hydraulics(const Image& im,Span step,Span motion,Profile& p){
    if(!p.hydraulicUpdate || !bodies(im,step,p))return false;
    Span f=im.function(p.hydraulicUpdate);
    auto arm=im.find(motion,"488b93|........c5f857c0c5fa108b........488993");
    auto tilt=im.find(motion,"c5fa108b|........4c8983........8993");
    auto speed=im.find(motion,"c5fa1183|........c5fa5c8b........8b93");
    auto spec=im.find(step,"488b93|........4c8da0f8000000488b83........c5..10");
    auto hold=im.find(f,"c57259d180b9|........007509c50a59");
    auto floating=im.find(f,"c4c23199c2c5fa1146..80bb|........000f84");
    auto rate=im.find(f,"c5525980|........");
    auto limits=im.find(f,"c5fa10..|........80b89809000000740e4883bb........000f84........c5fa1098........c5e259de");
    if(!arm || !tilt || !speed || !spec || !hold || !floating || !rate || !limits)return false;
    p.armAngle=im.u32(arm+12);p.armVelocity=im.u32(speed);p.tiltAngle=im.u32(tilt);
    p.specification=im.u32(spec);p.hydraulics=im.u32(spec+14);
    p.hold=im.u32(hold);p.floatMode=im.u32(floating);p.tiltRate=im.u32(rate);
    p.highLimit=im.u32(limits);p.lowLimit=im.u32(limits+31);
    return field(p.playerMode,0x4000,0x40000) && machine(p.armAngle) &&
           p.armAngle>=p.orientation+16 && p.armAngle<=p.orientation+64 &&
           p.tiltAngle==p.armAngle+4 && machine(p.armVelocity) && p.armVelocity>p.tiltAngle &&
           stored(im,motion,"c5fa1183",p.armAngle) && stored(im,motion,"c5fa1183",p.tiltAngle) &&
           p.armVelocity==im.u32(arm) && machine(p.hold,1) && machine(p.floatMode,1) &&
           p.hold!=p.floatMode && machine(p.specification,8) && machine(p.hydraulics,8) &&
           p.specification==im.u32(p.hydraulicCall+23) &&
           p.attachment==im.u32(limits+16) && field(p.lowLimit,0x200,0x2000) &&
           p.highLimit==p.lowLimit+4 && field(p.tiltRate,p.highLimit+4,p.highLimit+128) &&
           actuators(im,f,p);
}
inline bool stockRows(const Image& im){
    // The custom action is appended to vectors with the current ABI. Require
    // matching stock IDs, stride, scope and switches section before registering.
    Unique rows;
    for(uint32_t a=im.rodata.begin;a+22*104<=im.rodata.end;a+=8){
        uint32_t b=a+21*104;
        if(im.u8(a+9)==6 && im.u8(b+8)==0 &&
           im.stringAt(im.rodata,im.ptr(a),"loader.lift") &&
           im.stringAt(im.rodata,im.ptr(b),"machines.implement_lock") &&
           im.stringAt(im.rodata,im.ptr(b+32),"SWITCHES"))rows.add(a);
    }
    return rows.get()!=0;
}
inline Profile discover(const Image& im,ReaderOwner ownedByLoader=nullptr){
    Profile p{};
    enum {Pose,Mode,ModeAgain,Mass,Hydraulic,Coarse,Mesh,Draw,Init,Menu,Context,Default,Input,F1,Count};
    constexpr char filter[]="4883ec588b416085c0780d31c04883c458c3";
    const auto f1=im.entry(filter);
    Query signatures[]={
        Query("c5fe7f83........c5fa6f83|........c5fa7f83........"),
        Query("488b490831d2c6000083b9|........027508e8........4889c2e8"),
        Query("488b0e4c8b560831f683b9|........027508e8"),
        Query("488b01ff50..c5fa5883|........"),
        Query("c57a116c2420|e8........4889..4889d9e8........c5f857c0488b83........c5f82e83"),
        Query("4c8d8040ffffff4c89f94d89e1|e8........84c00f84"),
        Query("48c78424e800000000000000|e8........89c384c075..488b55004c8d05",0,
              "4157415641554154555756534881ecd80200004889942428030000"),
        Query("4889442430..8b..........|e8..........85..7413488b942498000000"),
        Query("56534883ec384889cb|e8........48b9c54eecc44eecc44e488b5008482b10"),
        // Menu anchor follows the call, unlike the other signatures.
        Query("488d8c24........48898424........e8........c5fa108424........c5fa118424........e8........89c2"),
        Query("56534883ec484889cb|e8........488b13488d4c24204889c6e8"),
        Query("488b442430c5fa7f9c24........4889442420|e8........84c0498b0674..498b5608"),
        Query("4889442428488d8424........4889442420|e8........488b8424........488b8c24........c5fc108424"),
        Query("4889f1c5f877|e8........84c00f..........",f1)
    };
    static_assert(sizeof signatures/sizeof *signatures==Count);
    scan(im,signatures);
    auto hit=[&](int i){return signatures[i].hits.get();};
    Span step=tables(im,p,hit(Pose));
    if(!step)return p;

    p.mallocIAT=im.heapImport("malloc");p.freeIAT=im.heapImport("free");
    hook(im,hit(Coarse),p.coarseCall,p.readCoarse,"4157415641554154555756534881ecc8000000488d44246048894c2470");
    meshReader(im,hit(Mesh),p,ownedByLoader);
    hook(im,hit(Draw),p.loaderDrawCall,p.drawParts,"4157415641554154555756534881ec........c5f811b424........c5f811bc24........488b32488b8424");
    p.instruments=drawLayout(im,p);

    hook(im,hit(Hydraulic),p.hydraulicCall,p.hydraulicUpdate,"4157415641554154555756534881ec........c5f811b424........c5f811bc24");
    // The payload is the operand added after the empty tool's virtual mass
    // getter. Verify the second load path agrees before displaying a number.
    auto mass=hit(Mass);
    auto f=im.function(mass);
    if(f && (!p.hydraulicUpdate || f.begin==p.hydraulicUpdate)){
        auto value=im.u32(mass);
        auto other=im.find({mass+4,f.end},"c5fa5883|........");
        if(machine(value) && value==im.u32(other) &&
           (value<p.attachment || value>=p.attachment+8) &&
           (value<p.orientation || value>=p.orientation+16) &&
           (value<p.couplerPose || value>=p.couplerPose+16))p.payloadKg=value;
    }
    if(im.u32(hit(Mode))==im.u32(hit(ModeAgain)))p.playerMode=im.u32(hit(Mode));
    p.autoLevel=hydraulics(im,step,im.function(hit(Pose)),p);
    if(!p.autoLevel || !p.mallocIAT || !p.freeIAT || !stockRows(im))return p;

    uint32_t menuTarget=0;
    hook(im,hit(Init),p.initSite,p.getRegistry,"41565756534883ec380fb605........84c074..488d05");
    if(hit(Menu)>5 && im.function(hit(Menu)).contains(hit(Menu)-5,5) && hit(Context)){
        auto bindings=im.target(hit(Context));
        auto region=im.function(bindings);
        if(im.at(region,bindings,"534883ec200fb605........84c074..488d05") ||
           im.at(region,bindings,"4881ec980000000fb605........84c074..488d05")){
            p.contextSite=hit(Context);p.getBindings=bindings;
            menuTarget=im.target(hit(Menu)-5);
            if(menuTarget==bindings)p.menuSite=hit(Menu)-5;
        }
    }
    hook(im,hit(Default),p.defaultSite,p.parseSlot,"4157415641554154555756534881ec........498b284d8b68080fb6f189d7");
    hook(im,hit(Input),p.inputSite,p.collectInputs,"415641554154555756534881ece0000000c5f811b42490000000c5f811bc24a0000000");
    if(f1)hook(im,hit(F1),p.f1Site,p.f1Filter,filter);
    p.parseSource=im.entry("4157415641554154555756534881ec........4c8b2a4c8b52084189ce4c89c34983fd02");
    p.readSource=im.entry("534883ec30c5e857d20fb641064989ca4989d384c074..3c02");
    p.getSlot=im.entry("4489c84989ca4863d266c1e80874..488b4930488d0452488d0cc1");
    p.keyMask=im.entry("4157415641554154555756534881ec........c5f9efc04531ff49bcc54eecc44eecc44e");
    p.padMask=im.entry("4157415641554154555756534881ec........4531e431ed48bbc54eecc44eecc44e");
    p.controls=p.initSite && p.menuSite && p.contextSite && p.inputSite && p.defaultSite &&
               p.parseSource && p.readSource && p.getSlot && p.keyMask && p.padMask;
    return p;
}
}
