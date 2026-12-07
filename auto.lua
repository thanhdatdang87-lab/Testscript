local P=ThePlayer
if P._ab then P._ab:Kill() end
local b=P.HUD:AddChild(require("widgets/imagebutton")())
P._ab=b
b:SetText("AUTO PICK")
b:SetScale(.8)
local function S()
  if P._tk then P._tk:Cancel() P._tk=nil end
  b:SetText("AUTO PICK")
end
b:SetOnClick(function()
  if b.mv then b.mv=false return end
  if P._tk then S() return end
  b:SetText("STOP PICK")
  P._tk=P:DoPeriodicTask(.075,function()
    pcall(function()
      if P:HasTag("moving") or P:HasTag("busy") then return end
      local x,y,z=P.Transform:GetWorldPosition()
      local t,d
      for _,e in pairs(TheSim:FindEntities(x,y,z,10,{"pickable"},{"INLIMBO"})) do
        if e.prefab=="grass" or e.prefab=="sapling" then
          local w=P:GetDistanceSqToInst(e)
          if not d or w<d then t,d=e,w end
        end
      end
      if not t then S() return end
      SendRPCToServer(RPC.ControllerActionButton,ACTIONS.PICK.code,t,false,true)
    end)
  end)
end)
local oc=b.OnControl
b.OnControl=function(s,c,d)
  if c==CONTROL_ACCEPT then
    if d then
      b.dn=true
      b.s0=TheInput:GetScreenPosition()
      b.p0=b:GetPosition()
      b.dr=false
    else
      b.dn=false
      b.mv=b.dr
      b.dr=false
    end
  end
  return oc(s,c,d)
end
b.OnUpdate=function()
  if not b.dn then return end
  local s=TheInput:GetScreenPosition()
  local k=P.HUD:GetWorldScale().x
  local x,y=s.x-b.s0.x,s.y-b.s0.y
  if b.dr or x*x+y*y>400 then
    b.dr=true
    b:SetPosition(b.p0.x+x/k,b.p0.y+y/k)
  end
end
b:StartUpdating()
