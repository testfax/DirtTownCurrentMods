#pragma once
#include <stddef.h>
#include <stdint.h>
#include <string.h>

// A read-only view of a mapped Dirt Town PE32+ executable. All searches are
// limited to the relevant section or x64 runtime-function entry. Read unaligned
// fields via memcpy. No dependencies on Windows in the offline test path.
namespace bucket::discovery {
struct Span {
    uint32_t begin=0,end=0;
    bool contains(uint32_t at,uint32_t n=1) const {
        return at>=begin && at<end && n<=end-at;
    }
    explicit operator bool() const { return begin<end; }
};
struct Unique {
    uint32_t first=0;
    bool repeated=false;
    void add(uint32_t r){if(first)repeated=true;else first=r;}
    uint32_t get() const {return repeated?0:first;}
};
// Each pair is a byte, ".." skips a displacement byte. "|" marks the
// instruction or operand to return. Malformed patterns never match.
struct Pattern {
    uint8_t value[64]{},mask[64]{};
    uint32_t n=0,mark=0;
    static constexpr int hex(char c){
        return c>='0' && c<='9'?c-'0':c>='a' && c<='f'?c-'a'+10:-1;
    }
    constexpr Pattern(const char* s){
        while(*s){
            if(*s=='|'){mark=n;++s;continue;}
            if(!s[1] || n>=sizeof value){n=0;return;}
            if(s[0]!='.' || s[1]!='.'){
                int a=hex(s[0]),b=hex(s[1]);
                if(a<0 || b<0){n=0;return;}
                value[n]=uint8_t(a*16+b);mask[n]=255;
            }
            ++n;s+=2;
        }
        if(mark>=n || !mask[0])n=0;
    }
    bool matches(const uint8_t* p) const {
        if(!n || *p!=value[0])return false;
        for(uint32_t i=1;i<n;i++)if((p[i]&mask[i])!=value[i])return false;
        return true;
    }
};
struct Image {
    const uint8_t* bytes=nullptr;
    uint32_t size=0;
    uint64_t base=0;
    Span text,rodata,pdata,imports;
    template<class T>T read(uint32_t r) const {
        T x{};
        if(r && r<size && sizeof x<=size-r)memcpy(&x,bytes+r,sizeof x);
        return x;
    }
    uint32_t u32(uint32_t r) const {return read<uint32_t>(r);}
    uint8_t u8(uint32_t r) const {return read<uint8_t>(r);}
    uint32_t ptr(uint32_t r) const {
        const auto v=read<uint64_t>(r);
        return v>=base && v-base<size?uint32_t(v-base):0;
    }
    bool init(const uint8_t* mapped,size_t length,uint64_t address){
        *this={};
        if(!mapped || length<4096 || length>0x40000000 || !address)return false;
        bytes=mapped;size=uint32_t(length);base=address;
        uint32_t pe=u32(60);
        if(u8(1)!='Z' || mapped[0]!='M' || pe<64 || pe>size-264 ||
           u32(pe)!=0x4550 || read<uint16_t>(pe+4)!=0x8664 ||
           read<uint16_t>(pe+24)!=0x20b || u32(pe+80)!=size)return false;
        uint32_t count=read<uint16_t>(pe+6),opt=read<uint16_t>(pe+20);
        if(!count || count>96 || opt<240 || opt>size-pe-24)return false;
        uint32_t table=pe+24+opt;
        if(count>(size-table)/40)return false;
        for(uint32_t i=0;i<count;i++){
            uint32_t h=table+i*40,b=u32(h+12),n=u32(h+8),flags=u32(h+36);
            if(!n)continue;
            if(b<4096 || b>=size || n>size-b)return false;
            const char* name=(const char*)bytes+h;
            Span* dst=nullptr;
            if(!memcmp(name,".text\0",6))dst=&text;
            if(!memcmp(name,".rdata\0",7))dst=&rodata;
            if(!memcmp(name,".pdata\0",7))dst=&pdata;
            if(!memcmp(name,".idata\0",7))dst=&imports;
            if(!dst)continue;
            if(*dst || !(flags&0x40000000) || (dst==&text)!=bool(flags&0x20000000))return false;
            *dst={b,b+n};
        }
        if(!text || !rodata || !pdata || (pdata.end-pdata.begin)%12)return false;
        uint32_t prev=text.begin;
        for(uint32_t i=pdata.begin;i<pdata.end;i+=12){
            uint32_t a=u32(i),b=u32(i+4);
            if(a<prev || b<=a || b>text.end)return false;
            prev=b;
        }
        return true;
    }
    Span function(uint32_t pos) const {
        if(!text.contains(pos))return {};
        uint32_t lo=0,hi=(pdata.end-pdata.begin)/12;
        while(lo<hi){
            uint32_t m=(lo+hi)/2,i=pdata.begin+12*m;
            Span f{u32(i),u32(i+4)};
            if(pos<f.begin)hi=m;
            else if(pos>=f.end)lo=m+1;
            else return f;
        }
        return {};
    }
    bool at(Span region,uint32_t r,const Pattern& p) const {
        return region.contains(r,p.n) && p.matches(bytes+r);
    }
    uint32_t find(Span region,const Pattern& p) const {
        if(!region || !p.n || p.n>region.end-region.begin)return 0;
        Unique hits;
        auto it=bytes+region.begin,stop=bytes+region.end-p.n+1;
        while(it<stop){
            it=(const uint8_t*)memchr(it,p.value[0],size_t(stop-it));
            if(!it)break;
            if(p.matches(it)){
                hits.add(uint32_t(it-bytes)+p.mark);
                if(hits.repeated)return 0;
            }
            ++it;
        }
        return hits.get();
    }
    uint32_t entry(const Pattern& p) const {
        Unique hits;
        for(uint32_t i=pdata.begin;i<pdata.end;i+=12){
            Span f{u32(i),u32(i+4)};
            if(at(f,f.begin,p))hits.add(f.begin);
        }
        return hits.get();
    }
    uint32_t target(uint32_t r) const {
        if(!text.contains(r,5) || u8(r)!=0xe8)return 0;
        int64_t t=int64_t(r)+5+read<int32_t>(r+1);
        if(t<=0 || t>=size || function(uint32_t(t)).begin!=t)return 0;
        return uint32_t(t);
    }
    bool stringAt(Span s,uint32_t r,const char* name) const {
        uint32_t n=uint32_t(strlen(name)+1);
        return s.contains(r,n) && !memcmp(bytes+r,name,n);
    }
    // OriginalFirstThunk still contains the import names after Windows
    // resolves the IAT. Use the game's own C runtime for game-owned buffers.
    uint32_t heapImport(const char* name) const {
        if(!imports)return 0;
        uint32_t dir=u32(u32(60)+144);
        Unique hits;
        for(;imports.contains(dir,20) && u32(dir+12);dir+=20){
            if(!stringAt(imports,u32(dir+12),"api-ms-win-crt-heap-l1-1-0.dll"))continue;
            uint32_t orig=u32(dir),slot=u32(dir+16);
            for(;imports.contains(orig,8) && imports.contains(slot,8);orig+=8,slot+=8){
                uint64_t symbol=read<uint64_t>(orig);
                if(!symbol)break;
                if(symbol<size && stringAt(imports,uint32_t(symbol)+2,name))hits.add(slot);
            }
        }
        return hits.get();
    }
};
}
