#pragma once
#include "bucket_rest.hpp"
#include <assert.h>
#include <stdio.h>
#include <vector>
#include <math.h>

namespace checks {
namespace terrain {
using namespace bucket::soil;
template<typename T> void put(uintptr_t addr,T t){memcpy((void*)addr,&t,sizeof t);}
template<typename T> Vec vec(T* array,size_t n){
    return {uintptr_t(array),uintptr_t(array+n),uintptr_t(array+n)};
}
// Replay the 21 part reactions at F8 tick 41560. Frame and attachment
// sleep flags below are test inputs, not reconstructed Jolt state.
inline void checkRest(Layout l,RestLayout r){
    if(!r.ready()){
        l.machines=64;l.tick=100;l.speed=112;l.tread=116;
        r={1,2,3,128,160,192,224,256,272,280,288,312,344,376,380};
    }
    static BucketRest guard{};
    guard.reset();
    static uint32_t awake;
    static uintptr_t expected;
    auto active=[](uintptr_t physics,uint32_t body){
        assert(physics==expected);
        return body==awake;
    };
    awake=0;
    std::vector<uint64_t> site((r.groups+512)/8),vehicle((r.bucket+512)/8),attachment((r.body+512)/8);
    uintptr_t w=uintptr_t(site.data()),m=uintptr_t(vehicle.data()),tool=uintptr_t(attachment.data());
    expected=w+r.physics;
    uintptr_t machines[]={0,0,m,0,tool,0};
    Vec list=vec(machines+2,1);
    put(w+l.machines,vec(machines,6));put(w+r.excavators,uintptr_t(&list));
    int32_t owners[6]{};
    uint8_t resting[6]={0,0,1,0,1,0};
    put(w+r.resting,vec(resting,6));put(w+r.owners,vec(owners,6));
    put(w+r.local,0);put(w+r.seat,5);put(m+r.bucket,tool);put(tool+r.index,4);
    constexpr uint32_t id=8388627;
    put(tool+r.body,id);
    uint32_t targets[]={8388615,8388616,8388617,8388618,8388619,8388620,id};
    ReactionGroup groups[3]{};
    groups[0].body=8388610;groups[0].first=21;groups[0].recipients=vec(targets,1);
    groups[1].body=id;groups[1].recipients=vec(targets,7);
    groups[2].body=8388608;groups[2].independent=1;
    const Vec before=vec(groups,3);
    put(w+r.groups,before);
    constexpr Force captured[]={
        {0.000f,0.000f,0.000f},{0.000f,0.000f,0.000f},{0.732f,-9.668f,-0.278f},
        {0.000f,0.000f,0.000f},{12.627f,-2243.965f,670.532f},{187.529f,-706.685f,893.760f},
        {0.000f,0.000f,0.000f},{0.000f,0.000f,0.000f},{4.849f,0.176f,-1.055f},
        {206.631f,60.952f,-61.948f},{0.000f,0.000f,0.000f},{86.953f,29.839f,-15.029f},
        {0.366f,-9.243f,-0.908f},{-188.188f,23.613f,19.102f},{0.000f,0.000f,0.000f},
        {-121.699f,23.599f,-10.591f},{-63.354f,-132.510f,-433.667f},{-52.383f,-156.094f,-460.547f},
        {4.878f,-60.234f,-208.184f},{4.731f,-67.383f,-227.900f},{-68.496f,-148.623f,-328.213f}
    };
    Part parts[22]{};Reaction loads[22]{};
    for(unsigned i=0;i<21;i++){
        parts[i].body=id;parts[i].index=i;
        loads[i].a=captured[i];
    }
    parts[21].body=8388610;
    loads[21].a.y=7000.f;
    put(w+r.parts,vec(parts,22));put(w+r.forces,vec(loads,22));
    View<Part> pv{};View<Reaction> fv{};
    assert(pv.open(w+r.parts,64) && fv.open(w+r.forces,64));
    Force total{};
    assert(BucketRest::light(groups[1],pv,fv,total));
    assert(fabsf(total.y+3396.226f)<.01f);
    auto tick=[&](uint32_t t,bool skip,int session=1,int player=0){
        put(w+l.tick,t);
        assert(guard.prepare(w,l,r,active,session,player)==skip);
        auto view=fetch<Vec>(w+r.groups);
        if(skip){
            assert(guard.quiet==1 && guard.armed==1 && view.first!=before.first);
            auto data=(const ReactionGroup*)view.first;
            assert(!memcmp(&groups[0],data,sizeof groups[0]));
            assert(data[1].recipients.first==data[1].recipients.end && data[1].body==id);
            assert(!memcmp(&groups[2],data+2,sizeof groups[2]));
            assert(groups[1].recipients.end==uintptr_t(targets+7));
        }else assert(!memcmp(&view,&before,sizeof before));
        guard.restore();
        assert(!memcmp((void*)(w+r.groups),&before,sizeof before));
    };
    // A full second of rest, then a real wake and re-entry.
    for(unsigned i=0;i<60;i++)tick(41500+i,i>=stableTicks);
    for(auto body:targets){awake=body;tick(41560,false);}
    awake=0;tick(41560,true);
    put(w+r.seat,2);tick(41561,false);put(w+r.seat,5);tick(41562,false);
    uint32_t t=41563;
    auto arm=[&](){
        guard.reset();
        for(unsigned i=0;i<stableTicks;i++)tick(t++,false,0,-1);
        tick(t++,true,0,-1);
    };
    arm();resting[2]=0;tick(t++,false);resting[2]=1;
    arm();resting[4]=0;tick(t++,false);resting[4]=1;
    arm();put(m+l.tread,.2f);tick(t++,false);put(m+l.tread,0.f);
    arm();put(m+l.speed,.1f);tick(t++,false);put(m+l.speed,0.f);
    arm();tick(t++,false,1,1);
    arm();owners[2]=1;tick(t++,false);owners[2]=0;
    arm();owners[4]=2;tick(t++,false);owners[4]=0;
    arm();loads[4].b.y=-1650.f;tick(t++,false);loads[4].b.y=0;
    arm();loads[4].b.y=-9000.f;tick(t++,false);loads[4].b.y=0;
    arm();loads[4].b.x=2600.f;tick(t++,false);loads[4].b.x=0;
    arm();loads[4].b.x=NAN;tick(t++,false);loads[4].b.x=0;
    arm();put(m+r.bucket,uintptr_t(0));tick(t++,false);put(m+r.bucket,tool);
    arm();put(tool+r.body,id+1);tick(t++,false);put(tool+r.body,id);
    arm();put(tool+r.index,3);tick(t++,false);put(tool+r.index,4);
    arm();groups[1].independent=1;tick(t++,false);groups[1].independent=0;
    arm();groups[1].first=1;tick(t++,false);groups[1].first=0;
    arm();groups[1].recipients.end--;tick(t++,false);groups[1].recipients.end++;
    arm();put(w+r.forces,vec(loads,17));tick(t++,false);put(w+r.forces,vec(loads,22));
    arm();t+=2;tick(t++,false);tick(0,false);
    arm();assert(guard.prepare(w,l,r,active,1,0));
    Vec changed=vec(groups+1,2);put(w+r.groups,changed);guard.restore();
    assert(!memcmp((void*)(w+r.groups),&changed,sizeof changed));
    guard.reset();
    puts("PASS. F8 tick 41560. Sleeping bucket load, all linked wakes, driver, motion, impacts, ownership, restoration and invalid inputs.");
}
static float layers[8]{};
static uint32_t reads;
static const float* getCell(uintptr_t,uint32_t id){
    assert(id<512*512);
    reads++;
    return layers;
}
// Native allowance in whole grains for a quarter-metre cell. The game
// multiplies by the inverse cell area, then rounds capacity down.
inline int capacity(float top,float limit,int offered){
    if(limit>=1.e30f)return offered;
    constexpr float step=.00125f/(.25f*.25f);
    int n=int(floorf((limit-top)/step+.0001f));
    return n<0?0:n<offered?n:offered;
}
inline void run(Layout l={},Settlement path={}){
    static Guard g{};
    g.reset();reads=0;
    if(!l.ready()){
        l.machines=64;l.contacts=64;l.speed=112;l.tread=116;l.ground=256;
        l.poses=32;l.scale=320;l.originX=324;l.originZ=328;l.pressure=352;
        l.width=300;l.height=304;l.tick=340;l.tools=400;l.dirty=460;
    }
    if(!path.ready())path={1,2,3,4,l.tools+64};
    std::vector<uint64_t> site(path.queue/8+12),machine(l.tread/8+4),other(l.tread/8+4);
    uintptr_t w=uintptr_t(site.data()),m=uintptr_t(machine.data()),m2=uintptr_t(other.data());
    auto world=(uint8_t*)site.data();
    std::vector<float> limits(512*512,1.e30f);
    uintptr_t machines[]={0,m,m2};
    put(w+l.width,512);put(w+l.height,512);put(w+l.scale,.25f);
    Pair native[]={{8,30.75f},{258*512+279,29.95f}};
    Vec original=vec(native,2);
    put(w+l.pressure,original);
    Wheel four[4]{},one[1]{};
    put(m+l.poses,vec(four,4));put(m2+l.poses,vec(one,1));
    put(w+l.machines,vec(machines,3));put(w+l.tools,vec(limits.data(),limits.size()));
    // The raised-side F8 footprint was 11 x 4 cells. The final pressure
    // samples below are measurements. Acquisition on 30 m flat ground
    // and the deposit attempts are synthetic, not a recording of a tick.
    const float finalPress[44]={
        30.7637f,30.4504f,30.3807f,30.3851f,30.3753f,30.3692f,30.3700f,30.3832f,30.3497f,30.3662f,30.3316f,
        30.8066f,30.4925f,30.4237f,30.4280f,30.4181f,30.4121f,30.4129f,30.4259f,30.3925f,30.4089f,30.3743f,
        30.8495f,30.5346f,30.4666f,30.4710f,30.4610f,30.4550f,30.4558f,30.4687f,30.4352f,30.4517f,30.4170f,
        30.8924f,30.5767f,30.5095f,30.5139f,30.5039f,30.4979f,30.4987f,30.5114f,30.4780f,30.4944f,30.4598f,
    };
    constexpr uint32_t first=258*512+279;
    Pair raised[44];
    for(unsigned i=0;i<44;i++)raised[i]={first+(i/11)*512+i%11,30.018f};
    Pair overlap[]={{first,30.04f},{first-1,30.5f},{first-2,29.5f},{512*512,30.f}};
    Vec wheels[]={vec(raised,22),vec(raised+22,22),vec(overlap,4),{}};
    put(m+l.contacts,vec(wheels,4));
    Pair separate[]={{first+100,30.03f}};
    Vec back[]={vec(separate,1)};
    put(m2+l.contacts,vec(back,1));
    put(m2+l.speed,.5f);
    layers[0]=29.f;layers[4]=.1f;layers[5]=.2f;layers[6]=.3f;layers[7]=.4f;
    auto prepare=[&](uint32_t tick){
        put(w+l.tick,tick);
        assert(g.prepare(w,l,getCell));
    };
    auto done=[&](){
        g.loose.finish();g.changes.undo();world[l.dirty]=0;
        assert(!memcmp(&original,(void*)(w+l.pressure),sizeof original));
    };
    auto merged=[&](uint32_t id){
        View<Pair> v{};
        assert(v.open(w+l.pressure,maxLimits+maxRefs));
        float value=1.e30f;
        for(unsigned i=0;i<v.size;i++){
            auto pair=v.get(i);
            if(pair.id==id && pair.limit<value)value=pair.limit;
        }
        return value;
    };
    for(unsigned i=0;i<stableTicks;i++){
        prepare(i);assert(!g.last().held && !g.changes.count);done();
    }
    prepare(stableTicks-1);
    assert(!g.last().held && !reads);done();
    prepare(stableTicks);
    assert(world[l.dirty] && g.last().held==44 && g.changes.source==w+l.pressure);
    assert(merged(first)==29.95f && merged(first+1)>=30.f && merged(first+1)<30.002f);
    assert(merged(8)==30.75f && merged(first-1)==1.e30f);
    assert(overlap[0].limit==30.04f && overlap[1].limit==30.5f);
    done();
    assert(raised[0].limit==30.018f && overlap[0].limit==30.04f);
    for(unsigned i=0;i<44;i++)raised[i].limit=finalPress[i];
    // Resistant to pressure increases. A more restrictive native cap wins.
    limits[first]=29.95f;
    unsigned attempts=0,unguarded=0;
    assert(capacity(30.f,30.02f,1)==1 && capacity(30.f,29.9f,1)==0);
    // At the edge, the stock neighbor remains eligible. When all candidates
    // are blocked, do not invent capacity in the protected sample.
    g.deposit(w,l);
    assert(capacity(30.f,limits[first+1],5)==0);
    assert(capacity(30.f,limits[first-1],5)==5);
    done();
    for(unsigned t=stableTicks+1;t<=stableTicks+300;t++){
        put(w+l.tick,t);
        g.deposit(w,l);
        assert(g.changes.count==43 && limits[first]==29.95f && limits[first-1]==1.e30f);
        for(Pair sample:raised){
            assert(limits[sample.id]<30.002f);
            assert(capacity(30.f,limits[sample.id],1)==0);
            unguarded+=capacity(30.f,sample.limit,1);
            attempts++;
        }
        done();assert(limits[first+1]==1.e30f && limits[first]==29.95f);
        world[l.dirty]=1;
        prepare(t);
        for(Pair sample:raised)assert(merged(sample.id)<30.002f);
        done();
        for(unsigned i=0;i<44;i++)assert(raised[i].limit==finalPress[i]);
    }
    assert(attempts==13200 && unguarded==13200 && reads<100);
    put(m+l.tread,-.3f);g.deposit(w,l);assert(!g.changes.count);
    prepare(316);assert(!g.last().held && world[l.dirty]);done();
    put(m+l.tread,0.f);put(m+l.speed,.04f);put(m2+l.speed,0.f);
    for(unsigned t=317;t<=332;t++){prepare(t);done();}
    assert(g.last().held==1);
    machines[2]=0;g.deposit(w,l);assert(!g.changes.count);
    machines[2]=m2;g.deposit(w,l);assert(g.changes.count==1);
    limits[first+100]=29.f;done();assert(limits[first+100]==29.f);
    put(w+l.tick,336u);g.deposit(w,l);assert(!g.changes.count);
    prepare(0);assert(!g.last().held && world[l.dirty]);done();
    put(m2+l.contacts,Vec{0x10000,0x10001,0x10001});
    assert(!g.prepare(w,l,getCell) && !g.changes.count);
    put(m2+l.contacts,vec(back,1));
    put(w+l.height,511u);assert(!g.prepare(w,l,getCell));
    put(w+l.height,512u);
    // A stationary machine with contacts that disappear, then return higher.
    // Baseline must survive even if the whole pressure list goes quiet.
    g.reset();put(m+l.speed,0.f);machines[2]=0;
    for(auto& p:raised)p.limit=30.02f;
    for(unsigned t=0;t<=stableTicks;t++){prepare(t);done();}
    assert(g.last().held==44);
    Vec saved[4];memcpy(saved,wheels,sizeof saved);memset(wheels,0,sizeof wheels);
    put(m+l.speed,.09f);
    for(unsigned t=16;t<=80;t++){
        world[l.dirty]=1;
        prepare(t);assert(g.last().held==44 && merged(first+1)<30.002f);done();
        g.deposit(w,l);assert(limits[first+1]<30.002f);done();
    }
    put(m+l.speed,0.f);layers[0]=29.4f;
    memcpy(wheels,saved,sizeof wheels);
    for(unsigned i=0;i<44;i++)raised[i].limit=finalPress[i];
    world[l.dirty]=1;prepare(81);assert(merged(first+1)<30.002f);done();
    // Removal, teleport and driving must also clear stale terrain limits.
    four[0].p.x=1.;
    g.deposit(w,l);assert(!g.changes.count);
    prepare(82);assert(!g.last().held && world[l.dirty]);done();
    g.reset();layers[0]=29.f;
    // F8 tick 6513: 14 columns and 4 rows on the pile side. Recreate
    // intermittent contact loss with 16 simulated rollers. Start with no
    // pressure marks at all, then replay the actual 56 ending heights.
    constexpr uint32_t edge=258*512+283;
    const float measured[56]={
        30.3048f,30.1603f,30.2981f,30.2966f,30.2925f,30.2724f,30.2551f,
        30.2289f,30.1404f,30.2797f,30.2634f,30.2798f,30.3466f,30.6679f,
        30.3385f,30.2404f,30.3381f,30.3318f,30.3305f,30.3302f,30.3204f,
        30.3166f,30.2507f,30.2405f,30.1177f,30.1333f,30.1610f,30.7032f,
        30.3677f,30.3243f,30.3473f,30.3669f,30.3643f,30.3650f,30.3553f,
        30.3482f,30.3113f,30.3052f,30.1386f,30.1439f,30.1410f,30.7385f,
        30.4016f,30.3735f,30.4080f,30.4075f,30.4012f,30.3732f,30.3604f,
        30.3547f,30.3230f,30.3210f,30.1746f,30.1902f,30.2286f,30.5010f,
    };
    Wheel rollers[16]{};Vec rails[16]{};
    for(unsigned i=0;i<16;i++)rollers[i].p={70.18+.52*(i%8),30.45,i<8?62.875:65.125,0};
    put(m+l.poses,vec(rollers,16));put(m+l.contacts,vec(rails,16));
    for(unsigned t=0;t<stableTicks;t++){prepare(t);done();}
    prepare(stableTicks);
    assert(g.last().rollers==16 && g.last().held>=112 && merged(256*512+288)<30.002f);
    assert(merged(265*512+288)==1.e30f);
    constexpr uint32_t center=256*512+288,core=edge+2*512+5,outside=edge+5*512+5;
    // Compare the inner strip, both shoulders and a point off the ends.
    assert(merged(core)<30.002f && merged(outside)==1.e30f);
    assert(merged(edge+4*512)>30.080f && merged(edge+4*512)<30.082f);
    assert(Guard::relief(.30*.30)==0 && Guard::relief(.50*.50)==.08f);
    assert(Guard::relief(.32*.32)<Guard::relief(.40*.40) &&
           Guard::relief(.40*.40)<Guard::relief(.48*.48));
    assert(fabs(Guard::separation({1,0,2,0},{0,0,0,0},{3,0,3,0})-.5)<1e-8);
    assert(Guard::separation({4,0,4,0},{0,0,0,0},{3,0,3,0})==2.);
    Pair second[56];
    float parked[56];
    for(unsigned i=0;i<56;i++){
        auto id=edge+512*(i/14)+(i%14);
        parked[i]=merged(id);
        // The inside shoulder is covered by the underbody. This closes
        // all 56 measured cells, including those just past an end roller.
        assert(parked[i]<30.002f);
        second[i]={id,measured[i]};
    }
    done();
    // Requests above the tracks and chassis should stay loose while
    // neighboring deposits keep their complete records in native order.
    Request rows[]={{core,1,2,30.95f,{}},{core,2,3,30.06f,{1,2,3,4}},
                    {center,3,4,31.2f,{}},{outside,4,5,31.f,{}},{center,5,6,30.35f,{}}};
    Request copy[5];
    memcpy(copy,rows,sizeof rows);
    auto queue=w+path.queue;
    auto load=[&](bool on=true){
        memcpy(rows,copy,sizeof rows);put(queue,vec(rows,5));
        g.deposit(w,l,on);
    };
    auto filter=[&](){return g.retain(w,l,path,getCell);};
    auto unchanged=[&](){
        assert(fetch<Vec>(queue).end==uintptr_t(rows+5));
        assert(!memcmp(copy,rows,sizeof rows));
    };
    load();
    assert(filter()==2 && filter()==0);
    auto result=fetch<Vec>(queue);
    assert(result.first==uintptr_t(rows) && result.end==uintptr_t(rows+3) &&
           result.capacity==uintptr_t(rows+5));
    assert(!memcmp(rows,copy+1,sizeof(Request)) && !memcmp(rows+1,copy+3,2*sizeof(Request)));
    assert(limits[center]<30.002f && limits[outside]==1.e30f);
    done();
    load(false);assert(filter()==0);unchanged();done();
    load();layers[0]=30.1f;assert(filter()==0);unchanged();layers[0]=29.f;done();
    load();rows[4].id=512*512;assert(filter()==0);rows[4]=copy[4];unchanged();done();
    load();put(w+l.tick,stableTicks+1);assert(filter()==0);unchanged();put(w+l.tick,stableTicks);done();
    load();Vec bad=vec(rows,5);bad.end--;put(queue,bad);
    assert(filter()==0 && fetch<Vec>(queue).end==bad.end);done();
    // All or none, plus a burst larger than the per-tick deferral budget.
    load();put(queue,vec(rows,1));assert(filter()==1 && fetch<Vec>(queue).end==uintptr_t(rows));done();
    std::vector<Request> burst(4112,copy[0]);
    load();put(queue,vec(burst.data(),burst.size()));assert(filter()==4096);
    assert(fetch<Vec>(queue).end==uintptr_t(burst.data()+16));done();
    puts("PASS. Track edge taper, loose grain selection, current surface, queue checks and fallback.");
    for(unsigned t=16;t<=6513;t++){
        rails[0]=(t%17<4)?vec(second,56):Vec{};
        rollers[0].p.z=62.875-(t>4800?.125:0.);
        put(m+l.speed,t%50==0?-.01454f:0.f);
        world[l.dirty]=1;prepare(t);
        auto id=second[t%56].id;
        assert(merged(id)==parked[t%56]);
        done();g.deposit(w,l);
        assert(limits[256*512+288]<30.002f && limits[265*512+288]==1.e30f);
        for(unsigned i=0;i<56;i++)assert(limits[second[i].id]==parked[i]);
        assert(capacity(30.f,limits[core],1)==0);
        done();
    }
    put(m+l.tread,.12f);load();assert(g.changes.count && limits[core]<30.002f);done();
    prepare(6514);assert(g.last().held && g.last().exits && world[l.dirty]);done();
    // Re-park on a different height, including a shifted map origin.
    put(m+l.tread,0.f);put(w+l.originX,4);put(w+l.originZ,-16);rails[0]={};
    layers[0]=29.25f;
    for(unsigned t=6515;t<=6530;t++){prepare(t);done();}
    g.deposit(w,l);
    auto shifted=core+16*512-4;
    assert(limits[shifted]>30.25f && limits[shifted]<30.252f && limits[edge]==1.e30f);
    done();
    machines[1]=0;prepare(6531);assert(!g.last().held && world[l.dirty]);done();
    // A diagonal machine must not acquire a rectangular cap. The shoulder
    // also obeys a tighter measured contact or temporary blade clearance.
    g.reset();machines[1]=m;layers[0]=29.f;
    put(w+l.originX,0);put(w+l.originZ,0);
    const double u=sqrt(.5);
    for(unsigned i=0;i<16;i++){
        double along=(int(i%8)-3)*.52, across=i<8?0.:2.25;
        rollers[i].p={72.125+u*(along-across),30.45,64.125+u*(along+across),0};
    }
    constexpr uint32_t shoulder=center-512+1, corner=center-3*512+5;
    Pair tighter[]={{shoulder,30.005f}};
    rails[0]=vec(tighter,1);
    for(unsigned t=0;t<stableTicks;t++){prepare(t);done();}
    prepare(stableTicks);
    assert(merged(center)<30.002f && merged(corner)==1.e30f && merged(center+6*512-2)<30.002f);
    assert(merged(shoulder)>30.005f && merged(shoulder)<30.007f);
    assert(merged(center-1+512)<merged(shoulder));
    done();
    limits[shoulder]=29.99f;
    g.deposit(w,l,true);
    assert(limits[shoulder]==29.99f && !g.loose.find(corner,false));
    done();
    puts("PASS. Diagonal track shape and stricter pressure and tool limits.");
    puts("PASS. Empty pressure lists, 56-cell F8 regression, simulated roller motion, release and re-parking.");
    // F8 tick 14979. Heights are the measured terrain column at x=71.625
    // (z=65.125 through 68.875). Replay the requested buildup on simulated
    // flat ground. This tests our inputs to the solver, not its final mesh.
    static constexpr float actual[]={
        30.00000f,30.00097f,32.97919f,32.99643f,33.00606f,33.08836f,33.10660f,33.10007f,
        33.08007f,33.06007f,33.08007f,33.02007f,32.75121f,32.42973f,32.33869f,32.15009f};
    constexpr uint32_t line=260*512+286,wall=line+2*512,far=line+15*512;
    auto rampPrepare=[&](uint32_t tick){
        put(w+l.tick,tick);
        assert(g.prepare(w,l,getCell,true));
    };
    // With a diagonal dozer, the outside of both tracks gets a slope,
    // while the chassis gap stays at its original grade.
    g.reset();
    for(unsigned t=0;t<stableTicks;t++){rampPrepare(t);done();}
    rampPrepare(stableTicks);
    assert(g.last().sideCount && merged(center+6*512-2)<30.002f);
    assert(merged(center-3*512+3)>31.87f && merged(center-3*512+3)<31.88f);
    assert(merged(center+9*512-9)>31.46f && merged(center+9*512-9)<31.47f);
    done();limits[shoulder]=1.e30f;
    g.reset();rails[0]={};
    for(unsigned i=0;i<16;i++)rollers[i].p={70.18+.52*(i%8),30.45,i<8?62.975:65.025,0};
    for(unsigned t=0;t<stableTicks;t++){rampPrepare(t);assert(!g.last().sideCount);done();}
    rampPrepare(stableTicks);
    auto count=g.last().sideCount;
    assert(count && count<maxSides && g.last().rollers==16);
    assert(merged(center)<30.002f && merged(far)==1.e30f);
    assert(merged(line)<30.002f && merged(line+512)<30.02f);
    float sideLimit=merged(wall);
    assert(sideLimit>30.400f && sideLimit<30.402f);
    done();
    g.deposit(w,l,true);
    assert(limits[wall]==sideLimit && limits[center]<30.002f && limits[far]==1.e30f);
    float previous=actual[0],step=0;
    for(unsigned i=1;i<16;i++){
        float cap=limits[line+i*512];
        float h=cap<actual[i]?cap:actual[i];
        if(h-previous>step)step=h-previous;
        previous=h;
    }
    assert(actual[2]-actual[1]>2.97f && step<.801f && step>.799f);
    // The outer profile now permits normal conversions at every height.
    Request bridge[]={{wall,10,0,32.98f,{}},{wall,11,0,30.02f,{}},{far,12,0,32.15f,{}},
                      {wall,13,0,30.19f,{}},{center,14,0,30.12f,{}}};
    put(queue,vec(bridge,5));
    assert(filter()==0 && !g.loose.find(wall,false));
    assert(fetch<Vec>(queue).end==uintptr_t(bridge+5));
    for(unsigned i=0;i<5;i++)assert(bridge[i].grain==10+i);
    done();
    assert(limits[wall]==1.e30f);
    uint32_t priorReads=reads;
    layers[0]=30.7f;
    for(unsigned t=16;t<=256;t++){
        world[l.dirty]=1;rampPrepare(t);
        assert(g.last().sideCount==count && merged(wall)==sideLimit);
        done();
        limits[wall]=30.05f;
        g.deposit(w,l,true);
        assert(limits[wall]==30.05f && g.loose.size && !g.loose.find(wall,false));
        done();assert(limits[wall]==30.05f);limits[wall]=1.e30f;
    }
    assert(reads==priorReads);
    put(m+l.tread,.2f);
    g.deposit(w,l,true);assert(g.changes.count && limits[line]<30.002f);done();
    rampPrepare(257);
    assert(world[l.dirty] && g.last().exits && g.last().held && merged(line)<30.002f);
    done();
    put(m+l.tread,0.f);layers[0]=29.f;g.reset();
    for(unsigned t=0;t<=stableTicks;t++){prepare(t);assert(!g.last().sideCount);done();}
    g.deposit(w,l,true);assert(limits[wall]==1.e30f && limits[line]<30.002f);done();
    printf("PASS. F8 tick 14979 profile, modeled largest rise %.3f m -> %.3f m, %u exterior cells.\n",
           actual[2]-actual[1],step,count);
    // Tick 15856, grid cell centres from ground.overlay. The snapshot was
    // stationary, so the following forward and reverse travel is synthetic.
    // Use the captured surface increases as repeated attempts to settle.
    struct Attempt {uint32_t id;float surface;};
    constexpr Attempt buildup[]={
        {257*512+288,30.45835f}, // between the tracks
        {256*512+279,30.69036f},  // near the linkage
        {260*512+279,30.46391f},  // ahead of the first roller
        {261*512+278,31.11541f},  // behind the blade
        {261*512+277,31.16151f},
        {260*512+276,30.49174f},
        {260*512+275,30.21742f}
    };
    auto pose=[&](double dx,double yaw=0.){
        for(unsigned i=0;i<16;i++){
            double x=-1.58+3.16*(i%8)/7.,z=i<8?-1.08:1.08;
            rollers[i].p={72.+dx+x*cos(yaw)-z*sin(yaw),30.45,64.+x*sin(yaw)+z*cos(yaw),0};
        }
    };
    auto acquire=[&](double yaw=0.){
        pose(0,yaw);g.reset();layers[0]=29.f;rails[0]={};
        put(m+l.tread,0.f);put(m+l.speed,0.f);
        for(unsigned t=0;t<=stableTicks;t++){rampPrepare(t);done();}
        assert(g.last().paired==1 && g.last().held && g.last().sideCount);
    };
    unsigned attemptsOnExit=0;
    for(int dir:{-1,1}){
        acquire();
        g.deposit(w,l,true);
        for(auto v:buildup)assert(limits[v.id]<30.002f);
        assert(!g.loose.find(wall,false) && !g.loose.find(265*512+286,false));
        assert(limits[267*512+286]==1.e30f);
        done();
        put(m+l.tread,.6f*dir);
        // Deposit may run between the first throttle input and pressure merge.
        g.deposit(w,l,true);assert(g.changes.count && limits[center]<30.002f);done();
        for(unsigned t=16;t<46;t++){
            rampPrepare(t);
            assert(g.last().exits==1 && merged(center)<30.002f);
            done();g.deposit(w,l,true);
            assert(!g.loose.size && limits[center]<30.002f);
            done();
        }
        put(m+l.speed,1.5f*dir);
        unsigned released=0;
        for(unsigned t=1;t<=300;t++){
            double delta=dir*.025*t;
            pose(delta);
            g.deposit(w,l,true);
            if(t<=260)assert(g.changes.count);
            done();
            rampPrepare(t+45);
            if(t<=260)assert(g.last().exits==1);
            if(t>=270)assert(!g.last().held && !g.last().sideCount);
            done();
            g.deposit(w,l,true);
            for(auto v:buildup){
                double x=(v.id%512+.5)*.25;
                double d=fabs(x-72.-delta);
                if(d<3.08 && t<=260){
                    assert(limits[v.id]<30.002f);
                    assert(capacity(30.f,limits[v.id],int((v.surface-30.f)*50))==0);
                    attemptsOnExit++;
                }else if(d>3.40){
                    assert(limits[v.id]==1.e30f);
                    ++released;
                }
            }
            done();
        }
        assert(released && !g.last().held);
    }
    assert(attemptsOnExit>1000);
    // Stop halfway out. An overlapping contact must never reacquire the
    // height of the pile. New ground still keeps its existing elevation.
    acquire();
    put(m+l.tread,-.4f);
    layers[0]=29.20f;
    for(unsigned t=16;t<=35;t++){
        pose(-.05*(t-15));rampPrepare(t);done();
    }
    g.deposit(w,l,true);
    assert(limits[center]<30.002f && limits[256*512+272]>30.20f && limits[256*512+272]<30.202f);
    assert(limits[256*512+300]==1.e30f);done();
    put(m+l.tread,0.f);
    for(unsigned t=36;t<=55;t++){rampPrepare(t);done();}
    assert(!g.last().exits && g.last().held);
    g.deposit(w,l,true);assert(limits[center]<30.002f);done();
    // Turn in place, then teleport. Neither stale limits nor the original
    // heading should follow a replaced or respawned machine.
    put(m+l.tread,.5f);
    for(unsigned t=56;t<96;t++){pose(-1.,(t-55)*.02);rampPrepare(t);done();}
    assert(g.last().exits==1);
    pose(12.);g.deposit(w,l,true);assert(!g.changes.count);done();
    rampPrepare(96);assert(!g.last().held && world[l.dirty]);done();
    layers[0]=29.f;
    printf("PASS. F8 tick 15856, %u simulated underbody deposit attempts, throttle, forward, reverse, turn, re-park and teleport.\n",attemptsOnExit);
    // The last capture (tick 13312) was taken after departure. Simulate
    // a range of time series at a cell beside the parked cab. We only
    // control refill capacity and cannot reconstruct the prior heights.
    BankMotion test{};
    test.start(0,30.f);
    for(unsigned t=1;t<=240;t++)
        assert(!test.observe(t,30.f+(t%2?.02f:0.f)));
    for(unsigned t=241;t<360;t++)
        assert(!test.observe(t,30.f+.01f*(t-240)));
    for(unsigned t=360;t<450;t++)
        assert(!test.observe(t,31.19f-.01f*(t-359)));
    // Single return, a later dump at a new grade, and stale cycles.
    test.start(0,30.f);
    assert(!test.observe(1,30.60f) && !test.observe(2,30.50f));
    assert(!test.observe(3,30.97f) && !test.observe(4,30.87f));
    assert(!test.observe(190,30.97f) && !test.observe(191,30.87f));
    // Two slow descents completing at the same level.
    test.start(0,30.6f);
    for(unsigned t=1;t<=2;t++){
        assert(!test.observe(t*10,30.78f));
        assert(!test.observe(t*10+1,30.72f));
        assert(!test.observe(t*10+2,30.66f));
        assert(test.observe(t*10+3,30.60f)==(t==2));
    }
    assert(test.limit(23,31.f)<30.602f && test.limit(23,30.5f)==30.5f);
    BankMotion lateral=test;
    assert(!lateral.observe(24,30.72f));
    assert(lateral.limit(24,31.f)>=30.72f && lateral.limit(24,31.f)<30.722f);
    assert(!lateral.observe(25,30.60f) && lateral.limit(25,31.f)<30.602f);
    BankMotion cut=test;
    assert(!cut.observe(24,30.40f) && cut.limit(24,31.f)==31.f);
    assert(!test.observe(24,30.94f) && test.limit(24,31.f)==31.f);

    constexpr uint32_t cabCell=264*512+286,bladeEnd=264*512+276;
    static float observed[8]{};
    static bool missing=false;
    auto bankCell=[](uintptr_t ground,uint32_t id)->const float*{
        if(id==cabCell || id==bladeEnd || id==center)
            return missing && id==cabCell?nullptr:observed;
        return getCell(ground,id);
    };
    auto bankStep=[&](unsigned t,float y,bool enabled=true){
        put(w+l.tick,t);observed[0]=y;
        assert(g.prepare(w,l,bankCell,true,enabled));
    };
    auto parkBank=[&](bool enabled){
        g.reset();pose(0.);layers[0]=29.f;rails[0]={};missing=false;
        put(m+l.tread,0.f);put(m+l.speed,0.f);
        for(unsigned t=0;t<=stableTicks;t++){bankStep(t,30.f,enabled);done();}
        assert(g.last().held && (g.last().watching!=0)==enabled);
        g.deposit(w,l,true);
        float cap=limits[cabCell];
        assert(cap>31.8f && cap<31.9f && limits[bladeEnd]==cap);
        done();
        return cap;
    };
    // Exactly two excursions. The same signal near the blade extension
    // and under the body must leave their original limits untouched.
    auto pulses=[&](bool enabled){
        float cap=parkBank(enabled);
        unsigned events=0;
        for(unsigned t=16;t<=45;++t){
            float y=(t>=21 && t<26) || (t>=31 && t<36)?30.78f:30.60f;
            bankStep(t,y,enabled);
            auto& frame=g.last();
            if(frame.pulses){
                assert(enabled && frame.pulses==1 && frame.pulseId==cabCell);
                assert(frame.limited==1 && world[l.dirty]);
                assert(merged(cabCell)>30.60f && merged(cabCell)<30.602f);
                assert(merged(center)<30.002f && merged(bladeEnd)==cap);
                ++events;
            }
            if(t<36 || !enabled)assert(!frame.limited);
            done();g.deposit(w,l,true);
            assert(limits[center]<30.002f && limits[bladeEnd]==cap);
            if(!events)assert(limits[cabCell]==cap);
            else assert(capacity(30.60f,limits[cabCell],9)==0);
            assert(!g.loose.find(cabCell,false));done();
            assert(limits[cabCell]==1.e30f);
        }
        assert(events==unsigned(enabled));
        return cap;
    };
    // Alternating fill and drain attempts at a fixed spot. Feed accepted
    // deposits back into the sampled height, with periodic drainage.
    auto refill=[&](bool enabled){
        parkBank(enabled);
        int accepted=0;
        float level=30.60f;
        for(unsigned t=16;t<=65;t++){
            bankStep(t,level,enabled);done();g.deposit(w,l,true);
            if(t%10==0){
                int count=capacity(level,limits[cabCell],9);
                accepted+=count;
                level+=count*.02f;
            }
            if(t%10==5)level=30.60f;
            done();
        }
        return accepted;
    };
    assert(refill(false)==45 && refill(true)==18);
    float baseline=pulses(false);
    assert(baseline==pulses(true));
    // Duplicate ticks cannot count as new motion or extend the hold.
    for(unsigned i=0;i<20;i++){
        bankStep(45,i%2?30.78f:30.60f);
        assert(!g.last().pulses && g.last().limited==1);done();
    }
    limits[cabCell]=30.45f;
    g.deposit(w,l,true);assert(limits[cabCell]==30.45f);done();
    assert(limits[cabCell]==30.45f);limits[cabCell]=1.e30f;
    float before=30.60f;
    for(unsigned t=46;t<=108;t++){
        bankStep(t,30.60f);
        assert(!g.last().pulses);
        done();g.deposit(w,l,true);
        assert(limits[cabCell]>=before && limits[cabCell]<=baseline);
        before=limits[cabCell];done();
    }
    assert(before==baseline && !g.last().limited);
    pulses(true);missing=true;
    for(unsigned t=46;t<51;t++){bankStep(t,30.60f);done();}
    assert(!g.last().limited);missing=false;
    pulses(true);
    put(m+l.tread,.5f);
    g.deposit(w,l,true);
    assert(limits[cabCell]==baseline && limits[center]<30.002f);done();
    bankStep(46,30.60f);
    assert(!g.last().watching && !g.last().limited && g.last().exits==1);
    assert(merged(cabCell)==baseline && merged(center)<30.002f);done();
    pulses(true);
    bankStep(1,30.60f);assert(!g.last().limited && !g.last().watching && world[l.dirty]);done();
    puts("PASS. Cab pile damping: repeated and ordinary fills, gradual release, native limits, missing samples, movement, reset, opt-out.");
    // Tick 18017, X 71.625 m. Measured solid heights and counts of
    // sleeping grains in each 25 cm column. Re-offering them is synthetic.
    // The game decides how many requests it actually makes.
    constexpr float recorded[]={29.99743f,29.99727f,30.22497f,31.02498f,31.82497f,32.62497f,33.40402f};
    constexpr int sleeping[]={96,126,145,116,67,17,0};
    constexpr uint32_t inner=260*512+286;
    static float sampleStrip[7][8]{};
    auto getStrip=[](uintptr_t a,uint32_t id)->const float*{
        if(id%512==286 && id/512>=260 && id/512<=266)return sampleStrip[id/512-260];
        return getCell(a,id);
    };
    auto playStrip=[&](bool enabled,bool damping){
        pose(0.);g.reset();layers[0]=29.f;rails[0]={};
        put(m+l.tread,0.f);put(m+l.speed,0.f);
        int remaining[7];memcpy(remaining,sleeping,sizeof remaining);
        for(auto& x:sampleStrip)x[0]=30.f;
        bool sawRoom=false,sawFill=false;
        int accepted=0;
        for(unsigned t=0;t<=180;t++){
            if(t==16)for(int i=0;i<7;i++)sampleStrip[i][0]=recorded[i];
            put(w+l.tick,t);
            assert(g.prepare(w,l,getStrip,true,damping,enabled));
            auto& f=g.last();
            if(f.opened)sawRoom=true;
            if(f.aboveProfile)sawFill=true;
            if(t<stableTicks){done();continue;}
            if(f.bankChanged){
                assert(world[l.dirty] && merged(inner)<30.002f);
                for(int i=2;i<6;i++)assert(merged(inner+i*512)>=recorded[i]-.0001f);
            }
            done();g.deposit(w,l,true);
            for(int i=0;i<7;i++){
                auto id=inner+i*512;
                float& top=sampleStrip[i][0];
                if(i<2)assert(limits[id]<30.002f);
                if(t<16)continue;
                int acceptedHere=capacity(top,limits[id],remaining[i]);
                if(i<2)assert(!acceptedHere);
                top+=.02f*acceptedHere;
                accepted+=acceptedHere;remaining[i]-=acceptedHere;
            }
            done();
            assert(limits[inner]==1.e30f && limits[inner+2*512]==1.e30f);
        }
        assert(enabled==sawRoom && enabled==sawFill);
        if(enabled){
            assert(sampleStrip[2][0]<31.4f && sampleStrip[2][0]>31.30f);
            for(int i=2;i<6;i++)assert(sampleStrip[i][0]<sampleStrip[i+1][0]);
        }
        // Stricter live tool clearance takes priority and survives cleanup.
        limits[cabCell]=30.10f;g.deposit(w,l,true);
        assert(limits[cabCell]==30.10f);done();
        assert(limits[cabCell]==30.10f);limits[cabCell]=1.e30f;
        put(m+l.tread,-.4f);put(w+l.tick,181);
        assert(g.prepare(w,l,getStrip,true,damping,enabled));
        assert(g.last().exits && !g.last().opened && merged(inner)<30.002f);done();
        g.deposit(w,l,true);assert(limits[inner]<30.002f);done();
        return accepted;
    };
    assert(playStrip(false,true)==0);
    int settled=playStrip(true,true);
    assert(settled>180 && settled<=345 && playStrip(true,false)==settled);
    BankRoom lip{};
    Site grid{};grid.w=grid.h=512;grid.step=.25f;
    Track diagonal{{64.,30.,64.,0},sqrt(.5),sqrt(.5),1.58,1.08};
    lip.setup(grid,diagonal,{62.,0.,66.,0},264*512+248,30.5f,.25);
    assert(lip.outward==265*512+247 && lip.drop>.14f && lip.drop<.15f);
    assert(lip.open(30.5f,30.5f,30.5f)==30.5f); // no higher neighbor
    assert(lip.open(30.5f,30.2f,32.f)==30.5f); // room still available
    assert(lip.open(31.5f,30.2f,32.f)==30.5f); // excavated
    BankRoom border{};
    border.setup(grid,diagonal,{0.,0.,66.,0},264*512,30.5f,.25);
    assert(!border.enabled());
    printf("PASS. F8 tick 18017, %d of 345 exterior grains fit in simulated strip, zero under tracks. Opt-out, diagonal, edge and departure.\n",settled);
    // F8 tick 28005, X=71.625. At Z=65.625 the track left only
    // 5.64 mm of soil. One cell farther out the wall was 2.56839 m.
    // Offer the measured heights on fresh level ground, respecting both
    // the low inner neighbor and the mod's temporary limits.
    constexpr float face[]={0.f,.00564f,2.56839f,2.70674f,2.62480f,2.64006f,2.64006f,
                            2.64006f,2.52006f,2.48006f,2.40005f,2.26005f,1.99196f};
    constexpr uint32_t columns=sizeof(face)/sizeof(face[0]);
    static float bank[columns][8]{};
    auto readFace=[](uintptr_t a,uint32_t id)->const float*{
        if(id%512==286 && id/512>=261 && id/512<261+columns)return bank[id/512-261];
        return getCell(a,id);
    };
    if(!l.dozers)l.dozers=496;
    uintptr_t list[]={0,m2,m};
    Vec dozers=vec(list,3);
    put(w+l.dozers,uintptr_t(&dozers));
    auto profile=[&](bool member,bool settle){
        g.reset();pose(0.);rails[0]={};layers[0]=29.f;
        put(m+l.tread,0.f);put(m+l.speed,0.f);
        dozers=vec(list,member?3:2);
        for(auto& v:bank)v[0]=30.f;
        for(unsigned tick=0;tick<=180;tick++){
            put(w+l.tick,tick);
            assert(g.prepare(w,l,readFace,true,true,settle));
            if(tick<stableTicks){done();continue;}
            auto& f=g.last();
            assert(f.stops[1].dozer==(member && settle));
            if(tick==stableTicks){
                assert(bool(f.dozerEdges)==(member && settle));
                assert(merged(center)<30.002f);
            }
            done();g.deposit(w,l,true);
            assert(limits[center]<30.002f && limits[inner]<30.002f);
            for(unsigned j=0;j<columns;j++){
                float& t=bank[j][0];
                float goal=30.f+face[j],cap=limits[inner+(1+j)*512];
                if(goal>cap)goal=cap;
                if(t<goal)t+=goal-t>.08f?.08f:goal-t;
            }
            done();
        }
        float steepest=0;
        for(unsigned j=1;j<columns;j++)
            if(bank[j][0]-bank[j-1][0]>steepest)steepest=bank[j][0]-bank[j-1][0];
        assert(bank[0][0]==30.f && bank[7][0]>32.40f);
        if(member && settle){
            assert(bank[2][0]<30.66f && bank[2][0]>30.60f);
            assert(bank[3][0]>bank[2][0] && bank[4][0]>bank[3][0]);
        }
        put(m+l.tread,.5f);
        for(unsigned tick=181;tick<250;tick++){
            pose(-.10*(tick-180));
            put(w+l.tick,tick);
            assert(g.prepare(w,l,readFace,true,true,settle));
            if(tick<206)assert(g.last().exits && merged(center)<30.002f);
            assert(!g.last().opened);done();
        }
        assert(!g.last().held && !g.last().sideCount);
        return steepest;
    };
    const float stockStep=profile(false,true);
    const float dozerStep=profile(true,true);
    assert(stockStep>2.35f && dozerStep<.66f);
    assert(profile(true,false)>1.f);
    // Keep the square machine's behavior even when it has the exact
    // same number of rollers and spacing as a dozer.
    dozers=vec(list,3);
    Site sampleSite{};sampleSite.world=w;
    assert(Guard::isDozer(sampleSite,l,m));
    dozers.end--;
    assert(!Guard::isDozer(sampleSite,l,m));
    dozers=vec(list,3);
    put(w+l.dozers,uintptr_t(0));
    assert(!Guard::isDozer(sampleSite,l,m));
    BankRoom turn{};
    turn.setup(grid,diagonal,{62.,0.,66.,0},264*512+248,30.5f,.25,true);
    assert(turn.inward==263*512+249 && turn.outward==265*512+247);
    assert(turn.open(30.5f,30.5f,32.f,29.6f)==30.5f);
    assert(turn.open(30.5f,30.5f,32.f,30.4f)>30.50f);
    assert(turn.open(30.5f,30.5f,32.f)==30.5f);
    printf("PASS. F8 tick 28005, modeled step %.3f m, comparison profile %.3f m. Dozer identification, slope and release.\n",dozerStep,stockStep);
    // F8 tick 59838. At Z=63.125, two neighbors 25 cm apart differed
    // by 2.94768 m. Re-offer each cell's measured solid and grain volume
    // on flat grade. No flow between cells or rendering is simulated.
    constexpr float rearSurface[][16]={
        {0.04938f,0.04656f,0.00052f,0.00071f,0.00102f,0.00732f,0.05110f,0.34754f,2.84284f,2.52109f,2.19496f,1.80669f,1.47743f,0.93575f,0.55873f,0.50001f},
        {0.03364f,0.02453f,0.01896f,-0.00141f,-0.00204f,0.00000f,0.11963f,3.06731f,2.74303f,2.43003f,2.10124f,1.76859f,1.42920f,1.02546f,0.74128f,0.50546f},
        {0.02924f,0.02030f,0.01256f,0.00003f,0.00000f,0.03697f,0.13953f,2.88439f,2.61316f,2.28120f,1.96861f,1.63925f,1.30608f,1.03669f,0.72326f,0.52274f}
    };
    constexpr unsigned grains[][16]={{2,16,84,153,186,182,154,27},{0,47,109,138,172,178,101,6},{8,54,119,125,129,145,83}};
    static float rearBank[3][16][8]{};
    auto readRear=[](uintptr_t a,uint32_t id)->const float*{
        unsigned x=id%512-305,z=id/512-251;
        if(x<16 && z<3)return rearBank[z][x];
        return getCell(a,id);
    };
    constexpr uint32_t seam=252*512+311;
    constexpr double angle=20.84*3.141592653589793/180.;
    const double cosA=cos(angle),sinA=sin(angle);
    // The rear is opposite the observed blade. Approximate the roller
    // span from the ends of the recorded pressure footprint.
    auto rearPose=[&](double distance,bool flip){
        for(unsigned i=0;i<16;i++){
            const double along=distance-1.55+3.10*(flip?7-i%8:i%8)/7.,side=i<8?-1.08:1.08;
            auto& r=rollers[i];
            r.p={74.972+along*cosA-side*sinA,30.50,62.060+along*sinA+side*cosA,0};
            // Axle from the reported frame quaternion (x, y, z, w).
            r.basis[0]=1-2*(.8233f*.8233f+.0126f*.0126f);
            r.basis[1]=2*(-.0019f*.8233f+.0126f*.5674f);
            r.basis[2]=2*(.0019f*.0126f+.8233f*.5674f);
        }
    };
    auto rearProfile=[&](bool flip,bool ambiguous){
        g.reset();rearPose(0,flip);layers[0]=29.f;rails[0]={};
        dozers=vec(list,3);put(w+l.dozers,uintptr_t(&dozers));
        put(m+l.tread,0.f);put(m+l.speed,0.f);
        if(ambiguous){rollers[5].basis[0]*=-1;rollers[5].basis[2]*=-1;}
        for(auto& row:rearBank)for(auto& v:row)v[0]=30.f;
        for(unsigned tick=0;tick<=180;tick++){
            put(w+l.tick,tick);
            assert(g.prepare(w,l,readRear,true,true,true));
            if(tick<stableTicks){done();continue;}
            auto& f=g.last();
            if(tick==stableTicks){
                auto& stop=f.stops[1];
                assert(stop.dozer && (stop.rear!=0)==!ambiguous);
                assert((Guard::rearEdges(f)>0)==!ambiguous);
                Point blade{72.398,31.087,61.078,0};
                assert(ambiguous || stop.rear*stop.pose.longitudinal(blade)<0.);
                assert(merged(244*512+289)<30.002f); // blade linkage
                assert(merged(252*512+306)<30.002f); // rear support
                if(ambiguous)assert(merged(seam)<30.002f);
                else{
                    assert(merged(seam)>31.70f && merged(seam+1)<32.22f);
                    assert(merged(241*512+284)==1.e30f); // beyond blade
                }
                unsigned checked=0,corner=0;
                for(unsigned j=0;j<f.sideCount;j++){
                    const auto& v=f.sides[j];
                    if(v.slot!=1)continue;
                    auto pos=Guard::cellCenter(f.site,v.id);
                    auto axis=stop.pose.longitudinal(pos);
                    auto rim=stop.rim(axis,stop.pose.across(pos));
                    if(!stop.wrap(axis) || !rim.end)continue;
                    auto d=[&](uint32_t id){
                        auto pt=Guard::cellCenter(f.site,id);
                        return stop.rim(stop.pose.longitudinal(pt),stop.pose.across(pt)).d;
                    };
                    assert(v.room.enabled() && d(v.room.inward)<rim.d && d(v.room.outward)>rim.d);
                    assert(v.motion.phase==BankMotion::waiting);
                    if(rim.side>0.)++corner;
                    ++checked;
                }
                assert(checked>150 && corner>60);
            }
            done();g.deposit(w,l,true);
            assert(limits[252*512+306]<30.002f);
            for(int z=0;z<3;z++)for(int x=0;x<16;x++){
                auto& t=rearBank[z][x][0];
                auto id=(251+z)*512+305+x;
                float goal=30.f+rearSurface[z][x]+grains[z][x]*.02f;
                if(goal>limits[id])goal=limits[id];
                t+=.02f*capacity(t,goal,4);
            }
            done();assert(limits[seam]==1.e30f);
        }
        float step=rearBank[1][7][0]-rearBank[1][6][0];
        assert(step>0 && step<.40f);
        if(ambiguous){
            assert(rearBank[1][6][0]==30.f);
            return step;
        }
        assert(rearBank[1][6][0]>31.90f && rearBank[1][7][0]>32.20f);
        for(int x=1;x<16;x++)assert(fabsf(rearBank[1][x][0]-rearBank[1][x-1][0])<.62f);
        limits[seam]=30.25f;g.deposit(w,l,true);assert(limits[seam]==30.25f);
        done();assert(limits[seam]==30.25f);limits[seam]=1.e30f;
        put(m+l.tread,flip?-.5f:.5f);
        for(unsigned t=181;t<=256;t++){
            rearPose((flip?1.:-1.)*.10*(t-181),flip);
            put(w+l.tick,t);assert(g.prepare(w,l,readRear,true,true,true));
            assert(!g.last().opened);
            if(t==181)assert(merged(seam)>31.90f && merged(seam)<32.15f);
            if(t<=199)assert(g.last().exits && merged(248*512+300)<30.002f);
            done();
        }
        assert(!g.last().held && !g.last().sideCount);
        return step;
    };
    float rearStep=rearProfile(false,false);
    assert(rearProfile(true,false)==rearStep);
    rearProfile(false,true);
    printf("PASS. F8 tick 59838, measured rear step %.3f m, modeled %.3f m. Roller order, corners, blade clearance, ambiguous axles and drive-off.\n",
           rearSurface[1][7]-rearSurface[1][6],rearStep);
    assert(owner(0,-1) && owner(1,0) && !owner(1,1) && !owner(1,-1) && !owner(-1,0));
    g.reset();
    puts("PASS. 44 F8 cells, 13200 simulated attempts, cap restore, movement, time reset, invalid vectors, host rules.");
}
inline void probe(bucket::discovery::Image& im,std::vector<uint8_t>& data){
    auto l=locate(im);
    assert(l.ready() && im.target(l.mergeSite)==l.merge && im.target(l.depositSite)==l.deposit);
    auto path=locateSettlement(im,l);
    assert(path.ready() && im.target(path.earlySite)==path.early && im.target(path.phaseSite)==path.phase);
    auto rest=locateRest(im,l);
    assert(rest.ready() && im.target(rest.site)==rest.push);
    checkRest(l,rest);
    for(auto pos:{rest.site,rest.site+16,rest.site-8,im.find(im.function(rest.push),"488b5d00488b7d084839df0f84........c4413057c9c4437904c209")}){
        assert(pos);
        data.at(pos)^=1;
        assert(!locateRest(im,l).ready() && locate(im).ready());
        data[pos]^=1;
    }
    assert(locateRest(im,l).ready());
    puts("PASS. Coupled grain reaction, sleep report and excavator checks on mapped game. Unsupported sites disable the optional hook.");
    assert(l.dozers);
    auto report=im.function(im.find(im.text,"c5ca5a..........c4c1f97ec1c5ca5a..........896c24..c5f910e8c5f25ac9"));
    auto blade=im.find(report,"4889f24c89f9|e8........4889c54885c00f84........4c8bb424........4889c2498d8e");
    auto thunk=im.target(blade);
    assert(blade && thunk && im.u32(thunk+3)==l.dozers);
    for(auto pos:{blade,thunk+7,thunk+12+im.u32(thunk+8)}){
        data.at(pos)^=1;
        auto basic=locate(im);
        assert(!basic.dozers && basic.ready() && locateSettlement(im,basic).ready());
        data[pos]^=1;
    }
    assert(locate(im).dozers==l.dozers);
    puts("PASS. Native dozer group and fallback to prior bank limits on incompatible group lookup.");
    run(l,path);
    for(auto pos:{path.earlySite,path.phaseSite,path.phaseSite+15,path.earlySite+10}){
        data.at(pos)^=1;
        assert(!locateSettlement(im,l).ready() && locate(im).ready());
        data[pos]^=1;
    }
    assert(locateSettlement(im,l).ready());
    puts("PASS. Optional grain calls verified, incompatible calls leave basic soil support available.");
    printf("Dirt Physics %08x -> %08x and %08x -> %08x. Grid %x, limits %x, pressure lists %x.\n",
           l.mergeSite,l.merge,l.depositSite,l.deposit,l.width,l.tools,l.contacts);
    auto cap=im.find(im.function(l.deposit),"498b87|........c5fa1004a8c5f82ff076..c5fa5c07c5f1efc9");
    auto prod=im.find(im.function(im.target(l.mergeSite-23)),"4c8b8b|........4c8b83........4c89d0c5fa1005");
    assert(cap && prod);
    auto source=im.find(im.function(l.merge),"488bb9|........488bb1........c681........004c8ba1........488ba9........4889fb4829f3");
    auto pose=im.find(im.function(im.target(l.mergeSite-57)),"488b8b|........4a8d0cb9c5fe6f4140c4c17e7f8680000000");
    assert(source && pose);
    for(auto pos:{l.mergeSite,l.depositSite+1,l.getCell,cap,prod,source,pose}){
        data.at(pos)^=1;
        assert(!locate(im).ready());
        data[pos]^=1;
    }
    uint32_t shifted=l.tools+128;
    put(uintptr_t(&data[cap]),shifted);put(uintptr_t(&data[prod+7]),shifted);put(uintptr_t(&data[prod]),shifted+24);
    assert(locate(im).tools==shifted);
    put(uintptr_t(&data[cap]),l.tools);put(uintptr_t(&data[prod+7]),l.tools);put(uintptr_t(&data[prod]),l.tools+24);
    uint8_t saved[22];
    auto at=l.deposit+256;
    memcpy(saved,&data.at(at),sizeof saved);
    memcpy(&data[at],&data.at(l.depositSite-16),sizeof saved);
    assert(!locate(im).ready());
    memcpy(&data[at],saved,sizeof saved);
    assert(locate(im).ready());
    puts("PASS. Both soil calls, paired field relocation, ambiguous or inconsistent soil layout rejected.");
}
}
}
