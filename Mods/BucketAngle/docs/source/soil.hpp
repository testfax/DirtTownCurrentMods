#pragma once
#include "soil_discovery.hpp"
#include <math.h>

namespace bucket::soil {
// Hold the original support height even when a pressure sample disappears.
// Keep the pile transition separate from the weight-bearing surfaces.
constexpr uint32_t stableTicks=15, maxCells=16384, maxRefs=65536;
constexpr uint32_t maxSides=16384, maxLimits=maxCells+maxSides;
constexpr float contactGap=.12f, allowance=.001f;
using Surface=const float*(*)(uintptr_t,uint32_t);
struct Pair {uint32_t id;float limit;};
struct Vec {uintptr_t first,end,capacity;};
static_assert(sizeof(Pair)==8 && sizeof(Vec)==24);
template<class T> inline T fetch(uintptr_t p){
    T result;
    memcpy(&result,(const void*)p,sizeof(T));
    return result;
}
inline bool pointer(uintptr_t p,size_t align){
    return p>=65536 && p<0x0000800000000000ULL && !(p&(align-1));
}
template<class T> struct View {
    uintptr_t first;
    uint32_t size;
    bool open(uintptr_t at,uint32_t max){
        Vec v=fetch<Vec>(at);
        first=v.first;size=0;
        if(!first)return v.end==0 && v.capacity==0;
        if(!pointer(first,alignof(T)) || v.end<first || v.capacity<v.end ||
           v.capacity>=0x0000800000000000ULL || (v.end-first)%sizeof(T) ||
           (v.capacity-first)%sizeof(T) || v.end-first>uint64_t(max)*sizeof(T))return false;
        size=uint32_t((v.end-first)/sizeof(T));return true;
    }
    uintptr_t at(uint32_t i) const {return first+sizeof(T)*i;}
    T get(uint32_t i) const {return fetch<T>(at(i));}
};
inline bool owner(int session,int player){return session==0 || (session==1 && player==0);}
inline bool height(float h){return h>-100000.f && h<100000.f;}
struct Point {double x,y,z,pad;};
struct Wheel {float basis[16];Point p;};
static_assert(sizeof(Wheel)==96 && offsetof(Wheel,p)==64);
inline double horizontal(Point p,Point q){
    double x=p.x-q.x,z=p.z-q.z;
    return x*x+z*z;
}
inline bool withinStop(Point a,Point b){
    return horizontal(a,b)<=.18*.18 && a.y-b.y>=-.55 && a.y-b.y<=.55;
}
constexpr uint32_t maxSlots=4096;
// A pair of roller runs supplies the heading and spacing without relying
// on slot ordering, a particular machine ID or an axis-aligned world box.
struct Track {
    Point center;
    double ux,uz,half,rail;
    double longitudinal(Point p) const {return (p.x-center.x)*ux+(p.z-center.z)*uz;}
    double along(Point p) const {return fabs(longitudinal(p));}
    // The pressure pass takes the horizontal axle from column zero of
    // each wheel transform. Its cross product with up points forward.
    // Require agreement on BOTH runs before shortening the rear clearance.
    // Reversing the fitted axis or reordering rollers cannot swap the ends.
    int rearSign(const View<Wheel>& poses) const {
        int sign=0;
        for(uint32_t i=0;i<poses.size;i++){
            const auto wheel=poses.get(i);
            const double x=wheel.basis[0],y=wheel.basis[1],z=wheel.basis[2];
            double n=x*x+z*z,dot=z*ux-x*uz;
            if(!(n>.64 && fabs(n+y*y-1.)<.04 && dot*dot>.96*n))return 0;
            int dir=dot>0?1:-1;
            if(sign && sign!=dir)return 0;
            sign=dir;
        }
        return sign;
    }
    double across(Point p) const {return fabs((p.z-center.z)*ux-(p.x-center.x)*uz);}
    double length() const {
        // Include the short space from the last roller to the blade.
        // Apply the same allowance at both ends for reverse travel.
        double pad=half*1.10;
        return half+(pad<.8?.8:pad>1.75?1.75:pad);
    }
    double width() const {return rail+.50;}
    bool overlaps(const Track& b) const {
        double c=fabs(ux*b.ux+uz*b.uz),s=fabs(ux*b.uz-uz*b.ux);
        return along(b.center)<=length()+c*b.length()+s*b.width() &&
            across(b.center)<=width()+s*b.length()+c*b.width() &&
            b.along(center)<=b.length()+c*length()+s*width() &&
            b.across(center)<=b.width()+s*length()+c*width();
    }
    static bool fit(const View<Wheel>& poses,Track& out){
        if(poses.size<10 || poses.size>64)return false;
        Point p[64];
        for(uint32_t i=0;i<poses.size;i++){
            p[i]=poses.get(i).p;
            if(!(fabs(p[i].x)<1.e7 && fabs(p[i].z)<1.e7 && fabs(p[i].y)<1.e5))return false;
        }
        // Fit the two complete rows instead of using one pair of rollers
        // for the heading. A single unloaded roller may move off axis.
        uint32_t group[64]{},order[64],groups=0;
        double ux=0,uz=0;
        for(uint32_t start=0;start<poses.size;start++){
            if(group[start])continue;
            if(++groups>2)return false;
            uint32_t count=1;
            order[0]=start;group[start]=groups;
            for(uint32_t k=0;k<count;k++){
                auto v=p[order[k]];
                for(uint32_t j=0;j<poses.size;j++){
                    if(group[j] || fabs(v.y-p[j].y)>.55)continue;
                    double d=horizontal(v,p[j]);
                    if(d>.12*.12 && d<1.05*1.05){group[j]=groups;order[count++]=j;}
                }
            }
            if(count<4)return false;
            double farthestSq=0,dx=0,dz=0;
            for(uint32_t i=0;i<count;i++)for(uint32_t j=0;j<i;j++){
                auto a=p[order[i]],b=p[order[j]];
                double d=horizontal(a,b);
                if(d>farthestSq){farthestSq=d;dx=b.x-a.x;dz=b.z-a.z;}
            }
            if(farthestSq<1.)return false;
            double k=(ux*dx+uz*dz<0?-1.:1.)/sqrt(farthestSq);
            ux+=dx*k;uz+=dz*k;
        }
        double norm=sqrt(ux*ux+uz*uz);
        if(groups!=2 || norm<1.98)return false;
        ux/=norm;uz/=norm;
        Point a=p[0];
        double dx,dz;
        double minT=0,maxT=0,minV=0,maxV=0,sy=0,t[64],v[64];
        for(uint32_t i=0;i<poses.size;i++){
            dx=p[i].x-a.x;dz=p[i].z-a.z;
            t[i]=dx*ux+dz*uz;v[i]=dz*ux-dx*uz;
            if(t[i]<minT)minT=t[i];
            if(t[i]>maxT)maxT=t[i];
            if(v[i]<minV)minV=v[i];
            if(v[i]>maxV)maxV=v[i];
            sy+=p[i].y;
        }
        if(maxT-minT<1.6 || maxT-minT>12. || maxV-minV<1.45 || maxV-minV>3.80)return false;
        uint32_t left=0,right=0;
        for(uint32_t i=0;i<poses.size;i++){
            if(v[i]-minV<.19)left++;
            else if(maxV-v[i]<.19)right++;
            else return false;
            bool neighbor=false,pair=false;
            for(uint32_t j=0;j<poses.size;j++){
                double dt=fabs(t[i]-t[j]),dv=fabs(v[i]-v[j]);
                if(dt>.12 && dt<1.05 && dv<.20 && fabs(p[i].y-p[j].y)<.55)neighbor=true;
                if(dt<.60 && dv>1.25)pair=true;
            }
            if(!neighbor || !pair)return false;
        }
        if(left<4 || right<4)return false;
        double mt=(minT+maxT)*.5,mv=(minV+maxV)*.5;
        out={{a.x+ux*mt-uz*mv,sy/poses.size,a.z+uz*mt+ux*mv,0},ux,uz,
             (maxT-minT)*.5,(maxV-minV)*.5};
        return true;
    }
};
struct Stop {
    uintptr_t key;
    uint32_t age,wheels;
    Point first,last;
    bool seeded;
    Track anchor,pose;
    bool leaving,rebuilt,dozer;
    uint32_t quiet;
    int rear;
    // The blade needs the longer guard. At the rear start the bank
    // half a metre beyond the last roller, as along the two tread edges.
    double endLimit(double axis) const {
        return rear*axis>0?pose.half+.50:pose.length();
    }
    bool wrap(double axis) const {return dozer && rear*axis>=0;}
    struct Rim {double d,end,side;};
    Rim rim(double axis,double v) const {
        double end=fabs(axis)-endLimit(axis)+.34,side=v-pose.width()+.34;
        if(end<0)end=0;
        if(side<0)side=0;
        return {sqrt(end*end+side*side)-.34,axis<0?-end:end,side};
    }
    bool stepOK(uintptr_t m,const View<Wheel>& poses) const {
        if(key!=m || wheels!=poses.size || !wheels || !pose.half)return false;
        auto inRange=[](Point a,Point b){
            return horizontal(a,b)<=.70*.70 && fabs(a.y-b.y)<=.60;
        };
        return inRange(first,poses.get(0).p) && inRange(last,poses.get(wheels-1).p);
    }
    bool matches(uintptr_t m,const View<Wheel>& poses) const {
        return key==m && wheels==poses.size && wheels &&
            withinStop(first,poses.get(0).p) && withinStop(last,poses.get(wheels-1).p);
    }
    // Very small impulses can momentarily exceed the acquisition threshold
    // when a parked machine rocks. Check wheel displacement as well as speed.
    static bool still(uintptr_t m,const Layout& l,bool parked){
        float speed=fetch<float>(m+l.speed),tread=fetch<float>(m+l.tread);
        float maxSpeed=parked?.25f:.03f;
        return speed>=-maxSpeed && speed<=maxSpeed && tread>=-.01f && tread<=.01f;
    }
};
struct Site {
    uintptr_t world;
    uint32_t tick,w,h;
    View<uintptr_t> machines;
    View<float> limits;
    float step;
    int32_t ox,oz;
    bool open(uintptr_t worldAddress,const Layout& l){
        if(!pointer(worldAddress,8))return false;
        world=worldAddress;
        tick=fetch<uint32_t>(world+l.tick);
        w=fetch<uint32_t>(world+l.width);h=fetch<uint32_t>(world+l.height);
        step=fetch<float>(world+l.scale);ox=fetch<int32_t>(world+l.originX);oz=fetch<int32_t>(world+l.originZ);
        return w && h && w<=32768 && h<=32768 && step>=.10f && step<=2.f &&
            machines.open(world+l.machines,maxSlots) && limits.open(world+l.tools,w*h) &&
            limits.size==w*h && fetch<uint8_t>(world+l.dirty)<=1;
    }
    bool follows(const Site& last) const {
        return world==last.world && step==last.step && ox==last.ox && oz==last.oz && w==last.w && h==last.h && limits.first==last.limits.first &&
            tick>=last.tick && tick-last.tick<=1;
    }
};
// Entries live only for the duration of ONE original call. Restore in
// reverse order, including overlapping contacts, and respect tighter caps.
struct Overrides {
    struct Edit {float* dst;float before,after;};
    Edit items[maxLimits];
    // Borrow the verified, read-only pressure source only inside the merge.
    // Both the original wheel lists and the game's input allocation stay intact.
    Pair combined[maxRefs+maxLimits];
    Vec original;
    uintptr_t source;
    uint32_t count;
    void lower(uintptr_t address,float cap){
        float before=fetch<float>(address);
        if(before>cap && before<=3.4e38f && count<maxLimits){
            auto dst=(float*)address;
            items[count++]={dst,before,cap};
            *dst=cap;
        }
    }
    void undo(){
        if(source){
            uintptr_t dst=source;source=0;
            if(fetch<Vec>(dst).first==uintptr_t(combined))memcpy((void*)dst,&original,sizeof original);
        }
        while(count){
            Edit e=items[--count];
            if(*e.dst==e.after)*e.dst=e.before;
        }
    }
};
struct Cell {
    uintptr_t key; // compare only, never dereference between ticks
    uint32_t id,slot,age;
    float lowest,cap;
    bool held,loose;
    float base,clearance;
};
// Watch each terrain column separately. Two rises and returns through
// the same height band within 180 ticks indicate repeated refilling.
// Observations never become a new parking grade or a vehicle contact.
struct BankMotion {
    enum Phase : uint8_t {disabled,waiting,rising,falling,holding};
    Phase phase;
    uint32_t since,firstRise;
    float low,peak,priorLow,priorPeak,latest;
    static constexpr float swing=.039f; // two 20 mm layers with rounding tolerance
    void start(uint32_t tick,float top){
        phase=waiting;since=tick;low=peak=top;
    }
    bool observe(uint32_t tick,float top){
        latest=top;
        if(phase==holding){
            // A real cut or an incoming load well above the old peak
            // invalidates this band. Never keep a permanent ceiling.
            if(tick-since>=60 || top<low-.06f || top>peak+.10f)start(tick,top);
            return false;
        }
        if(phase==disabled)return false;
        if(phase==rising){
            if(top>peak)peak=top;
            if(peak-top<swing)return false;
            phase=falling;low=top;
        }
        if(top<low)low=top;
        if(top-low>=swing){
            if(phase==falling && tick-since<=180){
                priorLow=low;priorPeak=peak;firstRise=since;
            }else{
                priorLow=priorPeak=low;
            }
            since=tick;phase=rising;peak=top;
            return false;
        }
        if(phase==falling && priorPeak-priorLow>=swing && tick-firstRise<=180 &&
           fabsf(peak-priorPeak)<=.10f && low>=priorLow-.06f &&
           low<=priorLow+.025f && priorPeak-low>=swing){
            phase=holding;since=tick;
            return true;
        }
        return false;
    }
    float limit(uint32_t tick,float original) const {
        if(phase!=holding || tick-since>=60)return original;
        // Hold for half a second at 60 Hz, then reopen over the next half.
        // No direct write to surface heights or free grains.
        const uint32_t age=tick-since;
        const float fraction=age<30?0.f:float(1+age-30)/30.f;
        const float goal=low+(peak-low)*fraction;
        // If lateral flow bypasses the limit, do not ask the pressure
        // pass to push it down again. Leave any tighter stock limit alone.
        const float cap=(latest>goal?latest:goal)+allowance;
        return cap<original?cap:original;
    }
};
// The visible bank can be solid farther out yet still have a layer of
// sleeping grains above the sloped limit. Give the native solver room
// to settle that layer. Never convert a grain or set a terrain height.
struct BankRoom {
    uint32_t outward,inward;
    float original,ceiling,drop,innerRise;
    // Distance from the protected edge, in metres. Ease the initial
    // track-side slope into a shallower slope across the upper bank.
    static float taper(double d){
        double t=d<1.?d:1.;
        return float(t*(1.-.5*t));
    }
    static float initial(double d){
        return .08f+float(1.32*d)+.70f*taper(d);
    }
    bool enabled() const {return ceiling>original;}
    void setup(const Site& s,const Track& track,Point p,uint32_t id,float cap,double distance,bool dozer=false,
               double end=0.,double side=1.){
        // Nearest of eight grid directions pointing away from the machine.
        const double sign=(p.z-track.center.z)*track.ux-(p.x-track.center.x)*track.uz<0?-1.:1.;
        auto component=[](double v){return v>.38268343?1:v<-.38268343?-1:0;};
        // Follow the normal of the same rounded rim used for the cap.
        // At the back, sampling across the tracks would compare two
        // equally high columns instead of the foot and crest of the bank.
        const double norm=sqrt(end*end+side*side);
        if(!(norm>0))return;
        int dx=component((end*track.ux-sign*side*track.uz)/norm);
        int dz=component((end*track.uz+sign*side*track.ux)/norm);
        int x=int(id%s.w)+dx,z=int(id/s.w)+dz;
        if(uint32_t(x)>=s.w || uint32_t(z)>=s.h || (!dx && !dz))return;
        outward=uint32_t(z)*s.w+uint32_t(x);
        original=cap;
        double stride=s.step*(dx && dz?1.41421356:1.);
        drop=float(.40*stride);
        if(dozer){
            x=int(id%s.w)-dx;z=int(id/s.w)-dz;
            if(uint32_t(x)>=s.w || uint32_t(z)>=s.h)return;
            inward=uint32_t(z)*s.w+uint32_t(x);
            // Full ground outside alone does not justify an unsupported
            // near-vertical face. Limit extra settling by the lower side
            // and by distance from the tread. Never raise the inner cell.
            double t=distance-stride;t=t<0?0:t>1?1:t;
            innerRise=float((2.44-1.12*t)*stride);
            ceiling=original+.42f*taper(distance);
            return;
        }
        // Leave a rounded lip at the outside edge of the protected track.
        // Room grows by at most the old ramp's rise over half a metre.
        const float scale=distance<.25?float(.65+1.4*distance):1.f;
        ceiling=original+1.60f*scale;
    }
    float open(float cap,float top,float support,float inside=-1.e30f) const {
        if(top<original-.08f)return original; // bank excavated
        if(top<cap-.025f)return cap;
        float target=support-drop;
        if(innerRise>0 && target>inside+innerRise)target=inside+innerRise;
        if(target>ceiling)target=ceiling;
        if(target-cap<.020f)return cap;
        return target>cap+.10f?cap+.10f:target;
    }
};
struct SideCell {
    uint32_t slot,id;
    float cap;
    BankMotion motion;
    BankRoom room;
};
struct Frame {
    // A separate budget prevents tall piles from evicting wheel contacts.
    SideCell sides[maxSides];
    uint32_t sideCount;
    bool blend,damping,settling,bankChanged;
    uint32_t opened,aboveProfile,dozerEdges;
    uint32_t watching,pulses,limited,pulseId;
    float pulseLow,pulseHigh;
    Site site;
    uint32_t count,held,rollers,exits,paired;
    Stop stops[maxSlots];
    Cell cells[maxCells];
    uint16_t table[maxCells*2];
    void begin(const Site& now){
        site=now;count=held=rollers=sideCount=exits=paired=0;
        watching=pulses=limited=opened=aboveProfile=dozerEdges=0;bankChanged=false;
        memset(table,0,sizeof table);
    }
    Cell* find(uintptr_t key,uint32_t id,bool create=false){
        uint32_t i=(id*2654435761u) ^ uint32_t((key>>4)*2246822519u);
        i^=i>>16;
        for(unsigned n=0;n<64;n++,i++){
            auto& handle=table[i%(maxCells*2)];
            if(!handle){
                if(!create || count>=maxCells)return nullptr;
                auto& row=cells[count++];
                handle=uint16_t(count);
                row={key,id,0,0,1.e30f,0.f,false,false,0.f,0.f};
                return &row;
            }
            auto& row=cells[handle-1];
            if(row.key==key && row.id==id)return &row;
        }
        return nullptr;
    }
};
// Temporary soil conversion requests. These are separate from the simulation's
// live grains. Never write grain positions, their states, materials or IDs.
struct Request {
    uint32_t id,grain,material;
    float y;
    uint8_t flags[4];
};
static_assert(sizeof(Request)==20 && offsetof(Request,y)==12);
struct Loose {
    // One sparse height lookup per cell above the occupied tracks or the chassis.
    struct Region {uint32_t id;float minimum,current;bool sampled;};
    uint16_t table[maxCells*2];
    Region regions[maxCells];
    uint32_t size;
    uintptr_t world;
    uint32_t tick;
    bool visited;
    uint8_t defer[maxRefs];
    Region* find(uint32_t id,bool create){
        uint32_t p=id*2654435761u;
        p^=p>>16;
        for(unsigned n=0;n<64;++n,++p){
            auto& h=table[p%(maxCells*2)];
            if(!h){
                if(!create || size>=maxCells)return nullptr;
                h=uint16_t(++size);regions[h-1]={id,1.e30f,0.f,false};
            }
            auto& r=regions[h-1];
            if(r.id==id)return &r;
        }
        return nullptr;
    }
    void finish(){world=0;size=0;visited=false;}
    void begin(const Site& now){
        finish();memset(table,0,sizeof table);
        world=now.world;tick=now.tick;
    }
    void add(uint32_t id,float minimum){
        auto r=find(id,true);
        if(r && r->minimum>minimum){r->minimum=minimum;}
    }
};
struct Guard {
    Loose loose;
    Frame frames[2];
    unsigned current;
    Overrides changes;
    void reset(){loose.finish();frames[current].site.world=0;frames[current].held=0;}
    Frame& last(){return frames[current];}
    // Evaluated only for the first diagnostic after acquisition.
    static uint32_t rearEdges(const Frame& f){
        uint32_t count=0;
        for(uint32_t i=0;i<f.sideCount;i++){
            const auto& v=f.sides[i];
            const auto& stop=f.stops[v.slot];
            if(stop.rear && !stop.leaving &&
               stop.rear*stop.pose.longitudinal(cellCenter(f.site,v.id))>stop.pose.half+.50)++count;
        }
        return count;
    }
    void release(uintptr_t world,const Layout& l){
        if(world && last().site.world==world && last().held)*(uint8_t*)(world+l.dirty)=1;
        reset();
    }
    static bool sample(Surface get,uintptr_t ground,uint32_t id,float& top){
        auto p=get(ground,id);
        if(!p)return false;
        top=p[0]+p[4]+p[5]+p[6]+p[7];
        return height(top);
    }
    // Estimate each track from the segments between adjacent rollers.
    // A second elevated-only band can cross the chassis, but that band
    // has no ground cap and cannot stop terrain filling an actual gap.
    static double separation(Point p,Point a,Point b){
        double x=b.x-a.x,z=b.z-a.z,d=x*x+z*z;
        double t=d>0?((p.x-a.x)*x+(p.z-a.z)*z)/d:0;
        t=t<0?0:t>1?1:t;
        return horizontal(p,{a.x+t*x,0,a.z+t*z,0});
    }
    static float relief(double d2){
        // The load strip stays level. The outer 20 cm is a transition
        // allowing up to four 20 mm grains where the game has room.
        double t=(d2-.30*.30)/(.50*.50-.30*.30);
        if(t<=0)return 0;
        if(t>=1)return .08f;
        return float(.08*t*t*(3-2*t));
    }
    bool strip(Frame& f,uint32_t slot,Point a,Point b,bool body,
               const Layout& l,Surface get,uint32_t& accepted){
        const Site& site=f.site;
        const auto key=f.stops[slot].key;
        const double radius=body?.34:.62;
        double ax=a.x/site.step-site.ox,az=a.z/site.step-site.oz;
        double bx=b.x/site.step-site.ox,bz=b.z/site.step-site.oz;
        if(!(ax>=-64 && ax<site.w+64 && bx>=-64 && bx<site.w+64 &&
             az>=-64 && az<site.h+64 && bz>=-64 && bz<site.h+64))return true;
        int r=int(radius/site.step)+1;
        int x0=int(ax<bx?ax:bx)-r,x1=int(ax>bx?ax:bx)+r;
        int z0=int(az<bz?az:bz)-r,z1=int(az>bz?az:bz)+r;
        for(int z=z0;z<=z1;++z)for(int x=x0;x<=x1;++x){
            if(uint32_t(x)>=site.w || uint32_t(z)>=site.h)continue;
            Point center{(site.ox+.5+x)*site.step,0,(site.oz+.5+z)*site.step,0};
            double d2=separation(center,a,b);
            if(d2>radius*radius)continue;
            uint32_t id=uint32_t(z)*site.w+uint32_t(x);
            auto c=f.find(key,id);
            float top;
            if(c && c->loose)top=c->base;
            else if(!sample(get,site.world+l.ground,id,top))continue;
            if(!(a.y-top>=-.15 && a.y-top<=1.5 && b.y-top>=-.15 && b.y-top<=1.5))continue;
            if(!c)c=f.find(key,id,true);
            if(!c)return false;
            c->base=top;c->slot=slot;
            float minimum=body?.55f:.16f;
            if(!c->loose || c->clearance>minimum)c->clearance=minimum;
            c->loose=true;
            if(body || d2>.50*.50)continue;
            float extra=relief(d2);
            // Respect the tighter initial pressure at a loaded edge.
            if(c->lowest<top+extra)extra=c->lowest>top?c->lowest-top:0.f;
            float cap=top+allowance+extra;
            if(!c->held || c->cap>cap)c->cap=cap;
            if(!c->held){c->held=true;c->age=stableTicks;f.held++;accepted++;}
        }
        return true;
    }
    // Both profiles allow native settlement outside the support area.
    // The dozer has a wider, curved transition to avoid a vertical step.
    static constexpr double reach=1.70,dozerReach=3.05;
    // The same membership test used for the game's blade readings.
    // Never infer vehicle class from roller count, name or slot number.
    static bool isDozer(const Site& s,const Layout& l,uintptr_t machine){
        if(!l.dozers)return false;
        auto ptr=fetch<uintptr_t>(s.world+l.dozers);
        View<uintptr_t> group{};
        if(!pointer(ptr,8) || !group.open(ptr,maxSlots))return false;
        for(uint32_t i=0;i<group.size;i++)if(group.get(i)==machine)return true;
        return false;
    }
    static float rise(double distance){
        double run=distance-.50;
        return float(.08+3.20*run);
    }
    static Point cellCenter(const Site& s,uint32_t id){
        return {(s.ox+.5+id%s.w)*s.step,0,(s.oz+.5+id/s.w)*s.step,0};
    }
    bool envelope(Frame& f,uint32_t slot,const Layout& l,Surface surface,Frame* previous){
        auto& stop=f.stops[slot];
        const auto& shape=stop.pose;
        const auto& s=f.site;
        auto key=stop.key;
        double x=shape.center.x/s.step-s.ox,z=shape.center.z/s.step-s.oz;
        if(!(x>=-64 && x<s.w+64 && z>=-64 && z<s.h+64))return true;
        const double len=shape.length(),width=shape.width();
        const bool blend=f.blend && !stop.leaving;
        const double outer=stop.dozer?dozerReach:reach;
        double extent=shape.rail+(blend?outer:.50);
        double span=len;
        if(blend && stop.dozer)span=(stop.rear?shape.half+.50:len)+outer-.50;
        int rx=int((fabs(shape.ux)*span+fabs(shape.uz)*extent)/s.step)+2;
        int rz=int((fabs(shape.uz)*span+fabs(shape.ux)*extent)/s.step)+2;
        uint32_t start=f.sideCount,added=0;
        bool spare=true;
        for(int j=int(z)-rz;j<=int(z)+rz;j++)for(int i=int(x)-rx;i<=int(x)+rx;i++){
            if(uint32_t(i)>=s.w || uint32_t(j)>=s.h)continue;
            uint32_t id=uint32_t(j)*s.w+uint32_t(i);
            Point p=cellCenter(s,id);
            const double axis=shape.longitudinal(p),u=fabs(axis),v=shape.across(p);
            const bool wrap=stop.wrap(axis);
            if(u>stop.endLimit(axis)+(blend && wrap?outer-.50:0.) || v>extent)continue;
            const auto rim=stop.rim(axis,v);
            const double d=rim.d;
            bool bank=d>1.e-7;
            if(bank && (!blend || !spare || (!wrap && v<=width) || d>outer-.50))continue;
            auto old=previous?previous->find(key,id):nullptr;
            bool overlap=old && old->held && old->slot==slot;
            float base;
            if(overlap)base=old->base;
            else if(!sample(surface,s.world+l.ground,id,base))continue;
            if(!overlap && !(shape.center.y-base>=-.15 && shape.center.y-base<=1.5))continue;
            if(bank){
                if(f.sideCount==maxSides){spare=false;f.sideCount=start;continue;}
                auto& edge=f.sides[f.sideCount++];
                float profile=stop.dozer?BankRoom::initial(d):rise(d+.50);
                edge={slot,id,base+allowance+profile,{},{}};
                // Preserve the front and the standard tracked profile.
                if(f.settling && s.step<=.50f){
                    if(wrap)edge.room.setup(s,shape,p,id,edge.cap,d,true,rim.end,rim.side);
                    else if(u<=len-.50)edge.room.setup(s,shape,p,id,edge.cap,v-width,stop.dozer);
                }
                if(f.damping && (u<=shape.half+.48 || (wrap && rim.end!=0.)))
                    edge.motion.start(s.tick,base);
                continue;
            }
            auto c=f.find(key,id,true);
            if(!c)return false;
            double margin=v-shape.rail;
            float extra=margin>.30?relief(margin*margin):0.f;
            if(c->lowest<base+extra)extra=c->lowest>base?c->lowest-base:0.f;
            float cap=base+allowance+extra;
            if(overlap && old->cap<cap)cap=old->cap;
            c->cap=cap;c->base=base;c->slot=slot;c->held=true;c->age=stableTicks;
            // Preserve actual on-machine grains. Ground-level and exterior
            // requests stay with the game. During exit let grains settle
            // wherever the live, per-cell clearance allows.
            c->loose=!stop.leaving && u<=shape.half+.48;
            c->clearance=v<shape.rail-.50?.55f:.16f;
            ++added;
        }
        if(!added){f.sideCount=start;stop={};return true;}
        f.held+=added;
        if(!previous){f.rollers+=stop.wheels;f.paired++;}
        if(stop.leaving)f.exits++;
        stop.seeded=true;
        return true;
    }
    bool track(Frame& f,uint32_t slot,const View<Wheel>& poses,const Layout& l,Surface get){
        if(poses.size<10 || poses.size>64)return true;
        Stop& stop=f.stops[slot];
        if(Track::fit(poses,stop.pose)){
            stop.anchor=stop.pose;
            stop.dozer=f.settling && f.site.step<=.50f && isDozer(f.site,l,stop.key);
            if(stop.dozer)stop.rear=stop.pose.rearSign(poses);
            return envelope(f,slot,l,get,nullptr);
        }
        // Irregular track layouts keep individual roller protection only.
        uint32_t nearest[64]{},links=0;
        Point points[64];
        for(uint32_t i=0;i<poses.size;i++)points[i]=poses.get(i).p;
        for(uint32_t i=0;i<poses.size;i++){
            nearest[i]=i;
            double best=1.05*1.05;
            for(uint32_t j=0;j<poses.size;j++){
                auto p=points[i],q=points[j];
                double d=horizontal(p,q);
                if(d>.12*.12 && d<best && q.y-p.y<.55 && p.y-q.y<.55){
                    nearest[i]=j;best=d;
                }
            }
            if(nearest[i]!=i)links++;
        }
        if(links<8 || links*4<poses.size*3)return true;
        uint32_t accepted=0;
        for(uint32_t i=0;i<poses.size;i++){
            if(nearest[i]==i)continue;
            auto p=points[i],q=points[nearest[i]];
            double dx=q.x-p.x,dz=q.z-p.z,along=horizontal(p,q);
            uint32_t across=i;
            double best=3.8*3.8;
            for(uint32_t j=0;j<poses.size;j++){
                if(i==j || nearest[j]==j)continue;
                auto b=points[j];
                double d=horizontal(p,b);
                if(!(b.y-p.y<.55 && p.y-b.y<.55 && d>.12*.12))continue;
                double dot=dx*(b.x-p.x)+dz*(b.z-p.z);
                if(j>i && d<1.05*1.05 && dot*dot>.80*d*along){
                    if(!strip(f,slot,p,b,false,l,get,accepted))return false;
                }else if(d>1.45*1.45 && d<best && dot*dot<.06*d*along){
                    across=j;best=d;
                }
            }
            // Only elevated grains above a pair of opposite rollers. Ground
            // under the machine body always keeps the native clearance.
            if(across>i && accepted && !strip(f,slot,p,points[across],true,l,get,accepted))return false;
        }
        if(accepted){
            stop.seeded=true;f.rollers+=links;
        }
        return true;
    }
    static void observeBanks(Frame& f,const Frame& prev,const Layout& l,Surface get){
        if(!f.damping && !f.settling)return;
        const auto tick=f.site.tick;
        for(uint32_t i=0;i<f.sideCount;i++){
            auto& v=f.sides[i];
            if(f.stops[v.slot].dozer && !f.stops[v.slot].leaving)++f.dozerEdges;
            auto& b=v.motion;
            const bool monitor=b.phase!=BankMotion::disabled;
            if(!monitor && !v.room.enabled())continue;
            const float before=b.limit(prev.site.tick,v.cap);
            if(f.stops[v.slot].leaving){
                // Retain the last accepted profile while it clears. No
                // further adjustment once departure starts.
                b={};v.room={};
            }else{
                if(monitor)++f.watching;
                // Reuse the damping reads. Stagger outward samples over
                // five ticks and only read the neighbor near a full cell.
                const auto phase=(tick+v.id)%5;
                if(tick!=prev.site.tick && (phase==0 || (monitor && phase==2))){
                    float top;
                    if(!sample(get,f.site.world+l.ground,v.id,top)){
                        b={};v.room={};
                    }else{
                        if(monitor && b.observe(tick,top)){
                            if(!f.pulses){
                                f.pulseId=v.id;f.pulseLow=b.low;f.pulseHigh=b.peak;
                            }
                            ++f.pulses;
                        }
                        if(phase==0 && v.room.enabled() && b.phase!=BankMotion::holding){
                            float support,inside=0;
                            if(top<v.room.original-.08f)v.cap=v.room.original;
                            else if(top>=v.cap-.025f && v.cap<v.room.ceiling &&
                                    sample(get,f.site.world+l.ground,v.room.outward,support) &&
                                    (!v.room.innerRise || sample(get,f.site.world+l.ground,v.room.inward,inside))){
                                v.cap=v.room.open(v.cap,top,support,inside);
                            }
                            if(v.cap>v.room.original){
                                ++f.opened;
                                if(top>=v.room.original+.039f)++f.aboveProfile;
                            }
                        }
                    }
                }
            }
            const float after=b.limit(tick,v.cap);
            if(after!=before)f.bankChanged=true;
            if(after<v.cap)++f.limited;
        }
    }
    bool combine(const Frame& f,const Layout& l){
        const uintptr_t src=f.site.world+l.pressure;
        View<Pair> inputs{};
        if(!inputs.open(src,maxRefs))return false;
        Pair* out=changes.combined;
        if(inputs.size)memcpy(out,(const void*)inputs.first,inputs.size*sizeof(Pair));
        uint32_t n=inputs.size;
        for(uint32_t i=0;i<f.count;i++){
            const auto& c=f.cells[i];
            if(c.held)out[n++]={c.id,c.cap};
        }
        for(uint32_t i=0;i<f.sideCount;++i){
            auto& v=f.sides[i];out[n++]={v.id,v.motion.limit(f.site.tick,v.cap)};
        }
        Vec temp{uintptr_t(out),uintptr_t(out+n),uintptr_t(out+n)};
        changes.original=fetch<Vec>(src);
        changes.source=src;
        memcpy((void*)src,&temp,sizeof temp);
        return true;
    }
    bool prepare(uintptr_t world,const Layout& l,Surface surface,bool blend=false,bool damp=false,bool settle=false){
        Site now{};
        if(!now.open(world,l))return false;
        Frame& prev=last();
        damp=damp && blend;
        settle=settle && blend;
        bool continuous=now.follows(prev.site) && blend==prev.blend &&
            damp==prev.damping && settle==prev.settling;
        Frame& next=frames[1-current];
        next.begin(now);next.blend=blend;next.damping=damp;next.settling=settle;
        uint32_t n=0,kept=0;
        for(uint32_t slot=0;slot<now.machines.size;slot++){
            auto& stop=next.stops[slot];stop={};
            uintptr_t m=now.machines.get(slot);
            if(!m)continue;
            if(!pointer(m,8))return false;
            View<Vec> wheels{};
            if(!wheels.open(m+l.contacts,512))return false;
            if(!wheels.size)continue;
            View<Wheel> poses{};
            if(!poses.open(m+l.poses,512) || poses.size!=wheels.size)continue;
            const Stop* old=continuous && slot<prev.site.machines.size?&prev.stops[slot]:nullptr;
            bool same=old && old->matches(m,poses);
            bool still=Stop::still(m,l,same && old->age==stableTicks);
            if(old && old->pose.half && (old->leaving || !still || !same) && old->stepOK(m,poses)){
                Track live{};
                if(!Track::fit(poses,live) || fabs(live.half-old->pose.half)>.35 ||
                   fabs(live.rail-old->pose.rail)>.25 || !old->anchor.overlaps(live))continue;
                stop=*old;
                stop.first=poses.get(0).p;stop.last=poses.get(poses.size-1).p;
                if(live.ux*stop.pose.ux+live.uz*stop.pose.uz<0)stop.rear=-stop.rear;
                stop.pose=live;stop.leaving=true;stop.rebuilt=true;
                // Keep supporting the occupied part of the old stop even
                // with the treads spinning. Sample new ground only on entry.
                stop.quiet=Stop::still(m,l,false) && horizontal(live.center,old->pose.center)<.000025
                    ?old->quiet+(now.tick-prev.site.tick):0;
                if(stop.quiet>=stableTicks){
                    stop.leaving=false;stop.quiet=0;stop.anchor=live;
                }
                if(!envelope(next,slot,l,surface,&prev))return false;
                continue;
            }
            if(!still)continue;
            if(same){
                stop=*old;stop.rebuilt=false;
                if(stop.age<stableTicks)stop.age+=now.tick-prev.site.tick;
            }else{
                stop.key=m;stop.wheels=wheels.size;
                stop.first=poses.get(0).p;stop.last=poses.get(poses.size-1).p;
            }
            // Anchored tracks use the original profile for this stop. Native
            // pressure and tool limits are still applied by the game.
            if(stop.seeded)continue;
            for(uint32_t j=0;j<wheels.size;j++){
                View<Pair> samples{};
                if(!samples.open(wheels.at(j),maxRefs-n))return false;
                n+=samples.size;
                for(uint32_t i=0;i<samples.size;i++){
                    Pair p=samples.get(i);
                    if(p.id>=now.limits.size || !height(p.limit))continue;
                    auto cell=next.find(m,p.id,true);
                    if(!cell)return false;
                    if(p.limit<cell->lowest)cell->lowest=p.limit;
                    cell->slot=slot;
                }
            }
            if(stop.age==stableTicks && !track(next,slot,poses,l,surface))return false;
        }
        // Carry the original limit across missing contacts. Never use a
        // later surface height as the baseline while the same stop lasts.
        if(continuous && prev.sideCount){
            // Prioritize established piles. A newly parked machine can
            // fall back to the plain track limits if no space remains.
            uint32_t fresh=next.sideCount;
            if(fresh>maxSides-prev.sideCount)next.sideCount=0;
            for(uint32_t i=0;i<prev.sideCount;i++){
                auto& v=prev.sides[i];
                if(v.slot>=now.machines.size)continue;
                auto& stop=next.stops[v.slot];
                if(!stop.seeded || stop.key!=prev.stops[v.slot].key)continue;
                if(stop.rebuilt){
                    if(!stop.leaving)continue;
                    auto p=cellCenter(now,v.id);
                    double axis=stop.pose.longitudinal(p),vSide=stop.pose.across(p);
                    if(stop.wrap(axis)){
                        if(stop.rim(axis,vSide).d>dozerReach-.50)continue;
                    }else if(fabs(axis)>stop.pose.length() || vSide>stop.pose.rail+(stop.dozer?dozerReach:reach))continue;
                }
                next.sides[next.sideCount++]=v;
            }
        }
        if(continuous)for(uint32_t i=0;i<prev.count;i++){
            const auto& c=prev.cells[i];
            if((!c.held && !c.loose) || c.slot>=now.machines.size)continue;
            auto& stop=next.stops[c.slot];
            if(stop.rebuilt || stop.key!=c.key || stop.age<stableTicks || (!c.held && !prev.stops[c.slot].seeded))continue;
            auto dest=next.find(c.key,c.id,true);
            if(!dest)return false;
            if(c.held){if(!dest->held)next.held++;kept++;}
            *dest=c;
        }
        for(uint32_t i=0;i<next.count;i++){
            Cell& c=next.cells[i];
            if(c.held)continue;
            auto& stop=next.stops[c.slot];
            if(stop.age<stableTicks || stop.seeded)continue;
            auto old=continuous?prev.find(c.key,c.id):nullptr;
            if(old && old->slot==c.slot && !old->held && old->age){
                c.age=old->age-(now.tick-prev.site.tick);
                if(c.age)continue;
            }
            c.age=stableTicks;
            float top;
            if(!sample(surface,world+l.ground,c.id,top) || c.lowest-top>contactGap || c.lowest-top<-.12f)continue;
            c.cap=top+allowance;c.held=true;c.age=stableTicks;next.held++;
        }
        observeBanks(next,prev,l,surface);
        if(next.bankChanged || kept!=next.held ||
           (prev.site.world==world && (prev.held!=kept || prev.sideCount!=next.sideCount)))
            *(uint8_t*)(world+l.dirty)=1;
        if(next.held && fetch<uint8_t>(world+l.dirty) && !combine(next,l))return false;
        current=1-current;
        return true;
    }
    void deposit(uintptr_t world,const Layout& l,bool grainPass=false){
        loose.finish();
        auto& prev=last();
        if(!prev.held || world!=prev.site.world)return;
        Site now{};
        if(!now.open(world,l) || !now.follows(prev.site))return;
        if(grainPass)loose.begin(now);
        // Validate against the live machine list. Never follow a pointer
        // saved on a prior tick, even if a machine has just been sold.
        for(uint32_t slot=0;slot<prev.site.machines.size;slot++){
            valid[slot]=false;
            auto& stop=prev.stops[slot];
            if(slot>=now.machines.size || !stop.key || stop.age<stableTicks)continue;
            auto m=now.machines.get(slot);
            View<Wheel> poses{};
            valid[slot]=m==stop.key && pointer(m,8) && poses.open(m+l.poses,512) &&
                (stop.pose.half?stop.stepOK(m,poses):(Stop::still(m,l,true) && stop.matches(m,poses)));
        }
        for(uint32_t i=0;i<prev.sideCount;i++){
            auto& v=prev.sides[i];
            if(!valid[v.slot])continue;
            float cap=v.cap;
            if(v.motion.phase==BankMotion::holding && Stop::still(now.machines.get(v.slot),l,true))
                cap=v.motion.limit(prev.site.tick,cap);
            changes.lower(now.limits.at(v.id),cap);
        }
        for(uint32_t i=0;i<prev.count;i++){
            const auto& c=prev.cells[i];
            if(!valid[c.slot])continue;
            if(c.held)changes.lower(now.limits.at(c.id),c.cap);
            if(!grainPass || !c.loose)continue;
            loose.add(c.id,c.base+c.clearance);
        }
    }
    // Only the first settling stage that actually runs may inspect this
    // tick's list. The optional pass consumes requests and hands the rest
    // to the common pass. The game rebuilds the list on the next tick.
    uint32_t retain(uintptr_t world,const Layout& l,const Settlement& path,Surface surface){
        if(!world || loose.visited || world!=loose.world || !loose.size || !path.ready())return 0;
        loose.visited=true;
        if(fetch<uint32_t>(world+l.tick)!=loose.tick)return 0;
        View<Request> rows{};
        if(!rows.open(world+path.queue,maxRefs) || !rows.size)return 0;
        uint32_t n=0;
        for(uint32_t i=0;i<rows.size;++i){
            auto q=rows.get(i);
            if(q.id>=last().site.limits.size || !height(q.y))return 0;
            loose.defer[i]=0;
            auto r=loose.find(q.id,false);
            if(!r || q.y<r->minimum || n>=4096)continue;
            if(!r->sampled){
                if(!sample(surface,world+l.ground,q.id,r->current))return 0;
                r->sampled=true;
            }
            // Ground-level deposits still run. Only material distinctly
            // above the ground remains available to the grain colliders.
            if(q.y>=r->current+.14f){loose.defer[i]=1;++n;}
        }
        if(!n)return 0;
        // Stable compaction of this tick's scratch queue. No allocator or
        // ownership change. Only accepted requests can retire a live grain.
        uint32_t out=0;
        for(uint32_t i=0;i<rows.size;++i)if(!loose.defer[i]){
            if(out!=i)memcpy((void*)rows.at(out),(const void*)rows.at(i),sizeof(Request));
            ++out;
        }
        const auto end=rows.at(out);
        memcpy((void*)(world+path.queue+offsetof(Vec,end)),&end,sizeof end);
        return n;
    }
    bool valid[maxSlots];
};
}
