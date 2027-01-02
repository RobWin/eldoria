"""Exercise the Studio review module under CLI Luau with mocked engine calls."""
import argparse
from pathlib import Path
import subprocess
import tempfile

SETUP = r"""
local now = 0
local active = {}
local lastRelease
local probes = {}
local function vector(x,y,z)
 return setmetatable({ X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z) },{
  __div=function(v,a) return vector(v.X/a,v.Y/a,v.Z/a) end,
  __sub=function(a,b) return vector(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end,
 })
end
local Vector3 = {new=vector}
local Vector2={new=function(x,z)return {Magnitude=math.sqrt(x*x+z*z)} end}
local function frame(z)
 return setmetatable({ z=z, PointToWorldSpace=function(a,b) return vector(b.X,b.Y,b.Z+a.z) end, Position=vector(0,0,z), RightVector=vector(1,0,0), UpVector=vector(0,1,0), LookVector=vector(0,0,-1)}, {
  __mul=function(a,b) return frame(a.z+b.z) end,
 })
end
local CFrame={new=function(_,_,z) return frame(z) end}
local os={clock=function() return now end}
local heartbeat={Wait=function()
 now += 1/60
 for _,track in active do
  if track.IsPlaying and track.speed==1 then
   track.TimePosition += 1/60
   if track.TimePosition >= 0.1 then
    track.IsPlaying=false
    track.callbacks.End()
   end
  end
 end
end}
local workspace={GetPartsInPart=function(_,part,options)
 if part.Name~="SwordReviewProbe" then return options.FilterDescendantsInstances end
 if part.CFrame.z < -1 then return options.FilterDescendantsInstances end
 return {}
end}
local calls=0
local game={PlaceId=0,GameId=0,GetService=function(_,name)
 if name=="RunService" then return {IsStudio=function()return true end,IsRunning=function()return true end,Heartbeat=heartbeat} end
 return {RegisterKeyframeSequence=function() calls+=1; return "mock-id" end}
end}
local Instance={new=function(class)
 local part={Name=class,Destroy=function(self) self.dead=true end}
 if class=="Part" then table.insert(probes,part) end
 return part
end}
local OverlapParams={new=function()return {} end}
local Enum={RaycastFilterType={Include=true}}
local function rig()
 local handle={Name="Handle",MeshId="rbxassetid://140629651417842",Size=vector(.339,1.599,4.696),CFrame=frame(0)}
 local body={Name="UpperTorso",CanQuery=false,IsA=function()return true end,FindFirstAncestorOfClass=function()end,FindFirstChildWhichIsA=function()end}
 local foot={Position=vector(0,0,0),Size=vector(1,1,1),CFrame=frame(0)}
 local rightHand={FindFirstChild=function(self,name)
  return {Part0={CFrame=frame(0)},Part1=handle,C0=frame(0),C1=frame(0)}
 end}
 local track={Length=.1,TimePosition=0,callbacks={},IsPlaying=false}
 table.insert(active,track)
 function track:Play(_,_,speed) self.IsPlaying=true; self.speed=speed end
 function track:AdjustSpeed(speed) self.speed=speed; if lastRelease then assert(now==lastRelease) end; lastRelease=now end
 function track:GetMarkerReachedSignal(name)
  return {Connect=function(_,fn) self.callbacks[name]=fn; return {Disconnect=function()end} end}
 end
 function track:Stop() self.IsPlaying=false end
 function track:Destroy() self.dead=true end
 local animator={LoadAnimation=function(_,animation) assert(animation.AnimationId=="mock-id"); return track end}
 local humanoid={FindFirstChildOfClass=function()return animator end}
 local left={FindFirstChild=function()return {IsA=function()return true end,WorldPosition=vector(0,0,0)} end}
 local model={LeftHand=left,RightHand=rightHand,RightFoot=foot,LeftFoot=foot,GetDescendants=function()return {body} end,FindFirstChildOfClass=function()return humanoid end}
 return {rig=model,handle=handle,captureFloor=true},body
end

"""

CHECKS = r"""
local bands=Review.ironSwordBands(vector(.339,1.599,4.696))
assert(#bands==5 and bands[1].kind=="hilt" and bands[5].kind=="blade")
assert(math.abs(bands[5].z - bands[5].size.Z/2 + 4.696/2) < 1e-8)
assert(math.abs(bands[1].z + bands[1].size.Z/2 - 4.696/2) < 1e-8)
assert(bands[4].size.Y < bands[2].size.Y)
local a,bodyA=rig()
local b,bodyB=rig()
b.offhandTarget=vector(0,0,0.2)
local poseData={MARKER_ORDER={"Original"}}
local builder={buildSequence=function(_,_) assert(poseData.MARKER_ORDER[1]=="End");return Instance.new("KeyframeSequence")end}
local results=Review.measureTogether(builder,poseData,{markers={End=.1},duration=.1},{a,b})
assert(calls==1 and #results==2 and #probes==10)
assert(not results[1].offhand and results[2].offhand.samplesOverTolerance==results[2].samples)
assert(math.abs(results[2].offhand.maxStuds-0.2)<1e-8)
assert(not bodyA.CanQuery and not bodyB.CanQuery and poseData.MARKER_ORDER[1]=="Original")
for _,probe in probes do assert(probe.dead) end
for _,result in results do
 assert(result.counts.End==1 and result.weaponRegions.blade.samples==result.samples)
 assert(result.weaponRegions.hilt.samples==0 and #result.weaponRegions.blade.windows==1)
 assert(result.weaponRegions.blade.windows[1].parts.UpperTorso==result.samples)
 assert(#result.floorTrace==result.samples and result.markerTimes.End>=.1)
 assert(result.maxTimeSkew==0 and result.feet.right.samples==result.samples)
end
lastRelease = nil
local c = rig()
local d = rig()
d.clip = {markers={End=.1},duration=.1}
local variants=Review.measureTogether(builder,poseData,{markers={End=.1},duration=.1},{c,d})
assert(calls==3 and #variants==2 and variants[2].counts.End==1 and variants[2].maxTimeSkew==0)
local invalid = rig()
invalid.clip = {markers={End=.09},duration=.1}
local success, failure=pcall(Review.measureTogether,builder,poseData,{markers={End=.1},duration=.1},{invalid})
assert(not success and string.find(failure,"Variant marker time must match",1,true))
print("PASS: measured probe bounds, shared and variant synchronization, validated markers and cleanup")

"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--luau", default="luau")
    args = parser.parse_args()
    source = (Path(__file__).resolve().parents[1] / "ual2-race-review.luau").read_text(encoding="utf-8")
    with tempfile.TemporaryDirectory() as directory:
        test = Path(directory) / "race-review.luau"
        test.write_text(SETUP + "\nlocal Review = (function()\n" + source + "\nend)()\n" + CHECKS, encoding="utf-8")
        subprocess.run([args.luau, str(test)], check=True)


if __name__ == "__main__":
    main()
