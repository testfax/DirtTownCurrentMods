#pragma once
#include "image.hpp"

namespace bucket::soil {
// The field offsets are operands in this game's code, never constants selected
// by version. Validate both the producer and the consumer before any hook.
struct Layout {
    uint32_t mergeSite,merge,depositSite,deposit,getCell;
    uint32_t machines,contacts,speed,tread,ground,width,height,tools,dirty,tick;
    uint32_t pressure,poses,scale,originX,originZ,dozers;
    bool ready() const {return mergeSite && depositSite && getCell;}
};

// Optional. In the same F8 machine report, blade edge and blade ram
// readings both require membership in the dozer list. Verify the two
// labels, the common lookup and the pointer comparison it performs.
inline uint32_t dozerList(const discovery::Image& im,discovery::Span report){
    const auto blade=im.find(report,"4889f24c89f9|e8........4889c54885c00f84........4c8bb424........4889c2498d8e");
    if(!blade || !report.contains(blade,96))return 0;
    auto labeled=[&](uint32_t call,const char* format){
        for(uint32_t i=call+5;i+7<=call+96;i++){
            if(im.u8(i)==0x48 && im.u8(i+1)==0x8d && im.u8(i+2)==0x15 &&
               im.stringAt(im.rodata,i+7+im.u32(i+3),format))return true;
        }
        return false;
    };
    if(!labeled(blade,"joints lift %.3f pitch %.3f angle %.3f tilt %.3f\nblade_edge %.3f\n"))return 0;
    constexpr discovery::Pattern ramCall("4889f24c89f9|e8........4885c074..c5ca5a80........488b8c24........c4c1f97ec1c5ca5a80");
    discovery::Unique matching{};
    for(uint32_t i=report.begin;i+ramCall.mark+96<=report.end;i++){
        if(im.at(report,i,ramCall) && labeled(i+ramCall.mark,"rams_kept lift %.2f pitch %.2f tilt %.2f\n"))
            matching.add(i+ramCall.mark);
    }
    const auto ram=matching.get();
    const auto thunk=im.target(blade);
    if(!thunk || im.target(ram)!=thunk ||
       !im.at(im.function(thunk),thunk,"488b89........e9........"))return 0;
    const uint32_t offset=im.u32(thunk+3), lookup=thunk+12+im.u32(thunk+8);
    const auto f=im.function(lookup);
    if(!offset || offset>0x100000 || offset%8 || f.begin!=lookup ||
       !im.at(f,lookup,"5756534c8b014c8b49084d29c149c1f9034889d6") ||
       !im.find(f,"31d2498b0cd0") || !im.find(f,"4839f10f84........488d4201") ||
       !im.find(f,"4889c8c5f8775b5e5fc3"))return 0;
    return offset;
}

inline Layout locate(const discovery::Image& im){
    using namespace discovery;
    Layout l{};
    // The tick has shipped with the site held in either r14 or rbx.
    auto a=im.find(im.text,"4c89f1e8........498d96........4c89f1e8........4c89f1|e8........ba010000004c89f1e8........");
    auto b=im.find(im.text,"4889d9e8........488d93........4889d9e8........4889d9|e8........ba010000004889d9e8........");
    if(bool(a)==bool(b))return {};
    auto s=l.mergeSite=a?a:b;
    l.depositSite=im.find(im.text,"4889f1ba04000000e8........4889f1|e8........e9");
    Span loop=im.function(s);
    if(!loop.contains(s-60,78) || !im.function(l.depositSite) ||
       !im.at(loop,s-60,a?"4c89f1e8........4c89f1e8........4c89f1e8........31d24c89f1e8........":
                           "4889d9e8........4889d9e8........4889d9e8........31d24889d9e8........"))return {};
    uint32_t phase=im.target(s+13);
    if(!phase || im.target(s-31)!=phase || im.target(l.depositSite-8)!=phase)return {};
    Span m=im.function(l.merge=im.target(s)),d=im.function(l.deposit=im.target(l.depositSite));
    Span prep=im.function(im.target(s-57)),tools=im.function(im.target(s-23));
    if(!m || !d || !prep || !tools || l.merge==l.deposit)return {};

    uint32_t flag=im.find(m,"4989cd80b9|........0075");
    uint32_t reset=im.find(m,"488bb1|........c681........00");
    uint32_t list=im.find(m,"4d8b9d|........4d8b95........4c89d84c29d048c1f803");
    uint32_t list2=im.find(prep,"498b95|........4c89d14829d148c1f903");
    uint32_t row=im.find(m,"498b04fa4c8d2cfd00000000488ba8|........4c8b88........4939e9");
    uint32_t row2=im.find(prep,"488bb3|........4c8bbb........49b8abaaaaaaaaaaaaaa");
    uint32_t changed=im.find(prep,"4c89a3|........41c685........01");
    if(!flag || !reset || !list || !list2 || !row || !row2 || !changed)return {};
    l.machines=im.u32(list+7);l.contacts=im.u32(row);l.dirty=im.u32(flag);
    if(im.u32(reset)!=im.u32(s-15) || im.u32(reset+6)!=l.dirty ||
       im.u32(list)!=l.machines+8 || im.u32(list2)!=l.machines ||
       im.u32(row+7)!=l.contacts+8 || im.u32(row2)!=l.contacts+8 ||
       im.u32(row2+7)!=l.contacts || im.u32(changed)!=l.contacts+8 ||
       im.u32(changed+7)!=l.dirty || !im.find(m,"4c8b4508488b55004c39c20f84") ||
       !im.find(m,"4883c51848396c24..0f85") ||
       !im.find(m,"8b16c5fa1056044889e9e8........"))return {};

    auto clock=im.find(tools,"85f678..8bbb|........39fe0f8e");
    auto confirm=im.find(tools,"c5f96ebb|........48c783........00000000");
    auto caps=im.find(tools,"4c8b8b|........4c8b83........4c89d0c5fa1005");
    auto limit=im.find(d,"498b87|........c5fa1004a8c5f82ff076..c5fa5c07c5f1efc9");
    if(!clock || !confirm || !caps || !limit)return {};
    l.tick=im.u32(clock);l.tools=im.u32(limit);
    if(im.u32(confirm)!=l.tick || im.u32(caps+7)!=l.tools || im.u32(caps)!=l.tools+24)return {};

    // Follow the fallback cell read to the very same five-layer surface sum
    // used by the deposition code. Cross-check grid dimensions and stride.
    auto grid=im.find(d,"418b8f|........39ca7d..413b87........7d..0faf");
    auto field=im.find(d,"498d87|........89ee48894424..");
    auto field2=im.find(m,"498dad|........eb..8b");
    auto load=im.find(d,"488b4c24..89c2|e8........e9........");
    if(!grid || !field || !field2 || !load)return {};
    l.width=im.u32(grid);l.height=im.u32(grid+11);l.ground=im.u32(field);
    l.getCell=im.target(load);
    if(!l.getCell || !im.at(im.function(l.getCell),l.getCell,"5756534c8b89........89d04189d031d2f7b1........c1e805") ||
       !im.at(d,load+10+im.u32(load+6),"c5fa1000c5fa584010c5fa584014c5fa584018c5fa58401c") ||
       l.height!=l.width+4 || l.width!=l.ground+im.u32(l.getCell+19) ||
       im.u32(field2)!=l.ground)return {};

    // The shared pressure source is copied into a separate work vector,
    // then combined with wheel samples. Verify read and write destinations.
    auto src=im.find(m,"488bb9|........488bb1........c681........004c8ba1........488ba9........4889fb4829f3");
    auto poses=im.find(prep,"488b8b|........4a8d0cb9c5fe6f4140c4c17e7f8680000000");
    auto poseBounds=im.find(prep,"49b8abaaaaaaaaaaaaaa488b83|........482b83........4889f248c1f805");
    auto origin=im.find(d,"412b87|........89c3c4e3710ac909c5fa2cd1412b97........09d378..418b8f........39ca");
    auto spacing=im.find(d,"c4417a59b7|........4889b424........bbffffffff");
    auto spacing2=im.find(prep,"c5fa1085|........48898424........0fb68424........c5fa118424");
    if(!src || !poses || !poseBounds || !origin || !spacing || !spacing2)return {};
    l.pressure=im.u32(reset);l.poses=im.u32(poses);l.scale=im.u32(spacing);
    l.originZ=im.u32(origin);l.originX=im.u32(origin+19);
    if(im.u32(src)!=l.pressure+8 || src+7!=reset || im.u32(src+21)!=l.pressure+24 ||
       im.u32(src+28)!=l.pressure+40 || l.pressure<l.tick+4 || l.pressure>0x100000 ||
       l.pressure+48>=l.dirty || (l.pressure&7) || l.poses<32 || l.poses>0x10000 ||
       (l.poses&7) || l.poses+24>l.contacts || im.u32(poseBounds)!=l.poses+8 ||
       im.u32(poseBounds+7)!=l.poses || l.scale!=im.u32(spacing2) ||
       l.scale<=l.height || l.scale>l.height+128 || l.originX<=l.scale ||
       l.originX>l.scale+128 || l.originZ!=l.originX+4 || im.u32(origin+30)!=l.width)return {};

    // Identify longitudinal and tread velocity by the native F8 labels.
    auto speed=im.find(im.text,"c5ca5a..........c4c1f97ec1c5ca5a..........896c24..c5f910e8c5f25ac9");
    Span debug=im.function(speed);
    if(!debug || !debug.contains(speed,80) || im.u8(speed+3)!=im.u8(speed+16) ||
       (im.u8(speed+3)!=0x86 && im.u8(speed+3)!=0x83))return {};
    auto label=im.find({speed,speed+80},"c4c1f97ec0c4c1f96ed9c5f910d544897424..|488d15........");
    constexpr char names[]="speed %.3f\ntread_speed %.3f\nrpm ";
    auto text=label+7+im.u32(label+3);
    if(!label || !im.rodata.contains(text,sizeof(names)-1) || memcmp(im.bytes+text,names,sizeof(names)-1))return {};
    l.speed=im.u32(speed+17);l.tread=im.u32(speed+4);
    if(l.tread!=l.speed+4 || l.speed<64 || l.speed>0x10000 || l.contacts<64 || l.contacts>0x10000 ||
       l.contacts+24>l.speed || l.ground<64 || l.width<=l.ground || l.width>0x100000 ||
       l.machines<=l.width || l.machines>0x100000 || l.tick<l.machines+24 ||
       l.tick>0x100000 || l.dirty<=l.tick+4 ||
       l.tools<=l.dirty || l.tools>0x100000 || ((l.machines|l.contacts|l.tools|l.ground)&7) ||
       ((l.tick|l.speed|l.width)&3))return {};
    l.dozers=dozerList(im,debug);
    return l;
}
// Both paths consume the same 20-byte, tick-local conversion requests. One
// build option runs a first settling pass and swaps two vectors before the
// common phase. Require agreement between clear, sort and commit paths.
struct Settlement {
    uint32_t earlySite,early,phaseSite,phase,queue;
    bool ready() const {return earlySite && phaseSite && queue;}
};
inline Settlement locateSettlement(const discovery::Image& im,const Layout& l){
    if(!l.ready())return {};
    auto d=im.function(l.deposit);
    auto late=im.find(d,"4180bf........000f85........ba050000004c89f949bccdcccccccccccccc|e8........498bbf........498bb7........4889fd4829f5");
    auto early=im.find(d,"4c89f9|e8........c4c17a7eaf........c4c3d1228f........01c4c17a7eaf........c4c3d12287........01");
    auto clear=im.find(d,"498b87|........493987........74..498987........4d8b8f");
    auto read=im.find(d,"498b87|........895424..4c01f0c57a10500c8b40084869c070010000");
    auto commit=im.find(d,"458d4424014883c614468984ac........4189c8418b5104488b8c24........|e8........488383........01");
    if(!late || !early || !clear || !read || !commit || !im.find(d,"488d049b448b2c874c8d3485000000004c89f6"))return {};
    uint32_t phase=im.target(late),first=im.target(early),consume=im.target(commit);
    if(!phase || !first || !consume || phase!=im.target(l.depositSite-8) ||
       late-18+im.u32(late-22)!=early-3 || first==l.deposit || phase==first)return {};
    auto a=im.function(first),b=im.function(consume);
    auto input=im.find(a,"4c8ba1|........488bb9........c57a1081........488b99........4d89e6488ba9");
    auto remove=im.find(a,"e8........|488386........014983c5044c396c24");
    if(!input || !remove || im.target(remove-5)!=consume ||
       !im.at(b,consume,"41565756534883ec384c8b91........4189d3488b91........4989c94939d2") ||
       !im.find(b,"480fafc14939c373104b8d045b48c1e004c744021c00000000"))return {};
    uint32_t q=im.u32(clear);
    if((q&7) || q<l.tools+24 || q>0x100000 || im.u32(clear+7)!=q+8 || im.u32(clear+16)!=q+8 ||
       im.u32(late+8)!=q+8 || im.u32(late+15)!=q || im.u32(read)!=q ||
       im.u32(early+10)!=q+40 || im.u32(early+19)!=q || im.u32(early+29)!=q+24 ||
       im.u32(early+38)!=q+32 || im.u32(input)!=q+8 || im.u32(input+7)!=q ||
       im.u32(input+15)!=l.scale)return {};
    return {early,first,late,phase,q};
}
}
