#pragma once
#include "vehicle.hpp"

namespace bucket {
// On-disk DIGM records. The file returned to the model reader is private to
// this load. Original part, vertex and material indices remain unchanged.
struct Header { uint32_t magic,version,parts,ranges,vertices,indices; };
struct Part { char name[32]; int32_t parent; Vec pivot; Quat rotation; };
static_assert(sizeof(Header)==24 && sizeof(Part)==64);
constexpr char podName[]="ba_roof_dial_v2";
inline bool named(const Part& p,const char* s){
    return strncmp(p.name,s,sizeof(p.name))==0;
}
struct Asset {
    Header h;
    const Part* parts;
    const Range* ranges;
    const Vertex* vertices;
    const uint32_t* indices;
    const uint8_t* tail;
    size_t tailSize,paintSize;
    bool parse(const uint8_t* data,size_t bytes){
        if(!data || bytes<sizeof h || bytes>512u*1024*1024)return false;
        memcpy(&h,data,sizeof h);
        if(h.magic!=0x4d474944 || h.version<2 || h.version>4 ||
            h.parts<4 || h.parts>=4096 || !h.ranges || h.ranges>=65535-Count ||
            !h.vertices || h.vertices>16000000 || !h.indices || h.indices>64000000)return false;
        size_t used=sizeof h+h.parts*sizeof(Part)+h.ranges*sizeof(Range)+
                    h.vertices*sizeof(Vertex)+h.indices*sizeof(uint32_t);
        if(bytes<used)return false;
        parts=(const Part*)(data+sizeof h);
        ranges=(const Range*)(parts+h.parts);
        vertices=(const Vertex*)(ranges+h.ranges);
        indices=(const uint32_t*)(vertices+h.vertices);
        tail=data+used;tailSize=bytes-used;paintSize=0;
        if(h.version==4){
            if(tailSize<4)return false;
            uint32_t groups=0;memcpy(&groups,tail,4);
            if(groups>255)return false;
            paintSize=4+groups*32+h.ranges*4;
            if(paintSize>tailSize)return false;
        }
        return true;
    }
    int find(const char* name)const{
        for(unsigned i=0;i<h.parts;i++)if(named(parts[i],name))return (int)i;
        return -1;
    }
};
inline Vec rotate(Quat q,Vec p){
    Vec u={q.x,q.y,q.z};
    return p+u.cross(u.cross(p)+p*q.w)*2.f;
}
struct Frame {
    Vec x,y,z,t;
    Vec dir(Vec p)const{return x*p.x+y*p.y+z*p.z;}
    Vec point(Vec p)const{return t+dir(p);}
};
// Return the pose of a rigid mesh relative to the rear body. Its own pivot
// is handled by the game when it places the articulated vehicle in the world.
inline bool relative(const Asset& a,int part,int rear,Frame& frame){
    frame={{1,0,0},{0,1,0},{0,0,1},{0,0,0}};
    for(int n=0;part!=rear;n++){
        if(n>=32 || unsigned(part)>=a.h.parts)return false;
        const auto& p=a.parts[part];
        Quat q=p.rotation;
        float norm=q.x*q.x+q.y*q.y+q.z*q.z+q.w*q.w;
        if(!(norm>.98f && norm<1.02f) || !p.pivot.valid())return false;
        frame={rotate(q,frame.x),rotate(q,frame.y),rotate(q,frame.z),rotate(q,frame.t)+p.pivot};
        part=p.parent;
    }
    return true;
}
inline bool safeRange(const Header& h,Range r){
    return r.part<h.parts && r.first<=h.indices && r.count<=h.indices-r.first &&
           !(r.count%3) && (r.count?r.base<h.vertices:r.base<=h.vertices);
}
inline bool vertexAt(const Asset& a,Range r,const Frame& f,uint32_t j,Vec& out){
    unsigned i=a.indices[r.first+j];
    if(i>=a.h.vertices-r.base)return false;
    out=f.point(a.vertices[r.base+i].pos);
    return out.valid();
}
struct Fit { int rear; Vec roof; float forward; bool metal; };
// Cast vertical rays at the front of the cab. Prefer the actual metal
// underside over the top of the closed cab volume used for weather.
inline bool fit(const Asset& a,Fit& fit){
    int rear=a.find("rear"),seat=a.find("cab_seat"),wheel=a.find("cab_wheel");
    if(rear<0 || seat<0 || wheel<0 || a.find("front")<0 || a.find(podName)>=0 ||
       (a.find("cab_lever_lift")<0 && a.find("arm")<0 && a.find("coupler")<0))return false;
    Frame sf,wf;
    Vec s=relative(a,seat,rear,sf)?sf.t:a.parts[seat].pivot;
    Vec w=relative(a,wheel,rear,wf)?wf.t:a.parts[wheel].pivot;
    if(!s.valid() || !w.valid())return false;
    float dz=w.z-s.z;
    if(fabsf(dz)<.1f){
        int front=a.find("wheel_fl"),back=a.find("wheel_rl");
        if(front>=0 && back>=0)dz=a.parts[front].pivot.z-a.parts[back].pivot.z;
    }
    float dir=dz<0?-1.f:1.f;
    float front=-100.f,ceiling=-100.f,minX=100.f,maxX=-100.f;
    for(unsigned i=0;i<a.h.ranges;i++){
        Range r=a.ranges[i];
        if(!safeRange(a.h,r))return false;
        Frame f;
        if(r.material!=5 || !relative(a,(int)r.part,rear,f))continue;
        for(unsigned k=0;k<r.count;k++){
            Vec p;if(!vertexAt(a,r,f,k,p))return false;
            front=fmaxf(front,(p.z-s.z)*dir);
            ceiling=fmaxf(ceiling,p.y);
            minX=fminf(minX,p.x);maxX=fmaxf(maxX,p.x);
        }
    }
    float x=fabsf(s.x-w.x)<.4f?w.x:s.x;
    bool glass=front>.42f && front<2.45f && ceiling>s.y+.48f &&
               ceiling<s.y+3.f && minX<x-.12f && maxX>x+.12f;
    // Positive model X is left when driving forward along positive Z.
    // Stay inside the roof, clear of the central sightline and wiper.
    float available=dir>0?x-minX:maxX-x;
    float offset=glass?fminf(.405f,available-.077f):.405f;
    x-=dir*offset;
    float reach=glass?front-.18f:clamp(fabsf(w.z-s.z)+.12f,.54f,1.2f);
    float low=glass?ceiling-.14f:fmaxf(s.y+.61f,w.y+.38f);
    float high=glass?ceiling+.24f:s.y+2.6f;
    constexpr unsigned probes=5;
    float distance[probes]={reach,reach-.09f,reach-.18f,reach+.07f,reach-.26f};
    float hit[probes]={100,100,100,100,100};
    for(unsigned i=0;i<a.h.ranges;i++){
        Range r=a.ranges[i];Frame f;
        if(r.material==5 || !relative(a,(int)r.part,rear,f))continue;
        const char* name=a.parts[r.part].name;
        if(int(r.part)!=rear && strncmp(name,"cab",3) && strncmp(name,"roof",4) &&
           strncmp(name,"canopy",6) && strncmp(name,"frame",5))continue;
        for(unsigned j=0;j<r.count;j+=3){
            Vec p,q,b;
            if(!vertexAt(a,r,f,j,p)||!vertexAt(a,r,f,j+1,q)||!vertexAt(a,r,f,j+2,b))return false;
            if((p.y<low && q.y<low && b.y<low)||(p.x<x && q.x<x && b.x<x)||
               (p.x>x && q.x>x && b.x>x))continue;
            Vec u=q-p,v=b-p,n=u.cross(v);
            float det=u.x*v.z-u.z*v.x;
            if(fabsf(det)<1.e-8f || det*det<.55f*n.dot(n))continue;
            for(unsigned l=0;l<probes;l++){
                if(distance[l]<.28f)continue;
                float dx=x-p.x,dz2=s.z+distance[l]*dir-p.z;
                float k=(dx*v.z-dz2*v.x)/det,t=(dz2*u.x-dx*u.z)/det;
                if(k<-.0001f||t<-.0001f||k+t>1.0001f)continue;
                float y=p.y+u.y*k+v.y*t;
                if(y>=low && y<=high && y<hit[l])hit[l]=y;
            }
        }
    }
    for(unsigned l=0;l<probes;l++)if(hit[l]<99){
        fit={rear,{x,hit[l],s.z+distance[l]*dir},dir,true};return true;
    }
    if(!glass)return false;
    fit={rear,{x,ceiling,s.z+reach*dir},dir,false};
    return true;
}
inline size_t addedBytes(const Asset& a,const Dial& d){
    return sizeof(Part)+Count*sizeof(Range)+d.nv*sizeof(Vertex)+d.ni*4+
           (a.h.version==4?Count*4:0);
}
inline void append(uint8_t*& cursor,const void* source,size_t bytes){
    if(bytes)memcpy(cursor,source,bytes);
    cursor+=bytes;
}
inline void assemble(const Asset& a,const Dial& d,const Fit& at,uint8_t* p){
    Header h=a.h;h.parts++;h.ranges+=Count;h.vertices+=d.nv;h.indices+=d.ni;
    append(p,&h,sizeof h);
    append(p,a.parts,a.h.parts*sizeof(Part));
    Part child={};
    memcpy(child.name,podName,sizeof podName);
    child.parent=at.rear;
    child.pivot=at.roof-Vec{0,drop,0};
    // Face the driver from the upper right. Yaw first in the cab frame,
    // then tilt the dial down 12 degrees about its own horizontal axis.
    constexpr float halfSin=.104528463f,halfCos=.994521895f;
    constexpr float yawS=.190809f,yawC=.98162718f; // half of 22 degrees
    float sy=at.forward>0?-yawS:yawC,cy=at.forward>0?yawC:yawS;
    child.rotation={-cy*halfSin,sy*halfCos,sy*halfSin,cy*halfCos};
    append(p,&child,sizeof child);
    append(p,a.ranges,a.h.ranges*sizeof(Range));
    for(Range r:d.ranges){
        r.part=a.h.parts;r.first+=a.h.indices;r.base=a.h.vertices;
        append(p,&r,sizeof r);
    }
    append(p,a.vertices,a.h.vertices*sizeof(Vertex));
    append(p,d.v,d.nv*sizeof(Vertex));
    append(p,a.indices,a.h.indices*4);
    append(p,d.idx,d.ni*4);
    append(p,a.tail,a.paintSize);
    if(a.h.version==4){memset(p,255,4*Count);p+=4*Count;}
    append(p,a.tail+a.paintSize,a.tailSize-a.paintSize);
}
}
