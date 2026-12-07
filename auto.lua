local P=ThePlayer

-- ===== NÚT 1: AUTO PICK (hái grass/sapling) =====
if P._ab then P._ab:Kill() end
local b=P.HUD:AddChild(require("widgets/imagebutton")())
P._ab=b
b:SetText("AUTO PICK")
b:SetScale(.8)
b:SetPosition(550,200)
local function S()
  if P._tk then P._tk:Cancel() P._tk=nil end
  b:SetText("AUTO PICK")
end
b:SetOnClick(function()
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

-- ===== NÚT 2: DEFAULT / CHOP / PICK (log) =====
if P._b3 then P._b3:Kill() end
if P._t3 then P._t3:Cancel() P._t3=nil end
local b3=P.HUD:AddChild(require("widgets/imagebutton")())
P._b3=b3
b3:SetScale(.8)
b3:SetPosition(400,200)
local st=1
local names={"DEFAULT","CHOP","PICK"}
b3:SetText(names[1])
local function R()
  st=1
  if P._t3 then P._t3:Cancel() P._t3=nil end
  b3:SetText(names[1])
end
local function tall(e)
  local ok,s=pcall(function() return e.entity:GetDebugString() end)
  return ok and s and s:find("_tall")~=nil
end
local function nearest(tags,cant,f)
  local x,y,z=P.Transform:GetWorldPosition()
  local t,d
  for _,e in pairs(TheSim:FindEntities(x,y,z,10,tags,cant)) do
    if e:IsValid() and f(e) then
      local w=P:GetDistanceSqToInst(e)
      if not d or w<d then t,d=e,w end
    end
  end
  return t
end
local function tick()
  pcall(function()
    if P:HasTag("moving") or P:HasTag("busy") then return end
    local t,act
    if st==2 then
      t=nearest({"tree","CHOP_workable"},{"INLIMBO","stump","burnt","fire"},tall)
      act=ACTIONS.CHOP
    else
      t=nearest({"_inventoryitem"},{"INLIMBO"},function(e) return e.prefab=="log" end)
      act=ACTIONS.PICKUP
    end
    if t then SendRPCToServer(RPC.ControllerActionButton,act.code,t,false,true) end
  end)
end
b3:SetOnClick(function()
  if P._t3 then P._t3:Cancel() P._t3=nil end
  st=st%3+1
  b3:SetText(names[st])
  if st==2 then P._t3=P:DoPeriodicTask(.067,tick)
  elseif st==3 then P._t3=P:DoPeriodicTask(.1,tick) end
end)

-- ===== TỰ TẮT KHI NGƯỜI CHƠI THAO TÁC =====
P._x=function() S() R() end
pcall(function()
  local pc=P.components.playercontroller
  local iv=P.replica.inventory
  local js=P.HUD.controls.virtualstick
  local function H(o,n)
    local f=o[n]
    if f and not o["_o"..n] then
      o["_o"..n]=f
      o[n]=function(...) P._x() return f(...) end
    end
  end
  H(pc,"DoAttackButton")
  H(iv,"UseItemFromInvTile")
  H(iv,"ControllerUseItemOnSelfFromInvTile")
  if not pc._oDA then
    local d=pc.DoAction
    pc._oDA=d
    pc.DoAction=function(s,a,...)
      if a and a.action and a.action.id~="LOOKAT" and a.action.id~="WALKTO" then P._x() end
      return d(s,a,...)
    end
  end
  if not js._oOU then
    local o=js.OnUpdate
    js._oOU=o
    js.OnUpdate=function(s,dt)
      o(s,dt)
      if s.touchID~=nil and s.length>0 then P._x() end
    end
  end
end)
