-- LocalScript (StarterPlayerScripts) - Menu debug playtest
-- Yêu cầu: Game Settings → Security → Allow HTTP Requests = bật
-- Điền SHOP_CFRAMES theo tọa độ thật (xem hướng dẫn cuối file).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

-- ===== CẤU HÌNH =====
local CONFIG = {
	FluentUrl = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua",
	ConvertRemoteName = "PlayerHiveCommand",  -- RemoteEvent chuyển hóa
	ConvertArgument = "ToggleHoneyMaking",    -- tham số truyền kèm FireServer
	DefaultSpeed = 65,                        -- studs/giây
	CollectRadius = 60,                       -- bán kính quanh bãi để nhặt Collectibles
	ConvertWaitTimeout = 30,                  -- giây tối đa chờ Pollen về 0
	TweenExtraTime = 3,                       -- giây dự phòng thêm cho mỗi tween
	MaxTokensPerPass = 15,                    -- số token tối đa nhặt mỗi lượt ở một bãi
	MaxPassTime = 8,                          -- giây tối đa cho mỗi lượt thu thập ở một bãi
	UseToolEvery = 3,                         -- cứ mỗi N token thì gọi useTool() một lần
}

-- Map tài nguyên -> tên bãi hoa
local RESOURCE_TO_ZONE = {
	["Red Pollen"] = "Strawberry Field",
	["Blue Pollen"] = "Blue Flower Field",
	["White Pollen"] = "Pineapple Patch",
}

local RESOURCES = { "Red Pollen", "Blue Pollen", "White Pollen" }

local SHOP_NAMES = {
	"Noob Shop", "Pro Shop", "Mountain Top Shop", "Sprinkler Shop",
	"Blue HQ", "Red HQ", "Ticket Tent", "Coconut Shop", "Petal Shop", "Gummy Lair",
}

-- Tọa độ CFrame cố định cho từng shop. Điền bằng lệnh trong Command Bar của Studio:
-- print(workspace:FindFirstChild("Noob Shop", true):GetPivot())
-- Shop nào còn nil sẽ dùng fallback (tìm theo tên, có cảnh báo).
local SHOP_CFRAMES = {
	["Noob Shop"] = nil,
	["Pro Shop"] = nil,
	["Mountain Top Shop"] = nil,
	["Sprinkler Shop"] = nil,
	["Blue HQ"] = nil,
	["Red HQ"] = nil,
	["Ticket Tent"] = nil,
	["Coconut Shop"] = nil,
	["Petal Shop"] = nil,
	["Gummy Lair"] = nil,
}

-- ===== TRẠNG THÁI =====
local Fluent -- gán sau khi tải thư viện
local Window
local statusPara
local toggleAutoPollen, toggleAutoQuest

local state = {
	noclip = false,
	speed = CONFIG.DefaultSpeed,
	autoPollen = false,   -- cờ riêng cho Auto Pollen
	autoConvert = false,
	autoQuest = false,    -- cờ riêng cho Auto Quest
	running = false,      -- vòng lặp farm đang chạy
	loopId = 0,           -- mã vòng lặp hiện tại, tránh hai vòng lặp chạy cùng lúc
	busy = false,         -- đang chuyển hóa thủ công
	selectedZone = nil,
	selectedShop = SHOP_NAMES[1],
	currentTween = nil,
}

-- ===== TIỆN ÍCH =====
local function notify(title, content)
	pcall(function()
		if Fluent then
			Fluent:Notify({ Title = title, Content = content, Duration = 5 })
		end
	end)
end

local function setStatus(text)
	if statusPara then
		pcall(function() statusPara:SetDesc(text) end)
	end
end

local function setToggle(toggle, value)
	if toggle then
		pcall(function() toggle:SetValue(value) end)
	end
end

local function getCharacter()
	return LocalPlayer.Character
end

local function getHRP()
	local c = getCharacter()
	return c and c:FindFirstChild("HumanoidRootPart")
end

-- Lấy CFrame an toàn từ Model hoặc BasePart
local function getPivot(inst)
	if not inst or not inst.Parent then return nil end
	if inst:IsA("Model") or inst:IsA("BasePart") then
		return inst:GetPivot()
	end
	return nil
end

local function useTool()
	local c = getCharacter()
	local tool = c and c:FindFirstChildOfClass("Tool")
	if tool then
		pcall(function() tool:Activate() end)
	end
end

-- Có đang farm hoặc chuyển hóa thủ công không (để chặn bay chồng lên nhau)
local function isBusy()
	return state.running or state.busy
end

-- ===== NOCLIP =====
RunService.Stepped:Connect(function()
	if not state.noclip then return end
	local c = getCharacter()
	if not c then return end
	for _, part in ipairs(c:GetDescendants()) do
		if part:IsA("BasePart") then
			part.CanCollide = false
		end
	end
end)

local function setNoclip(on)
	state.noclip = on
	if not on then
		local c = getCharacter()
		if c then
			for _, part in ipairs(c:GetDescendants()) do
				if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
					part.CanCollide = true
				end
			end
		end
	end
end

-- ===== TWEEN DI CHUYỂN =====
local function stopTween()
	local tw = state.currentTween
	state.currentTween = nil
	if tw then
		pcall(function() tw:Cancel() end)
	end
end

-- Bay mượt tới targetCF. Trả về true nếu tới nơi hoặc bị hủy chủ động,
-- false nếu không có nhân vật, nhân vật bị hủy (respawn) hoặc quá thời gian.
local function tweenTo(targetCF)
	local hrp = getHRP()
	if not hrp or not targetCF then return false end

	local dist = (hrp.Position - targetCF.Position).Magnitude
	if dist < 1 then return true end

	local duration = dist / math.max(state.speed, 1)
	local tw = TweenService:Create(
		hrp,
		TweenInfo.new(duration, Enum.EasingStyle.Linear),
		{ CFrame = targetCF }
	)

	state.currentTween = tw
	hrp.AssemblyLinearVelocity = Vector3.zero

	local finished = false
	local conn = tw.Completed:Connect(function()
		finished = true
	end)
	tw:Play()

	-- Chờ có giới hạn: tránh treo vĩnh viễn nếu HRP bị hủy (respawn) hoặc Completed không bắn
	local t0 = os.clock()
	local limit = duration + CONFIG.TweenExtraTime
	while not finished and os.clock() - t0 < limit do
		if not hrp.Parent then break end
		task.wait()
	end

	conn:Disconnect()
	if state.currentTween == tw then
		state.currentTween = nil
	end

	if not finished then
		pcall(function() tw:Cancel() end)
		return false
	end
	return true
end

-- Bay tới đích ở luồng riêng, chặn nếu đang farm hoặc đang chuyển hóa
local function teleportAsync(cf)
	if isBusy() then
		notify("Đang bận", "Hãy tắt Auto trước khi bay thủ công")
		return
	end
	if not getHRP() then
		notify("Lỗi", "Chưa có nhân vật")
		return
	end
	task.spawn(function()
		tweenTo(cf)
	end)
end

-- ===== DỮ LIỆU GAME =====
local function getZoneList()
	local list = {}
	local fz = Workspace:FindFirstChild("FlowerZones")
	if fz then
		for _, z in ipairs(fz:GetChildren()) do
			table.insert(list, z.Name)
		end
	end
	table.sort(list)
	return list
end

local function getZone(name)
	local fz = Workspace:FindFirstChild("FlowerZones")
	return (fz and name and fz:FindFirstChild(name)) or nil
end

-- Trả về CFrame shop: ưu tiên tọa độ cố định, fallback tìm theo tên
local function getShopCFrame(name)
	local cf = SHOP_CFRAMES[name]
	if cf then return cf end

	local found = Workspace:FindFirstChild(name, true)
	if found and (found:IsA("Model") or found:IsA("BasePart")) then
		notify("Cảnh báo", "Chưa có tọa độ cố định cho " .. name .. ", đang dùng tên tìm được (có thể sai)")
		return getPivot(found)
	end
	return nil
end

local function getMyHive()
	local hives = Workspace:FindFirstChild("Honeycombs")
	if not hives then return nil end
	for _, h in ipairs(hives:GetChildren()) do
		local owner = h:FindFirstChild("Owner")
		if owner then
			if owner:IsA("ObjectValue") and owner.Value == LocalPlayer then
				return h
			elseif owner:IsA("StringValue") and owner.Value == LocalPlayer.Name then
				return h
			end
		end
	end
	return nil
end

-- Đọc Pollen và Capacity từ CoreStats
local function readStats()
	local cs = LocalPlayer:FindFirstChild("CoreStats")
	if not cs then return nil end
	local p = cs:FindFirstChild("Pollen")
	local c = cs:FindFirstChild("Capacity")
	if not (p and c) then return nil end
	return p.Value, c.Value
end

-- Chuyển hóa: bay về tổ, gửi remote (pcall), chờ Pollen về 0
-- shouldContinue: hàm trả về false nếu cần dừng chờ
local function convertPollen(shouldContinue)
	local hive = getMyHive()
	if not hive then
		return false, "Không tìm thấy tổ ong của bạn"
	end

	local hiveCF = getPivot(hive)
	if not hiveCF or not tweenTo(hiveCF * CFrame.new(0, 4, 0)) then
		return false, "Di chuyển về tổ thất bại"
	end
	if not shouldContinue() then
		return false, "Đã dừng"
	end

	local remote = ReplicatedStorage:FindFirstChild(CONFIG.ConvertRemoteName, true)
	if not (remote and remote:IsA("RemoteEvent")) then
		return false, "Không thấy RemoteEvent " .. CONFIG.ConvertRemoteName
	end

	local okFire, errFire = pcall(function()
		remote:FireServer(CONFIG.ConvertArgument)
	end)
	if not okFire then
		return false, "Lỗi FireServer: " .. tostring(errFire)
	end

	local t0 = os.clock()
	while shouldContinue() do
		local p = readStats()
		if p == nil then
			return false, "Không đọc được CoreStats"
		end
		if p <= 0 then
			return true
		end
		if os.clock() - t0 > CONFIG.ConvertWaitTimeout then
			return false, "Quá thời gian chờ Pollen về 0"
		end
		task.wait(0.5)
	end
	return false, "Đã dừng"
end

-- ===== AUTO QUEST =====
-- TextLabel và các phần tử cha phải đang hiển thị
local function isShown(obj)
	local cur = obj
	while cur do
		if cur:IsA("GuiObject") and not cur.Visible then
			return false
		end
		if cur:IsA("LayerCollector") and not cur.Enabled then
			return false
		end
		cur = cur.Parent
	end
	return true
end

-- Tìm TextLabel dạng "X/Y" chưa hoàn thành trong PlayerGui
local function scanQuest()
	local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then return nil end
	for _, obj in ipairs(gui:GetDescendants()) do
		if obj:IsA("TextLabel") and obj.Text ~= "" and isShown(obj) then
			local cur, goal = obj.Text:match("(%d+)%s*/%s*(%d+)")
			if cur and goal and tonumber(cur) < tonumber(goal) then
				return obj.Text
			end
		end
	end
	return nil
end

-- Trả về: "zone"/"resource"/"unknown", giá trị
-- Tên bãi dài được so khớp trước để tránh khớp nhầm bãi có tên ngắn hơn
local function classifyQuest(text)
	local zones = getZoneList()
	table.sort(zones, function(a, b) return #a > #b end)
	for _, zName in ipairs(zones) do
		if text:find(zName, 1, true) then
			return "zone", zName
		end
	end
	for _, res in ipairs(RESOURCES) do
		if text:find(res, 1, true) then
			return "resource", res
		end
	end
	return "unknown", nil
end

-- Tắt riêng Auto Quest khi không xử lý được (không ảnh hưởng Auto Pollen)
local function disableAutoQuest(msg)
	state.autoQuest = false
	setToggle(toggleAutoQuest, false)
	notify("Auto Quest dừng", msg)
	setStatus(msg)
end

-- Quyết định bãi cần farm ở lượt này.
-- Trả về: tên bãi, hoặc nil + lý do + (true nếu lý do đã được thông báo)
local function resolveTarget()
	if state.autoQuest then
		local text = scanQuest()
		local questMsg
		if text then
			local kind, value = classifyQuest(text)
			if kind == "zone" then
				return value
			elseif kind == "resource" and RESOURCE_TO_ZONE[value] then
				return RESOURCE_TO_ZONE[value]
			end
			questMsg = "Nhiệm vụ cần xử lý thủ công: " .. text
		else
			questMsg = "Không có nhiệm vụ đang làm"
		end
		disableAutoQuest(questMsg)
		if not state.autoPollen then
			return nil, questMsg, true
		end
	end

	if state.autoPollen then
		if state.selectedZone then
			return state.selectedZone
		end
		return nil, "Chưa chọn bãi hoa hợp lệ", false
	end
	return nil, "Đã dừng", true
end

-- ===== THU HOẠCH =====
-- Nhặt token trong bán kính bãi, có giới hạn số lượng/thời gian mỗi lượt
local function collectInZone(zone, id)
	local center = getPivot(zone)
	local items = Workspace:FindFirstChild("Collectibles")
	if not (center and items) then return end

	local count, sinceTool = 0, 0
	local t0 = os.clock()

	for _, item in ipairs(items:GetChildren()) do
		if not (state.running and state.loopId == id) then return end
		if count >= CONFIG.MaxTokensPerPass or os.clock() - t0 > CONFIG.MaxPassTime then
			return
		end

		local pos = getPivot(item)
		if pos and (pos.Position - center.Position).Magnitude <= CONFIG.CollectRadius then
			if not tweenTo(CFrame.new(pos.Position + Vector3.new(0, 3, 0))) then
				return
			end
			count += 1
			sinceTool += 1
			if sinceTool >= CONFIG.UseToolEvery then
				useTool()
				sinceTool = 0
			end
			task.wait(0.15)
		end
	end
end

-- Dừng vòng lặp hiện tại. Không đụng tới cờ autoPollen/autoQuest.
-- skipNotify: bỏ qua thông báo nếu đã thông báo trước đó.
local function stopFarm(reason, skipNotify)
	state.running = false
	stopTween()
	setStatus(reason or "Đã dừng")
	if reason and not skipNotify then
		notify("Auto dừng", reason)
	end
end

local function isActive(id)
	return state.running and state.loopId == id
end

local function runFarmLoop(id)
	while isActive(id) do
		local p, cap = readStats()
		if p == nil then
			stopFarm("Không đọc được CoreStats")
			break
		end

		-- Đầy túi thì chuyển hóa
		if state.autoConvert and cap and cap > 0 and p >= cap then
			setStatus("Đầy túi, đang chuyển hóa...")
			local ok, err = convertPollen(function() return isActive(id) end)
			if not ok then
				if isActive(id) then
					stopFarm("Lỗi chuyển hóa: " .. tostring(err))
				end
				break
			end
			continue
		end

		local zoneName, reason, notified = resolveTarget()
		if not zoneName then
			if isActive(id) then
				stopFarm(reason, notified)
			end
			break
		end

		local zone = getZone(zoneName)
		local zoneCF = getPivot(zone)
		if not zoneCF then
			stopFarm("Không tìm thấy bãi: " .. tostring(zoneName))
			break
		end

		if not isActive(id) then break end
		setStatus("Đang farm: " .. zoneName)
		useTool()

		if not tweenTo(zoneCF * CFrame.new(0, 5, 0)) then
			if isActive(id) then
				stopFarm("Di chuyển bị gián đoạn (có thể do respawn)")
			end
			break
		end

		if not isActive(id) then break end
		collectInZone(zone, id)
		task.wait(0.2)
	end

	-- Chỉ đánh dấu dừng nếu vòng lặp này vẫn là vòng lặp hiện tại
	if state.loopId == id then
		state.running = false
	end
end

local function startFarm()
	if state.running then return end
	state.running = true
	state.loopId += 1
	local id = state.loopId
	task.spawn(runFarmLoop, id)
end

-- Tắt cả hai chế độ (dùng khi respawn)
local function turnOffAllFarm(msg)
	state.autoPollen = false
	state.autoQuest = false
	setToggle(toggleAutoPollen, false)
	setToggle(toggleAutoQuest, false)
	stopFarm(msg)
end

-- ===== TẢI FLUENT (pcall bảo vệ HttpGet / loadstring) =====
do
	local okHttp, src = pcall(function()
		return game:HttpGet(CONFIG.FluentUrl)
	end)
	if not okHttp or type(src) ~= "string" then
		warn("[Debug] Không tải được Fluent: " .. tostring(src))
		return
	end

	local okLoad, fn = pcall(loadstring, src)
	if not okLoad or not fn then
		warn("[Debug] loadstring thất bại: " .. tostring(fn))
		return
	end

	local okRun, lib = pcall(fn)
	if not okRun or type(lib) ~= "table" then
		warn("[Debug] Chạy Fluent thất bại: " .. tostring(lib))
		return
	end
	Fluent = lib
end

-- Chọn bãi mặc định là bãi đầu tiên (nếu có)
state.selectedZone = getZoneList()[1]

-- ===== GIAO DIỆN =====
Window = Fluent:CreateWindow({
	Title = "Playtest Debug",
	SubTitle = "Resource Sim",
	TabWidth = 160,
	Size = UDim2.fromOffset(520, 380),
	Acrylic = false,
	Theme = "Darker",
	MinimizeKey = Enum.KeyCode.RightShift,
})

local TabMove = Window:AddTab({ Title = "Di chuyển" })
local TabFarm = Window:AddTab({ Title = "Thu hoạch" })
local TabQuest = Window:AddTab({ Title = "Auto Quest" })

-- Tab Di chuyển
TabMove:AddToggle("Noclip", {
	Title = "Noclip",
	Default = false,
	Callback = function(v) setNoclip(v) end,
})

TabMove:AddSlider("Speed", {
	Title = "Tốc độ Tween",
	Description = "studs/giây",
	Default = CONFIG.DefaultSpeed,
	Min = 20,
	Max = 200,
	Rounding = 0,
	Callback = function(v) state.speed = v end,
})

TabMove:AddDropdown("ZoneDD", {
	Title = "Bãi hoa",
	Values = getZoneList(),
	Multi = false,
	Default = state.selectedZone,
	Callback = function(v) state.selectedZone = v end,
})

TabMove:AddButton({
	Title = "Bay tới bãi hoa",
	Callback = function()
		local cf = getPivot(getZone(state.selectedZone))
		if cf then
			teleportAsync(cf * CFrame.new(0, 5, 0))
		else
			notify("Lỗi", "Chưa chọn bãi hoa hợp lệ")
		end
	end,
})

TabMove:AddDropdown("ShopDD", {
	Title = "Cửa hàng",
	Values = SHOP_NAMES,
	Multi = false,
	Default = state.selectedShop,
	Callback = function(v) state.selectedShop = v end,
})

TabMove:AddButton({
	Title = "Bay tới cửa hàng",
	Callback = function()
		local cf = getShopCFrame(state.selectedShop)
		if cf then
			teleportAsync(cf * CFrame.new(0, 5, 0))
		else
			notify("Lỗi", "Không tìm thấy " .. tostring(state.selectedShop))
		end
	end,
})

TabMove:AddButton({
	Title = "Bay về tổ ong",
	Callback = function()
		local cf = getPivot(getMyHive())
		if cf then
			teleportAsync(cf * CFrame.new(0, 4, 0))
		else
			notify("Lỗi", "Không tìm thấy tổ ong của bạn")
		end
	end,
})

-- Tab Thu hoạch
toggleAutoPollen = TabFarm:AddToggle("AutoPollen", {
	Title = "Auto Pollen",
	Default = false,
	Callback = function(v)
		if v == state.autoPollen then return end
		state.autoPollen = v
		if v then
			startFarm()
		elseif not state.autoQuest then
			stopFarm("Đã tắt Auto Pollen")
		end
	end,
})

TabFarm:AddToggle("AutoConvert", {
	Title = "Auto Convert khi đầy túi",
	Default = false,
	Callback = function(v) state.autoConvert = v end,
})

TabFarm:AddButton({
	Title = "Chuyển hóa ngay",
	Callback = function()
		if isBusy() then
			notify("Đang bận", "Hãy tắt Auto trước khi chuyển hóa thủ công")
			return
		end
		state.busy = true
		task.spawn(function()
			local ok, err = convertPollen(function() return true end)
			state.busy = false
			if ok then
				notify("Chuyển hóa", "Hoàn tất")
			else
				notify("Chuyển hóa lỗi", tostring(err))
			end
		end)
	end,
})

-- Tab Auto Quest
statusPara = TabQuest:AddParagraph({
	Title = "Trạng thái",
	Content = "Chưa chạy",
})

toggleAutoQuest = TabQuest:AddToggle("AutoQuest", {
	Title = "Auto Quest (dựa theo TextLabel)",
	Default = false,
	Callback = function(v)
		if v == state.autoQuest then return end
		state.autoQuest = v
		if v then
			startFarm()
		elseif not state.autoPollen then
			stopFarm("Đã tắt Auto Quest")
		end
	end,
})

-- ===== NÚT NỔI (MOBILE) =====
-- Kéo thả được; nhấn (không kéo) để ẩn/hiện menu. Ưu tiên CoreGui, fallback PlayerGui.
local function createFloatingButton()
	local screen = Instance.new("ScreenGui")
	screen.Name = "DebugFloatToggle"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 999

	local parented = false
	pcall(function()
		screen.Parent = CoreGui
		parented = screen.Parent == CoreGui
	end)
	if not parented then
		screen.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end

	local btn = Instance.new("ImageButton")
	btn.Name = "ToggleButton"
	btn.Size = UDim2.fromOffset(52, 52)
	btn.Position = UDim2.new(1, -70, 0.5, 0)
	btn.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
	btn.BackgroundTransparency = 0.15
	btn.AutoButtonColor = false
	btn.Image = ""
	btn.Parent = screen

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = btn

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.Text = "DBG"
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(230, 230, 230)
	label.Parent = btn

	local dragging = false
	local moved = false
	local dragStart, startPos

	btn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = btn.Position
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local delta = input.Position - dragStart
		if delta.Magnitude > 6 then
			moved = true
		end
		btn.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if dragging then
			dragging = false
			if not moved then
				pcall(function() Window:Minimize() end)
			end
		end
	end)
end

pcall(createFloatingButton)

-- Dọn dẹp khi respawn: tween cũ đã hỏng, tắt farm để tránh chạy trên nhân vật mới
LocalPlayer.CharacterAdded:Connect(function()
	stopTween()
	if state.running or state.autoPollen or state.autoQuest then
		turnOffAllFarm("Nhân vật đã respawn, đã tắt farm")
	end
end)

notify("Debug sẵn sàng", "Nhấn RightShift hoặc nút DBG để ẩn/hiện menu")

--[[
HƯỚNG DẪN ĐIỀN TỌA ĐỘ SHOP:
1. Mở Command Bar trong Studio (View → Command Bar).
2. Chạy lệnh cho từng shop, ví dụ:
   print(workspace:FindFirstChild("Noob Shop", true):GetPivot())
3. Dán CFrame in ra vào SHOP_CFRAMES, ví dụ:
   ["Noob Shop"] = CFrame.new(10, 5, -20),
   (Nếu in ra CFrame.new(...) đầy đủ thì dán nguyên dòng đó.)
]]
