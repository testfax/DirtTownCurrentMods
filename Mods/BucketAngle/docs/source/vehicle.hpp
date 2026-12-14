#pragma once
#include "panel.hpp"
#include <string.h>

namespace bucket {
namespace dt020 {
constexpr uintptr_t wheelLoader = 0x1dc3410;
constexpr uintptr_t toolInterface = 0x1dc1378;
constexpr uintptr_t attachment = 0x1008;
constexpr uintptr_t kind = 0x44;
constexpr uintptr_t couplerPose = 0x10c0;
constexpr uint32_t hydraulicCall=0x331703, hydraulicUpdate=0x32ff40;
constexpr uint32_t activateBody=0x3f5290;
constexpr uintptr_t frontBody=0x10e0,rearBody=0x10e4;
constexpr uintptr_t orientation = 0x1260;
// Native loader telemetry reads this float as load_kg. The game adds the
// attachment's own mass separately when calculating hydraulic inertia.
constexpr uintptr_t payloadKg = 0x1280;
constexpr uintptr_t armVelocity = 0x1284;
constexpr uintptr_t playerMode = 0x15b60;
constexpr uint32_t meshReadCall = 0x86fe2a, readFile = 0x12c0cc0;
constexpr uint32_t loaderDrawCall = 0x328bd4, drawParts = 0x327bb0;
constexpr uint32_t coarseCall = 0xeab436, readCoarse = 0x86f1e0;
constexpr uint32_t allocate = 0x18e13e8, release = 0x18e13e0;
}
template<typename T> inline T read(uintptr_t p) {
    T result;
    memcpy(&result,(const void*)p,sizeof result);
    return result;
}
struct Reading { float degrees; Tool tool; };
inline bool wheel(uintptr_t game,uintptr_t m){
    return m && read<uintptr_t>(m)==game+dt020::wheelLoader;
}
inline bool sample(uintptr_t game,uintptr_t m,Reading& out) {
    if(!wheel(game,m))return false;
    uintptr_t tool=read<uintptr_t>(m+dt020::attachment);
    if(!tool){
        out.tool=Tool::Mount;
        return pitch(read<Quat>(m+dt020::couplerPose),out.degrees);
    }
    out.tool=Tool::Other;
    if(read<uintptr_t>(tool)==game+dt020::toolInterface){
        switch(read<unsigned char>(tool+dt020::kind)){
            case 0:case 3:out.tool=Tool::Bucket;break;
            case 1:out.tool=Tool::Plow;break;
            case 4:out.tool=Tool::Forks;break;
            case 5:out.tool=Tool::Jib;break;
        }
    }
    return pitch(read<Quat>(m+dt020::orientation),out.degrees);
}

// Normalized hydraulic inputs. Native code already accounts for boom velocity,
// so the controller corrects only the remaining pitch error relative to gravity.
// The hydraulic target increases in the opposite direction to the angle reading.
inline float levelInput(float lift,float manual,float degrees,float rate,float dt,
                        float actual,float target,bool returning=false) {
    if(!((returning || fabsf(lift)>.01f) && fabsf(lift)<=1.001f && manual==0.f &&
         dt>0 && dt<=.1f && rate>.001f && rate<100.f &&
         fabsf(degrees)<=90.01f && fabsf(actual)<6.3f && fabsf(target)<6.3f))
        return manual;
    float remaining=degrees*rad-(target-actual);
    if(fabsf(remaining)<(returning?.012f:.06f)*rad)return manual;
    // Reject overshoot from a loaded or delayed actuator. Do not integrate error.
    float speed=clamp(remaining*fminf(9.f,.65f/dt),-45.f*rad,45.f*rad);
    return clamp(speed/rate,-1.f,1.f);
}

// One activation belongs to exactly the tool that was attached at the key
// press. The initial approach is independent of boom position and motion.
// End it on manual input, tool changes or a stalled/blocked actuator.
struct ReturnToZero {
    uintptr_t tool;
    float seconds;
    float best=91.f;
    bool step(uintptr_t current,float manual,float dt){
        if(!tool || current!=tool || manual!=0.f || !(dt>0 && dt<=.1f) ||
           (seconds+=dt)>4.f)tool=0;
        return tool!=0;
    }
    void progress(float error){
        // At low hydraulic power the full stroke can take several seconds.
        // Apply the time limit only while the tool is failing to approach zero.
        if(error<best-.25f){best=error;seconds=0;}
    }
    void stop(){tool=0;}
};

inline float correction(uintptr_t game,uintptr_t m,float lift,float tilt,float power,float dt,
                        ReturnToZero* initial=nullptr){
    if(!wheel(game,m))return tilt;
    uintptr_t tool=read<uintptr_t>(m+dt020::attachment);
    bool returning=initial && initial->step(tool,tilt,dt);
    if(!tool || tilt!=0.f || !(power>0.f) ||
       read<uint8_t>(m+0x5bc) || read<uint8_t>(m+0xcb8)){
        if(initial)initial->stop();
        return tilt;
    }
    if(!returning){
        // During normal following, a command against an arm stop is not motion.
        float speed=fabsf(read<float>(m+dt020::armVelocity));
        if(!(fabsf(lift)>.01f && speed>.00025f && speed<100.f))return tilt;
    }
    auto spec=read<uintptr_t>(m+0x10d0), ram=read<uintptr_t>(m+0x1440);
    if(!spec || !ram){if(initial)initial->stop();return tilt;}
    bool spherical=read<uintptr_t>(ram+0x20)!=0;
    if(!spherical && (!read<uintptr_t>(ram+0x10)||read<int>(ram+0x30)>0)){
        if(initial)initial->stop();
        return tilt;
    }
    if(!returning){
        float arm=read<float>(m+0x1274);
        float lo=read<float>(spec+0x854)*rad,hi=read<float>(spec+0x858)*rad;
        if(!(hi>lo && (lift>0?arm<hi-.0002f:arm>lo+.0002f)))return tilt;
    }
    float degrees=0;
    if(!pitch(read<Quat>(m+dt020::orientation),degrees)){
        if(initial)initial->stop();
        return tilt;
    }
    float rate=read<float>(spec+0x874)*power;
    float actual=read<float>(m+0x1278),target=read<float>(ram+(spherical?0x64:0x8c));
    if(returning)initial->progress(fabsf(degrees));
    // Wait for the real attachment and the hydraulic target to agree. A
    // brief pass through zero with more movement scheduled is not settled.
    if(returning && fabsf(degrees)<.04f && fabsf(target-actual)<.04f*rad &&
       fabsf(degrees*rad-(target-actual))<.02f*rad){
        initial->stop();
        return tilt;
    }
    return levelInput(lift,tilt,degrees,rate,dt,actual,target,returning);
}

}
