#pragma once
// Offline checks only. Nothing here is linked into BucketAngle.dll.
#include "discovery.hpp"
#include "soil_tests.hpp"
#include <assert.h>
#include <stdio.h>
#include <chrono>
#include <vector>

namespace checks {
using namespace bucket;
using namespace bucket::discovery;
inline void patterns(){
    uint8_t data[4096]={};
    Image im{};
    assert(!im.init(data,0,1) && !im.init(data,sizeof data,1));
    im.bytes=data;im.size=sizeof data;im.text={8,40};
    uint8_t code[]={1,2,3,4,5,6,7,8};
    memcpy(data+32,code,8);
    assert(im.find(im.text,"01020304|....0708")==36);
    assert(!im.find(im.text,"010203040506070809"));
    assert(!im.find({8,39},"0102030405060708"));
    assert(!im.find(im.text,"01zz") && !im.find(im.text,"01a"));
    memcpy(data+8,code,8);
    data[12]=50;
    assert(!im.find(im.text,"01020304|....0708"));
    assert(im.find(im.text,"0102030405060708")==32);
    assert(im.u32(4094)==0 && !im.target(38));
    puts("PASS. Wildcards, ambiguous signatures and scan boundaries.");
}
// Test data used only when running without an executable.
inline Profile fixture(){
    Profile p{};
    p.wheelLoader=0x100;p.toolInterface=0x200;p.kind=0x44;
    p.attachment=0x1040;p.orientation=0x1340;p.couplerPose=0x11a0;p.payloadKg=0x1048;
    p.specification=0x11b0;p.hydraulics=0x1520;p.armVelocity=0x1360;
    p.tiltAngle=0x1358;p.armAngle=0x1354;p.floatMode=0xccc;p.hold=0x5bc;
    p.hingeJoint=0x10;p.sphericalJoint=0x18;p.couplingSteps=0x10d8;
    p.sphericalTarget=0x4c;p.hingeTarget=0x74;
    p.lowLimit=0x854;p.highLimit=0x858;p.tiltRate=0x874;
    return p;
}
inline bool probe(const char* path){
    // build.py maps the sections at their virtual addresses in a private
    // temporary file. Never launch the game or change its files.
    FILE* file=fopen(path,"rb");
    if(!file)return false;
    fseek(file,0,SEEK_END);
    auto length=ftell(file);
    if(length<4096 || length>0x40000000){fclose(file);return false;}
    std::vector<uint8_t> data(static_cast<size_t>(length));
    rewind(file);
    auto count=fread(data.data(),1,data.size(),file);
    fclose(file);
    if(count!=data.size())return false;
    uint32_t pe=0;
    memcpy(&pe,data.data()+60,4);
    if(pe>data.size()-264)return false;
    uint64_t base=0;
    memcpy(&base,data.data()+pe+48,8);
    Image im{};
    auto t=std::chrono::steady_clock::now();
    if(!im.init(data.data(),data.size(),base))return false;
    Profile p=discover(im);
    double ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-t).count();
    printf("Discovery %.2f ms. Cab=%d payload=%d labels=%d hydraulics=%d controls=%d F1=%d.\n",
           ms,p.instruments,p.payloadKg!=0,p.toolInterface!=0,p.autoLevel,p.controls,p.f1Site!=0);
    if(!p.instruments || !p.payloadKg || !p.toolInterface || !p.autoLevel || !p.controls || !p.f1Site)
        return false;
    terrain::probe(im,data);
    const uint32_t sites[]={p.coarseCall,p.loaderDrawCall,p.meshReadCall,p.hydraulicCall,
        p.inputSite,p.menuSite,p.contextSite,p.defaultSite,p.initSite,p.f1Site};
    const uint32_t targets[]={p.readCoarse,p.drawParts,p.readFile,p.hydraulicUpdate,
        p.collectInputs,p.getBindings,p.getBindings,p.parseSlot,p.getRegistry,p.f1Filter};
    for(size_t i=0;i<10;i++){
        assert(sites[i] && im.target(sites[i])==targets[i]);
        for(size_t j=0;j<i;j++)assert(sites[j]!=sites[i]);
        printf("%08x -> %08x\n",sites[i],targets[i]);
    }
    // Model Mod Loader 4's file override on the private image. The address
    // stands in for an executable function owned by the loader's DLL.
    const uint8_t entry[19]={0xff,0x25,0,0,0,0,0x10,0x55,0x01,0x80,0x01,0,0,0,0x90,0x90,0x90,0x90,0x90};
    auto isLoader=[](uintptr_t dest){return dest==0x180015510ULL;};
    uint8_t stock[sizeof entry];
    assert(!p.loaderReader && im.function(p.readFile).contains(p.readFile,sizeof entry+1));
    memcpy(stock,data.data()+p.readFile,sizeof stock);
    memcpy(data.data()+p.readFile,entry,sizeof entry);
    auto redirected=discover(im,isLoader);
    assert(redirected.instruments && redirected.loaderReader && redirected.readFile==p.readFile &&
           redirected.meshReadCall==p.meshReadCall && redirected.drawParts==p.drawParts &&
           redirected.readCoarse==p.readCoarse && redirected.payloadKg==p.payloadKg &&
           redirected.autoLevel && redirected.controls && redirected.f1Site==p.f1Site);
    assert(!discover(im).instruments);
    for(uint32_t where:{p.readFile+6,p.readFile+14,p.readFile+19,p.meshReadCall+1}){
        data.at(where)^=1;
        auto rejected=discover(im,isLoader);
        assert(!rejected.instruments && !rejected.loaderReader && rejected.autoLevel && rejected.controls);
        data[where]^=1;
    }
    assert(!memcmp(data.data()+p.readFile,entry,sizeof entry));
    memcpy(data.data()+p.readFile,stock,sizeof stock);
    puts("PASS. Mod Loader 4 file overrides, Cab=1. Foreign and malformed readers rejected.");
    // Reject missing or redirected calls without taking unrelated features down.
    auto changed=[&](uint32_t where){
        auto saved=data.at(where);
        data[where]^=1;
        auto r=discover(im);
        data[where]=saved;
        return r;
    };
    auto dirt=soil::locate(im);
    auto isolated=changed(dirt.mergeSite);
    assert(isolated.instruments && isolated.autoLevel && isolated.controls);
    auto noDraw=changed(p.loaderDrawCall+1);
    assert(!noDraw.instruments && noDraw.autoLevel);
    auto noLevel=changed(p.hydraulicCall);
    assert(!noLevel.autoLevel && noLevel.instruments);
    auto noKeys=changed(p.inputSite);
    assert(!noKeys.controls && noKeys.autoLevel && noKeys.instruments);
    auto noPanel=changed(p.f1Site+1);
    assert(!noPanel.f1Site && noPanel.controls && noPanel.autoLevel);
    // Change a single displacement, then change both to simulate a moved field.
    auto f=im.function(p.hydraulicUpdate);
    uint32_t a=im.find(f,"488b01ff50..c5fa5883|........");
    assert(a && im.u32(a)==p.payloadKg);
    uint32_t b=im.find({a+4,f.end},"c5fa5883|........");
    assert(b && im.u32(b)==p.payloadKg);
    auto noMass=changed(a);
    assert(!noMass.payloadKg && noMass.instruments && noMass.autoLevel);
    uint32_t moved=0x2200;
    memcpy(data.data()+a,&moved,4);memcpy(data.data()+b,&moved,4);
    auto shifted=discover(im);
    assert(shifted.payloadKg==moved && shifted.instruments);
    memcpy(data.data()+a,&p.payloadKg,4);memcpy(data.data()+b,&p.payloadKg,4);
    // Duplicate the angle copy signature in a second function. The resolver
    // must reject the ambiguity even if the first match looks correct.
    auto pos=im.find(im.text,"c5fe7f83........c5fa6f83........c5fa7f83........");
    uint8_t saved[24]{};
    assert(pos && im.function(p.collectInputs).contains(p.collectInputs,sizeof saved));
    memcpy(saved,data.data()+p.collectInputs,sizeof saved);
    memcpy(data.data()+p.collectInputs,data.data()+pos,sizeof saved);
    auto duplicate=discover(im);
    assert(!duplicate.wheelLoader && !duplicate.instruments && !duplicate.autoLevel);
    memcpy(data.data()+p.collectInputs,saved,sizeof saved);
    auto mismatch=changed(pos+20);
    assert(!mismatch.instruments && !mismatch.autoLevel);
    auto missing=changed(p.wheelLoader+32);
    assert(!missing.instruments && !missing.autoLevel);
    layout=p;
    puts("PASS. Ten calls, moved payload, missing and conflicting data, independent feature shutdown.");
    return true;
}
}
