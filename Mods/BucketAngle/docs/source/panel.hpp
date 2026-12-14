#pragma once
#include <stdint.h>
#include <math.h>
#include <stddef.h>

namespace bucket {
constexpr float rad = 0.017453292519943295f;
enum class Tool { Bucket, Forks, Plow, Jib, Other, Mount };
inline const char* legend(Tool t){
    switch(t){
        case Tool::Bucket:return "BUCKET";
        case Tool::Forks:return "FORKS";
        case Tool::Plow:return "PLOW";
        case Tool::Jib:return "JIB";
        case Tool::Mount:return "MOUNT";
        default:return "TOOL";
    }
}
struct Quat { float x,y,z,w; };

// Dirt Town's loader hold calculation takes the negative elevation of local +Z.
// Use the rigid body's actual pose, including the loader's own pitch.
inline bool pitch(Quat q, float &degrees) {
    float norm=q.x*q.x+q.y*q.y+q.z*q.z+q.w*q.w;
    if (!(norm>0.96f && norm<1.04f)) return false;
    float x=-2*(q.x*q.z+q.w*q.y);
    float y= 2*(q.w*q.x-q.y*q.z);
    float z= 2*(q.x*q.x+q.y*q.y)-norm;
    degrees=atan2f(y,sqrtf(x*x+z*z))/rad;
    return degrees>=-90.001f && degrees<=90.001f;
}

inline float clamp(float x,float lo,float hi){return x<lo?lo:x>hi?hi:x;}
using Color=uint32_t;
constexpr Color rgb(unsigned c,unsigned a=255){
    return (c>>16)|((c&0xff00))|((c&255)<<16)|(a<<24);
}
struct Point {
    float x,y;
    Point operator+(Point b)const{return {x+b.x,y+b.y};}
    Point operator-(Point b)const{return {x-b.x,y-b.y};}
    Point operator*(float m)const{return {x*m,y*m};}
};
inline Point unit(Point p){
    float l=sqrtf(p.x*p.x+p.y*p.y);
    return l>1e-6f?p*(1/l):Point{0,0};
}
inline Point polar(float degrees){return {sinf(degrees*rad),-cosf(degrees*rad)};}

// All dimensions are in metres, with X left, Y up and Z toward the windshield.
struct Vec {
    float x,y,z;
    Vec operator+(Vec b)const{return {x+b.x,y+b.y,z+b.z};}
    Vec operator-(Vec b)const{return {x-b.x,y-b.y,z-b.z};}
    Vec operator*(float s)const{return {x*s,y*s,z*s};}
    float dot(Vec b)const{return x*b.x+y*b.y+z*b.z;}
    Vec cross(Vec b)const{return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
    bool valid()const{return fabsf(x)<100 && fabsf(y)<100 && fabsf(z)<100;}
};
struct Vertex { Vec pos,normal; Color color; };
struct Range { uint32_t part,material,first,count,base; };
static_assert(sizeof(Vertex)==28 && sizeof(Range)==20);
enum Pieces { Case, Pointer, Auto, Label, Minus=Label+6, Plus, Amber, Mint=Amber+10, Load=Mint+6, LoadDot=Load+10, LoadMissing, Count };
// Keep the machined case, bracket, lettering and the three live digit
// offsets on a common scale. The finished dial is 110 mm across.
constexpr float reduction=.5f;
// The cab's front trim hangs below the detected ceiling. Extend only
// the upright, keeping the same fastener positions on the cab and dial.
constexpr float drop=.141f;  // roof to dial centre, metres
constexpr float designDrop=drop/reduction;
constexpr float tiltCos=.978147601f,tiltSin=.207911691f;
inline Vec tiltBack(Vec a){return {a.x,a.y*tiltCos-a.z*tiltSin,a.y*tiltSin+a.z*tiltCos};}
inline Vec faceAxes(Vec a){return {a.x,a.y*tiltCos+a.z*tiltSin,-a.y*tiltSin+a.z*tiltCos};}
constexpr float scale=.00110f;
constexpr float downLimit=-55.f,upLimit=46.f;
inline float indicated(float gamePitch){
    // The game's pitch is positive toward dump. The operator sees curl up
    // as positive. Keep the native sign for the hydraulic controller.
    return clamp(-gamePitch,downLimit,upLimit);
}
// The scale and the live pointer use the same pitch, one degree per degree.
// Face coordinates increase to the right and down. Zero is at nine o'clock.
inline Point direction(float pitchDegrees){
    return {-cosf(pitchDegrees*rad),-sinf(pitchDegrees*rad)};
}
constexpr float loadY=-137.f;
constexpr float tensX=31.6f,unitsX=44.8f,tenthsX=62.4f;
struct Dial {
    static constexpr int maxV=15500,maxI=36000;
    Vertex v[maxV]; uint32_t idx[maxI];
    Range ranges[Count];
    unsigned nv,ni,nr;
    bool failed;
    float z;
    void start(unsigned piece){
        if(piece!=nr || nr>=Count){failed=true;return;}
        ranges[nr++]={0,10,ni,0,0};
    }
    unsigned vert(Vec p,Vec n,Color c){
        if(nv==maxV){failed=true;return 0;}
        v[nv]={p*reduction,n,c};return nv++;
    }
    void tri(unsigned a,unsigned b,unsigned c){
        if(failed || !nr || ni+3>maxI){failed=true;return;}
        idx[ni++]=a;idx[ni++]=b;idx[ni++]=c;ranges[nr-1].count+=3;
    }
    // Plane of the dial is local XY. The glass faces back toward the seat.
    unsigned mark(Point p,Color c){
        return vert({-p.x*scale,-p.y*scale,z},{0,0,-1},c);
    }
    void poly(const Point* p,int n,Color c) {
        unsigned base=nv;
        float a=0;
        for(int i=0;i<n;i++){Point q=p[(i+1)%n];a+=p[i].x*q.y-p[i].y*q.x;mark(p[i],c);}
        for(int i=2;i<n;i++){
            if(a>0)tri(base,base+i,base+i-1);
            else tri(base,base+i-1,base+i);
        }
    }
    void box(float x,float y,float w,float h,float cut,Color c){
        Point p[]={{x+cut,y},{x+w-cut,y},{x+w,y+cut},{x+w,y+h-cut},
                   {x+w-cut,y+h},{x+cut,y+h},{x,y+h-cut},{x,y+cut}};
        poly(p,8,c);
    }
    void line(Point a,Point b,float width,Color c){
        Point u=unit(b-a),s={-u.y*width/2,u.x*width/2};
        Point p[]={a-s,b-s,b+s,a+s};poly(p,4,c);
    }

    void arc(float inner,float outer,float a,float b,Color c,int n){
        unsigned prev=0;
        for(int i=0;i<=n;i++){
            auto d=polar(a+(b-a)*i/n);
            unsigned j=mark(d*inner,c);mark(d*outer,c);
            if(i){tri(prev,j+1,prev+1);tri(prev,j,j+1);}
            prev=j;
        }
    }
    void dot(Point at,float radius,Color color,int n=18){
        unsigned center=mark(at,color);
        for(int i=0;i<=n;i++){
            unsigned j=mark(at+polar(360.f*i/n)*radius,color);
            if(i)tri(center,j,j-1);
        }
    }
    // Lathe a bevel or a wall. Front rings run from centre out, rear rings in.
    void ring(float r,float t,float R,float T,Color a,Color b,int n=88){
        float length=sqrtf((R-r)*(R-r)+(T-t)*(T-t));
        unsigned prev=0;
        for(int i=0;i<=n;i++){
            Point p=polar(i*360.f/n);
            Vec normal={-p.x*(T-t)/length,-p.y*(T-t)/length,(r-R)/length};
            unsigned j=vert({-r*p.x*scale,-r*p.y*scale,t*scale},normal,a);
            vert({-R*p.x*scale,-R*p.y*scale,T*scale},normal,b);
            if(i){if(r>0)tri(prev,j,j+1);if(R>0)tri(prev,j+1,prev+1);}
            prev=j;
        }
    }
    void block(Vec center,Vec half,Color c){
        // Box aligned with the ceiling, independent of the angle of the dial.
        Vec vtx[]={{1,0,0},{0,1,0},{0,0,1}};
        float h[]={half.x,half.y,half.z};
        for(int i=0;i<3;i++)for(int sign=-1;sign<=1;sign+=2){
            Vec n=vtx[i]*float(sign),p=center+n*h[i];
            Vec u=vtx[(i+1)%3]*(h[(i+1)%3]*sign),w=vtx[(i+2)%3]*h[(i+2)%3];
            unsigned k=nv;
            vert(tiltBack(p-u-w),tiltBack(n),c);vert(tiltBack(p+u-w),tiltBack(n),c);
            vert(tiltBack(p+u+w),tiltBack(n),c);vert(tiltBack(p-u+w),tiltBack(n),c);
            tri(k,k+1,k+2);tri(k,k+2,k+3);
        }
    }
    // The top follows the roof and the foot stays fixed to the gauges.
    void upright(float bottom,float fromRoof,float zPos,float halfWidth,float halfDepth,Color c){
        float top=designDrop-fromRoof;
        block({0,(bottom+top)*.5f,zPos},{halfWidth,(top-bottom)*.5f,halfDepth},c);
    }
    // A shallow, chamfered instrument housing. Its back intersects the
    // vertical stem above the dial. The front shares the dial's tilt.
    void loadCase(){
        const auto steel=rgb(0x99aabc),iron=rgb(0x293748),black=rgb(0x09121b);
        Vec rim[8];
        for(int layer=0;layer<4;layer++){
            const float w[]={64,68,68,64},h[]={23,27,27,23};
            const float depth[]={-.003f,.0014f,.052f,.056f};
            const Color colors[]={steel,rgb(0x506378),iron,black};
            const float x=w[layer],y=h[layer],cut=layer==0||layer==3?5.f:7.f;
            Point points[]={{-x+cut,-y},{x-cut,-y},{x,-y+cut},{x,y-cut},
                            {x-cut,y},{-x+cut,y},{-x,y-cut},{-x,-y+cut}};
            Vec edge[8];
            for(int i=0;i<8;i++)
                edge[i]={-points[i].x*scale,-(loadY+points[i].y)*scale,depth[layer]};
            if(layer==0){
                z=depth[0];box(-x,loadY-y,2*x,2*y,cut,iron);
            }else{
                for(int i=0;i<8;i++){
                    int j=(i+1)%8;
                    Vec normal=(rim[j]-rim[i]).cross(edge[i]-rim[i]);
                    normal=normal*(1.f/sqrtf(normal.dot(normal)));
                    unsigned k=vert(rim[i],normal,colors[layer-1]);
                    vert(rim[j],normal,colors[layer-1]);
                    vert(edge[j],normal,colors[layer]);
                    vert(edge[i],normal,colors[layer]);
                    tri(k,k+1,k+2);tri(k,k+2,k+3);
                }
                if(layer==3){
                    unsigned k=nv;
                    for(auto vtx:edge)vert(vtx,{0,0,1},iron);
                    for(int i=2;i<8;i++)tri(k,k+i-1,k+i);
                }
            }
            for(int i=0;i<8;i++)rim[i]=edge[i];
        }
        z=-.0036f;box(-52,loadY-19.8f,104,39.6f,4,rgb(0x6a7f92));
        z=-.0042f;box(-50.4f,loadY-18.2f,100.8f,36.4f,3,black);
        for(int s=-1;s<=1;s+=2){
            float x=s*58.f;
            z=-.0037f;dot({x,loadY},4.2f,black);
            z=-.0044f;dot({x,loadY},3.2f,steel,8);
            z=-.0051f;line({x-1.7f,loadY+1.7f},{x+1.7f,loadY-1.7f},1.4f,iron);
        }
    }
    void tonneUnit(){
        // Lowercase t is the metric-tonne unit symbol.
        z=-.0054f;
        Color unitColor=rgb(0xd0e4ef);
        line({37,loadY-8},{37,loadY+8},3.25f,unitColor);
        line({32,loadY-2},{44,loadY-2},3.25f,unitColor);
        line({36.5f,loadY+7},{39.5f,loadY+10.5f},3.2f,unitColor);
        line({38.3f,loadY+10},{44.5f,loadY+10},3.25f,unitColor);
    }
    // The engraved dial uses compact, single-stroke instrument lettering.
    void letter(char ch,float x,float y,float h,float weight,Color color){
        const char*s="";
        switch(ch){
            case '0':s="10 50 62 68 5A 1A 08 02 10";break;
            case '3':s="00 60 35 55 66 68 4A 1A 09";break;
            case '4':s="50 06 66|50 5A";break;
            case '5':s="60 00 05 45 66 68 4A 1A 09";break;
            case '+':s="05 65|32 38";break;
            case '-':s="05 65";break;
            case '6':s="61 50 20 02 08 2A 4A 68 66 45 25 06";break;
            case '9':s="09 1A 4A 68 62 40 20 02 04 25 45 64";break;
            case 'B':s="00 40 61 64 45 05|45 66 69 4A 0A 00";break;
            case 'A':s="0A 03 30 63 6A|06 66";break;
            case 'F':s="60 00 0A|05 55";break;
            case 'I':s="00 60|30 3A|0A 6A";break;
            case 'J':s="10 60 68 4A 2A 08";break;
            case 'L':s="00 0A 6A";break;
            case 'M':s="0A 00 35 60 6A";break;
            case 'N':s="0A 00 6A 60";break;
            case 'O':s="20 40 62 68 4A 2A 08 02 20";break;
            case 'P':s="0A 00 40 62 64 46 06";break;
            case 'R':s="0A 00 40 62 64 45 05|35 6A";break;
            case 'S':s="61 50 10 01 04 15 55 66 69 5A 1A 09";break;
            case 'W':s="00 0A 35 6A 60";break;
            case 'U':s="00 08 2A 4A 68 60";break;
            case 'C':s="62 50 10 02 08 1A 5A 68";break;
            case 'K':s="00 0A|06 60|24 6A";break;
            case 'E':s="60 00 0A 6A|05 55";break;
            case 'T':s="00 60|30 3A";break;
        }
        Point prev={};bool have=false;
        while(*s){
            if(*s=='|'){have=false;++s;continue;}
            if(*s==' '){++s;continue;}
            Point q={x+(s[0]-'0'-3)*h*.1f,y+((s[1]=='A'?10:s[1]-'0')-5)*h*.1f};
            if(have){
                Point pad=unit(q-prev)*(weight*.27f);
                line(prev-pad,q+pad,weight,color);
            }
            s+=2;prev=q;have=true;
        }
    }
    void label(const char*s,Point center,float h,float step,float weight,Color color){
        int n=0;while(s[n])n++;
        for(int i=0;i<n;i++) letter(s[i],center.x+(i-(n-1)*.5f)*step,center.y,h,weight,color);
    }
    void segment(Point a,Point b,Color color,float size){
        Point v=unit(b-a)*(1.43f*size),u={-v.y,v.x};
        Point p[]={a,a+v+u,b-v+u,b,b-v-u,a+v-u};poly(p,6,color);
    }
    void digit(int num,float x,float y,Color color,float size=1.f){
        constexpr unsigned masks[]={0x3f,6,0x5b,0x4f,0x66,0x6d,0x7d,7,0x7f,0x6f};
        Point ends[]={{-4.1f,-10.f},{4.1f,-10.f},{4.1f,0},{4.1f,10.f},
                      {-4.1f,10.f},{-4.1f,0},{-4.1f,-10.f},{4.1f,0}};
        for(int i=0;i<7;i++){
            Point a=ends[i==6?5:i]*size+Point{x,y},b=ends[i+1]*size+Point{x,y};
            Point cut=unit(b-a)*(.35f*size);
            segment(a+cut,b-cut,(masks[num]&(1<<i))?color:rgb(0x152126),size);
        }
    }

    bool build(){
        nv=ni=nr=0;failed=false;start(Case);
        auto iron=rgb(0x252f3c),steel=rgb(0x77889c),dark=rgb(0x070d14);
        // Plate bites 4.5 mm into the underside. A boxed steel stem and two
        // gussets connect it to the back of the instrument.
        block({0,designDrop-.001f,.031f},{.083f,.010f,.047f},iron);
        block({0,designDrop-.012f,.031f},{.071f,.004f,.037f},steel);
        upright(.074f,.014f,.034f,.022f,.018f,iron);
        upright(.111f,.029f,.015f,.014f,.002f,rgb(0x435268));
        upright(.118f,.038f,.012f,.007f,.0015f,dark);
        block({0,.084f,.046f},{.052f,.017f,.021f},iron);
        for(int s=-1;s<=1;s+=2){
            block({s*.052f,designDrop-.019f,.009f},{.007f,.003f,.007f},dark);
            block({s*.052f,designDrop-.023f,.009f},{.004f,.002f,.004f},steel);
            block({s*.023f,designDrop-.032f,.034f},{.005f,.017f,.017f},steel);
        }
        loadCase();
        ring(0,0,86,0,rgb(0x182633),rgb(0x0c151e));
        ring(86,0,89,-10,dark,iron);
        ring(89,-10,92,-12,steel,rgb(0x364b61));
        ring(92,-12,96,-12,rgb(0xa6b4c0),rgb(0xcdd5db));
        ring(96,-12,99,-9,steel,iron);
        ring(99,-9,100,-6,iron,dark);
        ring(100,-6,100,10,iron,iron);
        ring(100,10,96,14,steel,iron);
        ring(96,14,96,46,iron,iron);
        ring(96,46,87,55,iron,rgb(0x405164));
        ring(87,55,0,55,iron,iron);
        z=-.0006f;
        arc(81,82.6f,downLimit-90.f,upLimit-90.f,rgb(0x9badbd),60);
        z=-.0011f;
        arc(78.5f,83,-94,-86,rgb(0x63f7b2),10);
        line({-69,0},{-12,0},1.55f,rgb(0x4a937e));
        z=-.0016f;
        // One-to-one sweep, with exact end stops. Skip the 45 tick to
        // avoid merging it into the upper 46-degree stop on a small dial.
        for(int value=-50;value<=40;value+=5){
            Point u=direction(float(value));
            bool major=value%30==0,mid=value%10==0;
            Color c=value==0?rgb(0x7dffc4):major?rgb(0xf2f7f9):mid?rgb(0xd4dee8):rgb(0xa2b5c6);
            line(u*(major?69.f:mid?72.f:75.5f),u*81,major?2.7f:mid?2.15f:1.65f,c);
        }
        Point lower=direction(downLimit),upper=direction(upLimit);
        line(lower*65,lower*83,3.25f,rgb(0xf2f7f9));
        line(upper*65,upper*83,3.25f,rgb(0xf2f7f9));
        label("0",{-56,-9},10.3f,9.5f,1.85f,rgb(0x92ffcc));
        for(int side=-1;side<=1;side+=2)
            label("30",direction(side*30.f)*55.7f,10.9f,9.5f,1.85f,rgb(0xdce4ea));
        label("+46",{-30,-59},11.4f,10.3f,2.f,rgb(0xf2f7f9));
        label("-55",{-19,66},11.4f,10.3f,2.f,rgb(0xf2f7f9));

        // Reserve the full left semicircle for the needle. The right-hand
        // readout and tool name stay upright at both limits of travel.
        z=-.0006f;box(12.5f,-17,68,34,4,rgb(0x425364));
        z=-.0012f;box(14.f,-15.5f,65,31,3,rgb(0x040a10));
        z=-.0023f;dot({53.6f,9.5f},1.72f,rgb(0xffdd92));
        dot({73,-7.8f},3.95f,rgb(0xffdd92));
        z=-.0029f;dot({73,-7.8f},1.95f,dark);
        ring(0,-10,7,-10,iron,iron,40);
        ring(7,-10,11,-8,steel,iron,40);
        ring(11,-8,11,-4,iron,dark,40);
        start(Pointer);
        z=-.0058f;Point needle[]={{-3.2f,8},{-1,-79},{1,-79},{3.2f,8}};
        poly(needle,4,rgb(0xff5e0e));
        z=-.0065f;Point ridge[]={{-2.7f,6},{-.52f,-76},{.48f,-76},{.45f,6}};
        poly(ridge,4,rgb(0xffb235));
        start(Auto);z=-.001f;box(20.5f,23,47,14,2.5f,rgb(0x69ecc2));
        z=-.0019f;label("AUTO",{44,30},8.1f,9.5f,1.65f,rgb(0x071620));
        z=-.0015f;
        for(int t=0;t<6;t++){
            start(Label+t);label(legend(Tool(t)),{44,-29.5f},9.55f,9.95f,1.9f,rgb(0xe2edf2));
        }
        z=-.0022f;
        for(unsigned j=Minus;j<=Plus;j++){
            start(j);line({15.9f,0},{24.3f,0},2.5f,rgb(0xffbe49));
            if(j==Plus)line({20.1f,-4.2f},{20.1f,4.2f},2.5f,rgb(0xffbe49));
        }
        // The renderer reuses the same ten digit meshes at three positions.
        for(unsigned j=Amber;j<Load;j++){
            start(j);digit(j<Mint?j-Amber:j-Mint,0,0,j<Mint?rgb(0xffc14c):rgb(0x74ffbc));
        }
        z=-.0056f;
        constexpr Color ice=rgb(0x8be6ff);
        for(unsigned j=Load;j<LoadDot;j++){
            start(j);digit(j-Load,0,loadY,ice,1.26f);
        }
        start(LoadDot);dot({-8.5f,loadY+11.5f},2.12f,ice);tonneUnit();
        start(LoadMissing);tonneUnit();
        line({-24,loadY},{-10,loadY},3.4f,steel);
        line({-3,loadY},{11,loadY},3.4f,steel);
        return !failed && nr==Count;
    }
};
}
