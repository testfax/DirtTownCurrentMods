#pragma once
#include "panel.hpp"
#include "profile.hpp"
#include <string.h>

namespace bucket {
template<typename T> inline T read(uintptr_t p) {
    T result;
    memcpy(&result,(const void*)p,sizeof result);
    return result;
}
struct Reading { float degrees; Tool tool; };
inline bool wheel(uintptr_t game,uintptr_t m){
    return layout.wheelLoader && m && read<uintptr_t>(m)==game+layout.wheelLoader;
}
inline bool sample(uintptr_t game,uintptr_t m,Reading& out) {
    if(!wheel(game,m))return false;
    uintptr_t tool=read<uintptr_t>(m+layout.attachment);
    if(!tool){
        out.tool=Tool::Mount;
        return pitch(read<Quat>(m+layout.couplerPose),out.degrees);
    }
    out.tool=Tool::Other;
    if(layout.toolInterface && read<uintptr_t>(tool)==game+layout.toolInterface){
        switch(read<unsigned char>(tool+layout.kind)){
            case 0:case 3:out.tool=Tool::Bucket;break;
            case 1:out.tool=Tool::Plow;break;
            case 4:out.tool=Tool::Forks;break;
            case 5:out.tool=Tool::Jib;break;
        }
    }
    return pitch(read<Quat>(m+layout.orientation),out.degrees);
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
    uintptr_t tool=read<uintptr_t>(m+layout.attachment);
    bool returning=initial && initial->step(tool,tilt,dt);
    if(!tool || tilt!=0.f || !(power>0.f) ||
       read<uint8_t>(m+layout.hold) || read<uint8_t>(m+layout.floatMode)){
        if(initial)initial->stop();
        return tilt;
    }
    if(!returning){
        // During normal following, a command against an arm stop is not motion.
        float speed=fabsf(read<float>(m+layout.armVelocity));
        if(!(fabsf(lift)>.01f && speed>.00025f && speed<100.f))return tilt;
    }
    auto spec=read<uintptr_t>(m+layout.specification), ram=read<uintptr_t>(m+layout.hydraulics);
    if(!spec || !ram){if(initial)initial->stop();return tilt;}
    bool spherical=read<uintptr_t>(ram+layout.sphericalJoint)!=0;
    auto couplingBase=layout.couplingOnRam?ram:m;
    if(!spherical && (!read<uintptr_t>(ram+layout.hingeJoint) ||
                      read<int>(couplingBase+layout.couplingSteps)>0)){
        if(initial)initial->stop();
        return tilt;
    }
    if(!returning){
        float arm=read<float>(m+layout.armAngle);
        float lo=read<float>(spec+layout.lowLimit)*rad,hi=read<float>(spec+layout.highLimit)*rad;
        if(!(hi>lo && (lift>0?arm<hi-.0002f:arm>lo+.0002f)))return tilt;
    }
    float degrees=0;
    if(!pitch(read<Quat>(m+layout.orientation),degrees)){
        if(initial)initial->stop();
        return tilt;
    }
    float rate=read<float>(spec+layout.tiltRate)*power;
    float actual=read<float>(m+layout.tiltAngle),target=read<float>(ram+(spherical?layout.sphericalTarget:layout.hingeTarget));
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
