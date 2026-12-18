-- Experimental visual Z-bar linkage. No physics bodies or joint limits changed.
local SZ,SY=5.284658,1.157447
local KZ,KY=6.777156,-0.258903
local BZ,BY=6.95991,-0.852856
local L,M=1.710192,1.919227
local REST=-1.81361517
local BRANCH=-1
local rocker=nil
function render(dt)
 if rocker==nil then rocker=machine.part("tilt_rocker") end
 if rocker==nil then return end
 local a=math.rad(machine.joint("curl_joint"))
 local c,s=math.cos(a),math.sin(a)
 local dz,dy=KZ-BZ,KY-BY
 local z,y=BZ+dz*c-dy*s-SZ,BY+dz*s+dy*c-SY
 local d=math.sqrt(z*z+y*y)
 if d<0.0001 then return end
 local m=(L*L-M*M+d*d)/(2*d)
 local h=BRANCH*math.sqrt(math.max(0,L*L-m*m))
 local jz,jy=(m*z-h*y)/d,(m*y+h*z)/d
 local delta=(math.deg(math.atan2(jy,jz)-REST)+180)%360-180
 rocker:turn(-delta)
end
