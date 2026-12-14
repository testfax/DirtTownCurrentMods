#pragma once
#include <stdint.h>

namespace bucket {
// Function addresses, hook sites and tables are image-relative. Field offsets
// are relative to their owning objects. Zero means unresolved.
// Only the startup resolver populates this record. No scanning in callbacks.
struct Profile {
    uint32_t wheelLoader,toolInterface,kind,attachment,orientation,couplerPose,payloadKg;
    uint32_t armAngle,tiltAngle,armVelocity,hold,floatMode,specification,hydraulics;
    uint32_t couplingSteps,hingeJoint,sphericalJoint,hingeTarget,sphericalTarget;
    uint32_t lowLimit,highLimit,tiltRate,playerMode,frontBody,rearBody,activateBody;
    bool couplingOnRam;
    uint32_t mallocIAT,freeIAT;
    uint32_t coarseCall,readCoarse,loaderDrawCall,drawParts,meshReadCall,readFile;
    uint32_t hydraulicCall,hydraulicUpdate;
    uint32_t initSite,getRegistry,menuSite,contextSite,getBindings,defaultSite,parseSlot;
    uint32_t inputSite,collectInputs,f1Site,f1Filter,parseSource,getSlot,keyMask,padMask,readSource;
    bool instruments,autoLevel,controls,loaderReader;
};
inline Profile layout{};
}
