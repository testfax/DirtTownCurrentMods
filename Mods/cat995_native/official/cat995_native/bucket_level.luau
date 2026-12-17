-- Loader grade hold and float; preserve the existing bucket leveling controller.
local liftRam = machine.ram("boom_ram")
local hold = machine.grade("hold")
local curl = machine.ram("curl_ram")
local lo, hi = machine.joint_range("curl_joint")
local target = nil
local manual = false
local lastErr = 0
local wasHolding = false
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
function step(dt)
    local lift = machine.lever("lift")
    local tilt = machine.lever("tilt")
    local floating = machine.lever("float") > 0
    if floating and lift > 0.08 then
        machine.release("float")
        floating = false
    end
    if math.abs(lift) > 0.08 or math.abs(tilt) > 0.08 or floating then
        hold:let_go()
    end
    local holding = hold:engaged()
    if floating then
        liftRam:float()
    elseif holding then
        local err = hold:error()
        local derivative = wasHolding and (err-lastErr)/math.max(dt,0.001) or 0
        liftRam:ask(clamp(3.0*(err+0.08*derivative),-1,1),1)
        lastErr = err
    else
        liftRam:ask(lift,1)
    end
    wasHolding = holding
    local boom = machine.joint("boom_joint")
    local bucket = machine.joint("curl_joint")
    if target == nil then target = boom + bucket end
    if math.abs(tilt) > 0.08 then
        curl:ask(tilt,1)
        target = boom + bucket
        manual = true
        return
    end
    if manual then
        target = boom + bucket
        manual = false
    end
    local desired = clamp(target-boom,lo,hi)
    local err = desired-bucket
    local rate = math.max(curl:rate(),0.01)
    local cmd = math.abs(err) > 0.12 and clamp(err/(rate*0.12),-1,1) or 0
    curl:ask(cmd,1)
end
