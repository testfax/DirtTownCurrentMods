#include "controls.hpp"
#include "checks.hpp"
#include <stdlib.h>
#include "display.hpp"
#include <vector>
#include <assert.h>
#include <stdio.h>
#include <limits>
#include <initializer_list>
using namespace bucket;

static Quat orientation(float tilt,float yaw) {
    float a=tilt*rad*.5f,b=yaw*rad*.5f;
    return {sinf(a)*cosf(b),cosf(a)*sinf(b),-sinf(a)*sinf(b),cosf(a)*cosf(b)};
}
template<typename T>void writeAt(uintptr_t address,T val){memcpy((void*)address,&val,sizeof val);}
static unsigned char sim[0x38000]{},machine[0x3040]{},part[0x100]{};
void testMount();
void testDisplay(uintptr_t game,uintptr_t m);

namespace {
int allocations,failAfter,releases;
void testRelease(void* ptr){assert(ptr);releases++;free(ptr);}
void* testAlloc(size_t bytes){
    if(failAfter==allocations)return nullptr;
    allocations++;
    return malloc(bytes);
}
void testControls(){
    using namespace bucket::controls;
    for(int extra=0;extra<2;extra++){
        for(int capacity=0;capacity<4;capacity++){
            const unsigned n=104+extra;
            const unsigned nr=n+(capacity&1),nd=n+((capacity>>1)&1);
            auto rows=(Control*)calloc(nr,sizeof(Control));
            auto defs=(Definition**)calloc(nd,sizeof(Definition*));
            assert(rows && defs);
            Registry registry{};
            registry.rows={rows,rows+n,rows+nr};registry.definitions={defs,defs+n,defs+nd};
            rows[16].id="loader.lift";rows[16].scope=6;
            rows[37].id="machines.implement_lock";rows[37].section="SWITCHES";
            Definition other{};
            if(extra){rows[104].id="mod.other";defs[104]=&other;}
            Switch sw{};
            if(capacity==0){
                for(int fail=0;fail<2;fail++){
                    allocations=releases=0;failAfter=fail;
                    assert(sw.add(&registry,testAlloc,testRelease)==-1);
                    assert(allocations==releases);
                    assert(registry.rows.first==rows && registry.rows.end==rows+n);
                    assert(registry.definitions.first==defs && registry.definitions.end==defs+n);
                }
            }
            allocations=releases=0;failAfter=-1;
            assert(sw.add(&registry,testAlloc,testRelease)==int(n));
            assert(sw.add(&registry,testAlloc,testRelease)==int(n));
            assert(check(registry.rows,n+1) && check(registry.definitions,n+1));
            const auto& entry=registry.rows.first[n];
            assert(!strcmp(entry.id,"loader.bucket_auto_level") && entry.scope==6);
            assert(f1Row(entry));
            for(unsigned i=0;i<n;i++)assert(!f1Row(registry.rows.first[i]));
            Control foreign=entry;
            char duplicate[]="loader.bucket_auto_level";
            foreign.id=duplicate;assert(!f1Row(foreign));
            foreign=entry;foreign.scope=9;assert(!f1Row(foreign));
            foreign=entry;foreign.owner=0;assert(!f1Row(foreign));
            assert(!strcmp(entry.title,"Bucket Auto Level") && !strcmp(entry.section,"SWITCHES"));
            assert(entry.owner==-1 && !entry.kind && !entry.global && !entry.dispatch);
            auto* def=registry.definitions.first[n];
            assert(check(def->keys,1) && !strcmp(def->keys.first->str,"Left Alt + L"));
            assert(!strcmp(registry.rows.first[37].id,"machines.implement_lock"));
            if(extra){
                assert(!strcmp(registry.rows.first[104].id,"mod.other"));
                assert(registry.definitions.first[104]==&other);
            }
            assert(allocations==releases);
            free(registry.rows.first);free(registry.definitions.first);
        }
    }
    // The game can initialize its keyboard, controller and joystick
    // bindings before the mod is ready. Preserve existing rows and overrides.
    for(int failure=0;failure<=5;failure++){
        Registry reg{}; Bindings b{};
        auto fill=[](auto& vector){
            using PointerType=decltype(vector.first);
            vector.first=(PointerType)calloc(104,sizeof(*vector.first));
            assert(vector.first);
            vector.end=vector.cap=vector.first+104;
        };
        fill(reg.rows);fill(reg.definitions);
        fill(b.current);fill(b.defaults);fill(b.overrides);
        reg.rows.first[16].id="loader.lift";reg.rows.first[16].scope=6;
        reg.rows.first[37].id="machines.implement_lock";reg.rows.first[37].section="SWITCHES";
        auto test=factoryBinding();test.device[0].primary.code=65;
        b.current.first[37]=test;
        b.defaults.first[37]=factoryBinding();
        uint8_t payload[104]={3,1};
        b.overrides.first[37]={payload,payload+104,payload+104};
        auto saved=b;auto original=reg;
        Switch sw{};failAfter=failure;allocations=releases=0;
        int row=sw.add(&reg,testAlloc,testRelease,&b);
        if(failure<5){
            assert(row==-1 && !memcmp(&saved,&b,sizeof b));
            assert(!memcmp(&original,&reg,sizeof reg));
        }else{
            assert(row==104 && check(b.current,105) && check(b.defaults,105) && check(b.overrides,105));
            auto& key=b.current.first[104].device[0].primary;
            assert(key.type==1 && key.code==15 && key.modifier==1 && key.modifierCode==226);
            assert(!memcmp(&b.current.first[104],&b.defaults.first[104],sizeof(DeviceSet)));
            key.type=0;
            assert(sw.add(&reg,testAlloc,testRelease,&b)==104 && key.type==0);
        }
        assert(b.current.first[37].device[0].primary.code==65);
        assert(b.defaults.first[37].device[0].primary.code==15);
        assert(b.overrides.first[37].first==payload);
        assert(allocations==releases);
        free(b.current.first);free(b.defaults.first);free(b.overrides.first);
        free(reg.rows.first);free(reg.definitions.first);
    }
    puts("PASS Late control registration, unchanged user bindings, all five allocation failures");
    puts("PASS Loader control registration, allocation failure, other custom controls and duplicate protection");
}
}

int main(int argc,char** argv){
    checks::patterns();
    checks::terrain::run();
    checks::terrain::checkRest({},{});
    layout=checks::fixture();
    if(argc>1 && !checks::probe(argv[1])){
        fputs("The supplied image did not pass full compatibility checks.\n",stderr);
        return 1;
    }
    testControls();
    testMount();
    float degrees;
    assert(!pitch({},degrees));
    assert(!pitch({0,0,std::numeric_limits<float>::quiet_NaN(),1},degrees));
    assert(!pitch({0,1,1,0},degrees));
    for(int y=-180;y<=180;y+=15) for(int t=-900;t<=900;t++){
        float a=t*.1f;
        Quat q=orientation(a,(float)y);
        assert(pitch(q,degrees)&&fabsf(degrees-a)<.001f);
        assert(pitch({-q.x,-q.y,-q.z,-q.w},degrees)&&fabsf(degrees-a)<.001f);
    }
    uintptr_t site=(uintptr_t)sim,m=(uintptr_t)machine,tool=(uintptr_t)part,game=0x140000000ull;
    writeAt(m,game+layout.wheelLoader);
    Reading rd{};
    assert(!sample(game,0,rd));
    assert(!sample(game,m,rd));
    writeAt(m+layout.couplerPose,orientation(9,76));
    assert(sample(game,m,rd)&&rd.tool==Tool::Mount&&fabsf(rd.degrees-9)<.001f);
    writeAt(m+layout.attachment,tool);
    writeAt(tool,game+layout.toolInterface);
    assert(!sample(game,m,rd));
    writeAt(m+layout.orientation,orientation(-14,118));
    testDisplay(game,m);
    uintptr_t spec=site+0x4000,ram=site+0x7000;
    writeAt(m+layout.specification,spec);
    writeAt(m+layout.hydraulics,ram);
    writeAt(ram+layout.hingeJoint,uintptr_t(1));
    writeAt(spec+layout.lowLimit,-30.f);writeAt(spec+layout.highLimit,55.f);
    writeAt(spec+layout.tiltRate,.8f);
    assert(correction(game,m,1,0,1,.016f)==0); // commanded but stationary
    assert(correction(game,m,-1,0,1,.016f)==0);
    writeAt(m+layout.armVelocity,.2f);
    const Tool kinds[]={Tool::Bucket,Tool::Plow,Tool::Other,Tool::Bucket,Tool::Forks,Tool::Jib,Tool::Other};
    for(int i=0;i<7;i++){
        writeAt(tool+layout.kind,(unsigned char)i);
        assert(sample(game,m,rd)&&rd.tool==kinds[i]&&fabsf(rd.degrees+14)<.001f);
        for(float lift : {1.f,-1.f}){
            writeAt(m+layout.armVelocity,.2f*lift);
            assert(correction(game,m,lift,0,1,.016f)<0.f);
            assert(correction(game,m,lift,-.2f,1,.016f)==-.2f);
            assert(correction(game,m,lift,.4f,1,.016f)==.4f);
        }
    }
    assert(correction(game,m,0,0,1,.016f)==0);
    assert(correction(game,m,1,0,0,.016f)==0);
    assert(correction(game,m,1,0,1,0)==0);
    // On the December 13 build 0x30 in the ram now holds inertia.
    // A nonzero load alone must never suppress auto level.
    if(!layout.couplingOnRam)writeAt(ram+0x30,1250.f);
    auto couplingBase=layout.couplingOnRam?ram:m;
    assert(correction(game,m,1,0,1,.016f)<0.f);
    writeAt(couplingBase+layout.couplingSteps,2);
    assert(correction(game,m,1,0,1,.016f)==0);
    ReturnToZero coupling{tool,0};
    assert(correction(game,m,0,0,1,.016f,&coupling)==0 && !coupling.tool);
    writeAt(couplingBase+layout.couplingSteps,0);
    writeAt(ram+layout.hingeJoint,uintptr_t(0));
    assert(correction(game,m,1,0,1,.016f)==0);
    writeAt(ram+layout.hingeJoint,uintptr_t(1));
    for(auto off:{layout.hold,layout.floatMode}){
        writeAt(m+off,uint8_t(1));assert(correction(game,m,1,0,1,.016f)==0);
        writeAt(m+off,uint8_t(0));
    }
    for(float limit:{-30.f,55.f}){
        writeAt(m+layout.armAngle,limit*rad);
        float lift=limit>0?1.f:-1.f;
        assert(correction(game,m,lift,0,1,.016f)==0);
        assert(correction(game,m,-lift,0,1,.016f)<0);
    }
    writeAt(m+layout.armAngle,0.f);
    // Enabling auto level at rest must work even at either lift limit.
    int cases=0;
    for(int spherical:{0,1})for(int hz:{30,60,120,240})
    for(float power:{1.f,.2f})for(float arm:{-30.f,0.f,55.f})for(float start:{-46.f,-5.f,-.3f,0.f,.3f,5.f,55.f}){
        writeAt(ram+layout.sphericalJoint,uintptr_t(spherical));
        writeAt(m+layout.armAngle,arm*rad);
        writeAt(m+layout.armVelocity,0.f);
        float dt=1.f/hz,target=.08f,actual=target;
        ReturnToZero initial{tool,0};
        for(int i=0;i<hz*(power<1?8:3);i++){
            writeAt(m+layout.tiltAngle,actual);
            writeAt(ram+(spherical?layout.sphericalTarget:layout.hingeTarget),target);
            writeAt(m+layout.orientation,orientation(start-(actual-.08f)/rad,60));
            float u=correction(game,m,0,0,power,dt,&initial);
            assert(fabsf(u)<=1.f && u*start>=0);
            target+=u*.8f*power*dt;
            actual+=(target-actual)*dt*12;
        }
        assert(!initial.tool && initial.seconds<3.f);
        assert(fabsf(start-(actual-.08f)/rad)<.04f);
        // Oscillation or driving over a hill must not restart it at rest.
        writeAt(m+layout.orientation,orientation(12,60));
        assert(correction(game,m,0,0,1,dt,&initial)==0);
        cases++;
    }
    for(auto off:{layout.hold,layout.floatMode}){
        ReturnToZero initial{tool,0};
        writeAt(m+off,uint8_t(1));
        assert(correction(game,m,0,0,1,.016f,&initial)==0 && !initial.tool);
        writeAt(m+off,uint8_t(0));
    }
    ReturnToZero initial{tool,0};
    assert(correction(game,m,0,.35f,1,.016f,&initial)==.35f && !initial.tool);
    initial={tool+1,0};
    assert(correction(game,m,0,0,1,.016f,&initial)==0 && !initial.tool);
    initial={tool,0};
    for(int i=0;i<260;i++)correction(game,m,0,0,1,1.f/60,&initial);
    assert(!initial.tool);
    printf("PASS. %d stationary returns including both stops and both tilt rams. Override, replacement, hold, float and timeout.\n",cases);
    // Both hydraulic arrangements. Simulate actuator lag at several tick rates.
    for(int spherical:{0,1})for(int hz:{30,60,120,240})for(float lift:{1.f,-1.f})
    for(float start:{-32.f,-2.f,0.f,2.f,32.f}){
        writeAt(ram+layout.sphericalJoint,uintptr_t(spherical));
        float dt=1.f/hz,target=0.f,actual=0.f;
        for(int i=0;i<hz*2;i++){
            writeAt(m+layout.armAngle,lift*.2f*i*dt);
            writeAt(m+layout.armVelocity,lift*.2f);
            writeAt(m+layout.tiltAngle,actual);
            writeAt(ram+(spherical?layout.sphericalTarget:layout.hingeTarget),target);
            writeAt(m+layout.orientation,orientation(start-actual/rad,60));
            float u=correction(game,m,lift,0,1,dt);
            assert(fabsf(u)<=1.f && u*start>=0);
            target+=u*.8f*dt;
            actual+=(target-actual)*dt*12;
        }
        assert(fabsf(start-actual/rad)<.061f);
    }
    writeAt(m+layout.attachment,uintptr_t(0));
    assert(correction(game,m,1,0,1,.016f)==0);
    writeAt(m,game+0x55555);
    assert(!sample(game,m,rd));
    puts("PASS. Pitch, tool types, manual priority, detachment, arm limits and leveling.");
}
static Dial dial;
static Item items[Count+2];
void testDisplay(uintptr_t game,uintptr_t m){
    LivePart part{};
    part.name=podName;
    part.len=sizeof(podName)-1;
    uint8_t ranges[44*Count]{};
    LiveMesh mesh{&part,&part+1,&part+1,ranges,ranges+sizeof ranges,ranges+sizeof ranges};
    auto render=[&](){
        for(unsigned i=0;i<Count;i++)items[i].range=i;
        ItemList list{items,items+Count,items+Count};
        assert(display(game,m,&mesh,&list,0,false));
        return list.end;
    };
    writeAt(m+layout.payloadKg,12340.f);
    auto kg=layout.payloadKg;
    layout.payloadKg=0;
    assert(render()[-1].range==LoadMissing);
    layout.payloadKg=kg;
    auto end=render();
    assert(end[-5].range==LoadDot);
    for(int i=1;i<=4;i++)assert(end[i-5].range==Load+unsigned(i));
    auto tool=read<uintptr_t>(m+layout.attachment);
    writeAt(m+layout.attachment,uintptr_t(0));
    assert(render()[-1].range==LoadMissing);
    writeAt(m+layout.attachment,tool);
    writeAt(m+layout.payloadKg,0.f);
    assert(render()[-1].range==Load);
    puts("PASS. Loader display with 12.34 t, empty coupler and zero load.");
}
static std::vector<uint8_t> fixture(int version,float dir,bool metal,bool glass){
    std::vector<uint8_t> bytes(2048);
    auto p=bytes.data();
    Header h={0x4d474944,unsigned(version),6,2,8,12};
    append(p,&h,sizeof h);
    const Part parts[]={
        {"rear",-1,{0,0,0},{0,0,0,1}},
        {"front",-1,{0,0,dir},{0,0,0,1}},
        {"cab_seat",0,{0,.75f,0},{0,0,0,1}},
        {"cab_wheel",0,{.04f,1.16f,.62f*dir},{0,0,0,1}},
        {"arm",1,{0,0,0},{0,0,0,1}},
        {"cab_frame",0,{0,.12f,0},{0,0,0,1}}
    };
    append(p,parts,sizeof parts);
    Range ranges[]={{5,10,0,metal?6u:0u,0},{0,glass?5u:10u,6,glass?6u:0u,4}};
    append(p,ranges,sizeof ranges);
    for(int i=0;i<8;i++){
        float x=i%4<2?-.8f:.8f,z=i%2?1.f:-.5f;
        Vertex v={{x,i<4?2.f+x*.08f:2.09f,z*dir},{0,-1,0},0xffffffff};
        append(p,&v,sizeof v);
    }
    unsigned ix[]={0,2,1,2,3,1,0,2,1,2,3,1};
    append(p,ix,sizeof ix);
    if(version==4){
        uint32_t groups=1;append(p,&groups,4);
        char name[32]="paint";append(p,name,32);
        int map[]={0,-1};append(p,map,8);
    }
    if(version==3){unsigned n=0;append(p,&n,4);}
    bytes.resize(p-bytes.data());return bytes;
}
void testMount(){
    assert(dial.build());
    float halfWidth=0,peak=0;
    for(unsigned i=0;i<dial.nv;i++){
        auto pos=faceAxes(dial.v[i].pos);
        halfWidth=fmaxf(halfWidth,fabsf(pos.x));
        peak=fmaxf(peak,pos.y);
    }
    assert(fabsf(halfWidth-.055f)<.00001f && fabsf(peak-drop-.0045f)<.00001f);
    // The shared stem must reach both the roof plate and the back of
    // the dial. Keep the payload housing clear of the header, including
    // the high rear lip created by the downward tilt of the face.
    auto bounds=[](unsigned first,unsigned last){
        float low=1.f,high=-1.f;
        for(unsigned i=first;i<last;i++){
            float y=faceAxes(dial.v[i].pos).y;
            low=fminf(low,y);high=fmaxf(high,y);
        }
        return Point{low,high};
    };
    constexpr unsigned boxVerts=6*4;
    auto plate=bounds(0,2*boxVerts);
    auto stem=bounds(2*boxVerts,3*boxVerts);
    auto foot=bounds(5*boxVerts,6*boxVerts);
    auto instruments=bounds(12*boxVerts,dial.nv);
    assert(stem.y>plate.x && stem.x<foot.y);
    assert(drop-instruments.y>.046f && drop-instruments.y<.049f);
    assert(fabsf(drop-.141f)<.000001f);
    puts("PASS. Roof plate and foot overlap the stem, gauge clearance exceeds 46 mm.");
    for(unsigned k=0;k<dial.ni;k+=3){
        for(unsigned i=k;i<k+3;i++)assert(dial.idx[i]<dial.nv);
        auto a=dial.v[dial.idx[k]],b=dial.v[dial.idx[k+1]],c=dial.v[dial.idx[k+2]];
        assert((b.pos-a.pos).cross(c.pos-a.pos).dot(a.normal)>0);
    }
    for(int ver:{2,3,4})for(float sign:{-1.f,1.f})for(bool metal:{false,true})for(bool glass:{false,true}){
        auto bytes=fixture(ver,sign,metal,glass);Asset a{};Fit f{};
        assert(a.parse(bytes.data(),bytes.size()));
        if(!metal && !glass){assert(!fit(a,f));continue;}
        assert(fit(a,f) && f.rear==0 && f.forward==sign && f.metal==metal);
        assert(fabsf(f.roof.x-(.04f-.405f*sign))<.0001f);
        assert(fabsf(f.roof.y-(metal?2.12f+f.roof.x*.08f:2.09f))<.0001f && f.roof.z*sign>.6f);
        std::vector<uint8_t> out(bytes.size()+addedBytes(a,dial));
        assemble(a,dial,f,out.data());Asset b{};
        assert(b.parse(out.data(),out.size()) && b.h.parts==7 && b.h.ranges==2+Count);
        assert(!fit(b,f));
        assert(!memcmp(a.parts,b.parts,6*sizeof(Part))&&!memcmp(a.ranges,b.ranges,sizeof(Range)*2));
        assert(!memcmp(a.indices,b.indices,48)&&!memcmp(a.vertices,b.vertices,8*sizeof(Vertex)));
        assert(!memcmp(a.tail,b.tail,a.tailSize));
        if(ver==4)for(unsigned k=0;k<Count;k++)assert(read<int>(uintptr_t(b.tail)+44+4*k)==-1);
        for(unsigned k=2;k<b.h.ranges;k++){
            auto r=b.ranges[k];assert(r.material==10 && r.part==6 && safeRange(b.h,r));
            for(unsigned i=0;i<r.count;i++)assert(b.indices[r.first+i]+r.base<b.h.vertices);
        }
        Frame frame;
        assert(relative(b,6,0,frame));
        Vec under=frame.point(tiltBack({0,drop,0}));
        assert(fabsf(under.y-f.roof.y)<1.e-5f && fabsf(under.x-f.roof.x)<1.e-5f);
        assert(frame.z.z*sign>.89f && frame.z.y>.2f && frame.z.x*sign<-.34f);
        for(int turn=0;turn<360;turn+=10){
            auto q=orientation(13,float(turn));
            Vec mounted=rotate(q,frame.t)+rotate(q,frame.dir(tiltBack({0,drop,0})));
            Vec roof=rotate(q,under);Vec diff=mounted-roof;assert(diff.dot(diff)<1.e-10f);
        }
        a.h.vertices=3;assert(!fit(a,f)||!glass);
    }
    for(int i=-900;i<=900;i++)for(bool automatic:{false,true}){
        for(unsigned k=0;k<Count;k++){
            auto& item=items[k];item.range=k;
            item.pose={{1,0,0},0,{0,1,0},0,{0,0,1},0,{}, {5.3,10.2,20.1,0}};
        }
        int tool=(i+900)%6;
        auto n=arrange(items,{i*.1f,Tool(tool)},true,automatic);
        int shown=i>550?-550:i< -460?460:-i;
        int v=shown<0?-shown:shown;
        assert(n==5u+automatic+(v>0)+(v>=100));
        assert(items[0].range==Case && items[1].range==Pointer);
        assert(items[2+automatic].range==Label+tool);
        if(automatic)assert(items[2].range==Auto);
        if(v)assert(items[3+automatic].range==(shown>0?Plus:Minus));
        auto& needle=items[Pointer].pose;
        assert(fabsf(needle.y.x-cosf(shown*.1f*rad))<.00001f);
        assert(fabsf(needle.y.y-sinf(shown*.1f*rad))<.00001f);
        assert(fabsf(needle.x.cross(needle.y).dot(needle.z)-1)<.00001f);
        assert(needle.position[0]==5.3 && needle.position[1]==10.2);
        if(!i)assert(needle.y.x==1 && needle.y.y==0);
        assert(items[n-1].pose.x.x==1 && items[n-1].pose.y.y==1);
        assert(items[n-2].pose.position[0]<5.3);
        assert(items[n-1].range==(v<=5?Mint:Amber)+v%10);
        assert(items[n-2].range==(v<=5?Mint:Amber)+v/10%10);
        assert(fabs((items[n-2].pose.position[0]-items[n-1].pose.position[0])-.00968)<.000001);
    }
    for(unsigned k=0;k<Count;k++){
        items[k].range=k;
        items[k].pose={{1,0,0},0,{0,1,0},0,{0,0,1},0,{}, {0,0,0,0}};
    }
    // Every representable integer kg reading and both sides of each
    // round-to-nearest threshold, while filling the largest dial layout.
    for(unsigned kg=0;kg<99995;kg++){
        auto n=payload(items,8,float(kg));
        unsigned v=(kg+5)/10;
        assert(n==12+(v>=1000?1u:0u) && items[8].range==LoadDot);
        if(v>=1000)assert(items[9].range==Load+v/1000);
        assert(items[n-3].range==Load+v/100%10);
        assert(items[n-2].range==Load+v/10%10);
        assert(items[n-1].range==Load+v%10);
        assert(items[n-3].pose.position[0]>0 && items[n-1].pose.position[0]<0);
    }
    for(float kg:{-1.f,99995.f,std::numeric_limits<float>::quiet_NaN(),
                  std::numeric_limits<float>::infinity()}){
        assert(payload(items,8,kg)==9 && items[8].range==LoadMissing);
    }
    puts("PASS. Payload in metric tonnes, kg rounding from 0 to 99994 and missing data.");
    printf("PASS. Roof and cab volume, rotated frame, both directions, DIGM 2-4, %u triangles, 1801 readings.\n",dial.ni/3);
}
