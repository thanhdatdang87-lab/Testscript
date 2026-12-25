-- LocalScript (StarterPlayerScripts) - Menu debug playtest
-- Yêu cầu: Game Settings → Security → Allow HTTP Requests = bật
-- Điền FIELD_DATA, SHOP_CFRAMES và MONSTER_RADIUS theo dữ liệu thật (xem hướng dẫn cuối file).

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
	BeeStatName = "Bees",                     -- tên IntValue số ong trong CoreStats
	DefaultSpeed = 65,                        -- studs/giây
	CollectRadius = 60,                       -- bán kính quanh tâm bãi để nhặt token
	TweenEnterDistance = 42,                  -- chỉ bay tween khi cách tâm bãi lớn hơn giá trị này
	ArriveTolerance = 20,                     -- sau khi bay tới, lệch tâm quá mức này coi như bị đẩy ra
	ConvertWaitTimeout = 30,                  -- giây tối đa chờ Pollen về 0
	PostConvertRest = 1.5,                    -- giây nghỉ ngắn sau khi chuyển hóa xong
	TweenExtraTime = 3,                       -- giây dự phòng thêm cho mỗi tween
	WalkExtraTime = 2,                        -- giây dự phòng thêm cho mỗi lần đi bộ
	StuckTime = 4,                            -- không di chuyển quá lâu (giây) thì coi là kẹt
	StuckLimit = 2,                           -- số lần kẹt trong một lượt trước khi bỏ cả bãi
	BlacklistTime = 120,                      -- giây blacklist bãi bị kẹt/rubberband
	MaxTokensPerPass = 15,                    -- số token tối đa nhặt mỗi lượt ở một bãi
	MaxPassTime = 8,                          -- giây tối đa cho mỗi lượt thu thập ở một bãi
	PatrolSteps = 3,                          -- số bước tuần tra liên tiếp không có token thì rời bãi
	PatrolSamples = 10,                       -- số điểm ứng viên khi tuần tra
	UseToolEvery = 3,                         -- cứ mỗi N token/bước thì gọi useTool() một lần
	QuestPollInterval = 5,                    -- giây giữa các lần quét quest khi chờ nhiệm vụ phấn hoa
	CameraHeight = 8,                         -- độ cao camera khi bay
	CameraDistance = 14,                      -- khoảng cách camera phía sau nhân vật
	CameraSettle = 0.3,                       -- giữ camera thêm sau khi tới nơi (giây)
	MonsterFolderName = "Monsters",           -- thư mục chứa quái trong workspace
	MonsterDangerRadius = 22,                 -- bán kính nguy hiểm mặc định của quái (studs)
	DangerPenalty = 500,                      -- điểm phạt khi chọn token/điểm nằm trong vùng nguy hiểm
	WaypointMargin = 5,                       -- khoảng đệm thêm khi lệch waypoint né quái
	SpamInterval = 0.15,                      -- giây giữa mỗi nhịp gặt (tool:Activate)
	HoldClickTime = 0.05,                     -- giây giữ nhấn khi bật giữ nhấn VirtualInput
}

-- Dữ liệu bãi: màu ưu thế (Red/Blue/White) và số ong yêu cầu để mở khóa.
-- TODO: điền số ong thật cho từng bãi. Bãi không có trong bảng không bị ràng buộc số ong.
local FIELD_DATA = {
	["Strawberry Field"]  = { Color = "Red",   RequiredBees = 0 },
	["Blue Flower Field"] = { Color = "Blue",  RequiredBees = 0 },
	["Pineapple Patch"]   = { Color = "White", RequiredBees = 0 },
}

-- Bán kính nguy hiểm riêng theo tên quái (ghi đè MonsterDangerRadius). TODO: điền theo game.
local MONSTER_RADIUS = {
	-- ["Bee"] = 18,
	-- ["Mantis"] = 24,
}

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

-- Từ khóa nhận diện nhiệm vụ thu thập phấn hoa và từ khóa loại trừ
local POLLEN_KEYS = { "pollen", "Pollen", "phấn hoa", "Phấn hoa", "phấn", "Phấn" }
local EXCLUDE_KEYS = {
	"upgrade", "level", "feed", "defeat", "boss", "token", "craft", "hatch", "egg", "monster", "kill",
	"nâng cấp", "cấp độ", "cho ăn", "dùng", "đánh", "tiêu diệt", "nhặt", "chế tạo", "ấp", "trứng", "quái",
}

local WAIT = "WAIT" -- tín hiệu: chưa có nhiệm vụ phấn hoa, chờ tiếp chứ không dừng script
local LOCK_NAME = "DebugCameraLock"

-- ===== TRẠNG THÁI =====
local Fluent -- gán sau khi tải thư viện
local Window
local statusPara
local toggleAutoPollen, toggleAutoQuest

local state = {
	noclip = false,
	speed = CONFIG.DefaultSpeed,
	autoPollen = false,       -- cờ riêng cho Auto Pollen
	autoConvert = false,
	autoQuest = false,        -- cờ riêng cho Auto Quest
	autoSpam = false,         -- Auto Đè/Bấm độc lập
	autoSpamWithFarm = false, -- tự bật Auto Đè/Bấm khi đang farm
	holdClick = false,        -- giữ nhấn bằng VirtualInputManager (best-effort)
	running = false,          -- vòng lặp farm đang chạy
	loopId = 0,               -- mã vòng lặp hiện tại, tránh hai vòng lặp chạy cùng lúc
	busy = false,             -- đang chuyển hóa thủ công
	blacklist = {},           -- bãi tạm thời bị loại: [tên bãi] = thời điểm hết hạn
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

local function getHumanoid()
	local c = getCharacter()
	return c and c:FindFirstChildOfClass("Humanoid")
end

-- Lấy CFrame an toàn từ Model hoặc BasePart
local function getPivot(inst)
	if not inst or not inst.Parent then return nil end
	if inst:IsA("Model") or inst:IsA("BasePart") then
		return inst:GetPivot()
	end
	return nil
end

-- Lấy kích thước an toàn từ Model hoặc BasePart
local function getExtents(inst)
	local ok, size = pcall(function()
		if inst:IsA("BasePart") then
			return inst.Size
		elseif inst:IsA("Model") then
			local _, s = inst:GetBoundingBox()
			return s
		end
		return nil
	end)
	return ok and size or nil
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

-- Vòng lặp farm id còn là vòng lặp hiện tại và đang chạy không
local function isActive(id)
	return state.running and state.loopId == id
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

-- ===== KHÓA CAMERA KHI BAY =====
local camLock = nil

-- Khôi phục camera (CameraType + CameraSubject), gỡ bind và kết nối (an toàn gọi nhiều lần)
local function endCameraLock()
	local lock = camLock
	camLock = nil
	if not lock then return end

	pcall(function()
		if lock.conn then lock.conn:Disconnect() end
	end)
	pcall(function()
		if lock.bound then RunService:UnbindFromRenderStep(LOCK_NAME) end
	end)
	pcall(function()
		local cam = lock.cam
		if not cam then return end
		cam.CameraType = lock.prevType or Enum.CameraType.Custom
		local hum = getHumanoid()
		if hum then
			cam.CameraSubject = hum
		elseif lock.prevSubject then
			cam.CameraSubject = lock.prevSubject
		end
	end)
end

-- Đặt camera đi theo sau nhân vật, nhìn về hướng bay
local function updateCam(lock)
	local cam = lock.cam
	local hrp = getHRP()
	if not hrp or not cam then return end

	local pos = hrp.Position
	local flat = Vector3.new(lock.target.X - pos.X, 0, lock.target.Z - pos.Z)
	if flat.Magnitude < 0.5 then
		flat = Vector3.new(0, 0, -1)
	end
	flat = flat.Unit
	local eye = pos + Vector3.new(0, CONFIG.CameraHeight, 0) - flat * CONFIG.CameraDistance
	cam.CFrame = CFrame.lookAt(eye, pos + Vector3.new(0, 2, 0))
end

-- Khóa camera: Scriptable + cập nhật ở RenderStepped + BindToRenderStep ưu tiên cao hơn Camera
local function beginCameraLock(targetPos)
	endCameraLock()
	pcall(function()
		local cam = Workspace.CurrentCamera
		if not cam then return end

		local lock = {
			cam = cam,
			prevType = cam.CameraType,
			prevSubject = cam.CameraSubject,
			target = targetPos,
			bound = false,
		}
		cam.CameraType = Enum.CameraType.Scriptable

		lock.conn = RunService.RenderStepped:Connect(function()
			pcall(updateCam, lock)
		end)

		RunService:BindToRenderStep(LOCK_NAME, Enum.RenderPriority.Camera.Value + 1, function()
			pcall(updateCam, lock)
		end)
		lock.bound = true

		camLock = lock
	end)
end

-- ===== TWEEN DI CHUYỂN =====
local function stopTween()
	local tw = state.currentTween
	state.currentTween = nil
	if tw then
		pcall(function() tw:Cancel() end)
	end
	endCameraLock()
end

-- Bay mượt tới targetCF, giữ camera trong suốt quá trình bay.
-- Trả về true nếu tới nơi hoặc bị hủy chủ động, false nếu không có nhân vật/quá thời gian.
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
	beginCameraLock(targetCF.Position)

	local finished = false
	local conn = tw.Completed:Connect(function()
		finished = true
	end)
	tw:Play()

	-- Chờ có giới hạn: tránh treo nếu HRP bị hủy (respawn) hoặc Completed không bắn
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
		endCameraLock()
		return false
	end

	-- Giữ camera thêm một nhịp sau khi tới nơi rồi mới trả lại
	if CONFIG.CameraSettle > 0 then
		task.wait(CONFIG.CameraSettle)
	end
	endCameraLock()
	return true
end

-- ===== QUÁI VÀ ĐƯỜNG ĐI AN TOÀN =====
-- Trả về danh sách quái sống: { pos = Vector3, radius = number }
local function getMonsterList()
	local list = {}
	local folder = Workspace:FindFirstChild(CONFIG.MonsterFolderName)
	if not folder then return list end

	for _, m in ipairs(folder:GetChildren()) do
		local ok, pos = pcall(function()
			local hum = m:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health <= 0 then return nil end
			local root = m:FindFirstChild("HumanoidRootPart")
			if root then return root.Position end
			if m:IsA("BasePart") then return m.Position end
			if m:IsA("Model") then return m:GetPivot().Position end
			return nil
		end)
		if ok and pos then
			table.insert(list, {
				pos = pos,
				radius = MONSTER_RADIUS[m.Name] or CONFIG.MonsterDangerRadius,
			})
		end
	end
	return list
end

-- Khoảng cách nhỏ nhất từ điểm tới quái gần nhất (math.huge nếu không có quái)
local function nearestMonsterDist(pos, monsters)
	local best = math.huge
	for _, m in ipairs(monsters) do
		local d = (pos - m.pos).Magnitude
		if d < best then best = d end
	end
	return best
end

-- Điểm trên đoạn a→b gần p nhất
local function closestOnSegment(a, b, p)
	local ab = b - a
	local len2 = ab:Dot(ab)
	if len2 < 1e-3 then return a end
	local t = math.clamp((p - a):Dot(ab) / len2, 0, 1)
	return a + ab * t
end

-- Nếu đường thẳng from→to đi qua vùng nguy hiểm của quái, trả về 1 waypoint lệch sang bên an toàn.
-- Trả về nil nếu đường đi an toàn.
local function routeWaypoint(fromPos, toPos, monsters)
	local dir = toPos - fromPos
	for _, m in ipairs(monsters) do
		local cp = closestOnSegment(fromPos, toPos, m.pos)
		if (cp - m.pos).Magnitude < m.radius then
			local away = Vector3.new(cp.X - m.pos.X, 0, cp.Z - m.pos.Z)
			if away.Magnitude < 0.1 then
				-- Đường đi đi thẳng qua tâm quái: lệch theo phương vuông góc
				away = Vector3.new(-dir.Z, 0, dir.X)
			end
			if away.Magnitude < 0.1 then
				away = Vector3.new(1, 0, 0)
			end
			away = away.Unit
			local wp = m.pos + away * (m.radius + CONFIG.WaypointMargin)
			return Vector3.new(wp.X, toPos.Y, wp.Z)
		end
	end
	return nil
end

-- Bay tới cf, tự chèn waypoint nếu đường thẳng đi qua vùng nguy hiểm của quái
local function travelTo(cf)
	local hrp = getHRP()
	if not hrp or not cf then return false end

	local monsters = getMonsterList()
	local wp = routeWaypoint(hrp.Position, cf.Position, monsters)
	if wp then
		if not tweenTo(CFrame.new(wp)) then
			return false
		end
	end
	return tweenTo(cf)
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
		local ok, err = pcall(travelTo, cf)
		if not ok then
			endCameraLock()
			notify("Lỗi bay", tostring(err))
		end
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

-- Túi đã đầy và Auto Convert đang bật
local function isPollenFull()
	if not state.autoConvert then return false end
	local p, cap = readStats()
	return p ~= nil and cap ~= nil and cap > 0 and p >= cap
end

-- Đọc số ong từ CoreStats; trả về nil nếu không có
local function getBeeCount()
	local cs = LocalPlayer:FindFirstChild("CoreStats")
	local v = cs and cs:FindFirstChild(CONFIG.BeeStatName)
	return v and v.Value or nil
end

-- ===== KIỂM TRA BÃI =====
local function blacklistZone(name)
	state.blacklist[name] = os.clock() + CONFIG.BlacklistTime
end

local function isBlacklisted(name)
	local expire = state.blacklist[name]
	if expire and os.clock() < expire then
		return true
	end
	state.blacklist[name] = nil
	return false
end

-- Bãi khả dụng: tồn tại, có pivot/kích thước hợp lệ, không bị blacklist,
-- và (khi chưa bật Noclip) đủ số ong mở khóa
local function isZoneFarmable(name)
	local zone = getZone(name)
	if not zone then return false end
	if isBlacklisted(name) then return false end
	if not getPivot(zone) then return false end

	local size = getExtents(zone)
	if not size or size.Magnitude <= 0 then return false end

	if not state.noclip then
		local data = FIELD_DATA[name]
		if data and (data.RequiredBees or 0) > 0 then
			local bees = getBeeCount()
			if bees and bees < data.RequiredBees then
				return false
			end
		end
	end
	return true
end

-- Chọn bãi khả dụng tốt nhất theo màu ưu thế (Red/Blue/White/Any)
local function chooseBestZone(wantColor, exclude)
	local best, bestScore = nil, -1
	for _, name in ipairs(getZoneList()) do
		if name ~= exclude and isZoneFarmable(name) then
			local data = FIELD_DATA[name]
			local score = 0
			if wantColor ~= "Any" and data and data.Color == wantColor then
				score += 10
			end
			if score > bestScore then
				best, bestScore = name, score
			end
		end
	end
	return best
end

-- ===== AUTO ĐÈ/BẤM GẶT =====
-- Nhấn giữ một nhịp bằng VirtualInputManager ở giữa màn hình (best-effort, bọc pcall)
local function holdClickOnce()
	pcall(function()
		local vim = game:GetService("VirtualInputManager")
		local cam = Workspace.CurrentCamera
		if not cam then return end
		local center = cam.ViewportSize / 2
		vim:SendMouseButtonEvent(center.X, center.Y, 0, true, game, 0)
		task.wait(CONFIG.HoldClickTime)
		vim:SendMouseButtonEvent(center.X, center.Y, 0, false, game, 0)
	end)
end

-- Vòng lặp nền: khi được bật, gọi tool:Activate() đều đặn (không phụ thuộc vòng farm)
task.spawn(function()
	while true do
		local active = state.autoSpam or (state.autoSpamWithFarm and state.running)
		if active then
			useTool()
			if state.holdClick then
				holdClickOnce()
			end
		end
		task.wait(CONFIG.SpamInterval)
	end
end)

-- ===== CHUYỂN HÓA =====
-- Chuyển hóa: bay về tổ, gửi remote (pcall), chờ Pollen về 0
-- shouldContinue: hàm trả về false nếu cần dừng chờ
local function convertPollen(shouldContinue)
	local hive = getMyHive()
	if not hive then
		return false, "Không tìm thấy tổ ong của bạn"
	end

	local hiveCF = getPivot(hive)
	if not hiveCF or not travelTo(hiveCF * CFrame.new(0, 4, 0)) then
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

-- Gộp text của label với các label anh em để lấy đủ ngữ cảnh nhiệm vụ
local function getContextText(obj)
	local parts = { obj.Text }
	local parent = obj.Parent
	if parent then
		for _, sib in ipairs(parent:GetChildren()) do
			if sib:IsA("TextLabel") and sib ~= obj and sib.Text ~= "" then
				table.insert(parts, sib.Text)
			end
		end
	end
	return table.concat(parts, " ")
end

local function containsAny(text, keys)
	local lower = text:lower()
	for _, k in ipairs(keys) do
		if lower:find(k, 1, true) or text:find(k, 1, true) then
			return true
		end
	end
	return false
end

-- Chỉ nhận nhiệm vụ thu thập phấn hoa; loại các nhiệm vụ đặc thù khác
local function isPollenQuest(ctx)
	return containsAny(ctx, POLLEN_KEYS) and not containsAny(ctx, EXCLUDE_KEYS)
end

-- Nhận diện màu phấn yêu cầu: Red/Blue/White, mặc định Any
local function detectColor(ctx)
	if containsAny(ctx, { "red", "đỏ" }) then return "Red" end
	if containsAny(ctx, { "blue", "xanh dương" }) then return "Blue" end
	if containsAny(ctx, { "white", "trắng" }) then return "White" end
	return "Any"
end

-- Trả về: "zone", tên bãi (nếu quest nêu rõ bãi) hoặc "color", nil
-- Tên bãi dài được so khớp trước để tránh khớp nhầm bãi có tên ngắn hơn
local function classifyQuest(text)
	local zones = getZoneList()
	table.sort(zones, function(a, b) return #a > #b end)
	for _, zName in ipairs(zones) do
		if text:find(zName, 1, true) then
			return "zone", zName
		end
	end
	return "color", nil
end

-- Quét các nhiệm vụ đang có tiến độ X/Y chưa xong.
-- Trả về: danh sách ngữ cảnh nhiệm vụ phấn hoa, và có tiến độ nào đang hiển thị hay không.
-- Nhiệm vụ không phải phấn hoa bị bỏ qua im lặng.
local function scanQuests()
	local results, anyProgress = {}, false
	local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then return results, false end

	for _, obj in ipairs(gui:GetDescendants()) do
		if obj:IsA("TextLabel") and obj.Text ~= "" and isShown(obj) then
			local cur, goal = obj.Text:match("(%d+)%s*/%s*(%d+)")
			if cur and goal and tonumber(cur) < tonumber(goal) then
				anyProgress = true
				local ctx = getContextText(obj)
				if isPollenQuest(ctx) then
					table.insert(results, ctx)
				end
			end
		end
	end
	return results, anyProgress
end

-- Tắt riêng Auto Quest (không ảnh hưởng Auto Pollen)
local function disableAutoQuest(msg)
	state.autoQuest = false
	setToggle(toggleAutoQuest, false)
	notify("Auto Quest dừng", msg)
	setStatus(msg)
end

-- Quyết định bãi cần farm ở lượt này.
-- Trả về: tên bãi; hoặc nil + lý do (WAIT = chờ tiếp) + có đã thông báo hay chưa.
local function resolveTarget()
	if state.autoQuest then
		local quests, anyProgress = scanQuests()
		if #quests > 0 then
			local q = quests[1]
			local kind, zoneName = classifyQuest(q)
			if kind == "zone" and isZoneFarmable(zoneName) then
				return zoneName
			end
			local target = chooseBestZone(detectColor(q))
			if target then
				return target
			end
			setStatus("Nhiệm vụ phấn hoa: chưa có bãi khả dụng")
		elseif not anyProgress then
			disableAutoQuest("Không có nhiệm vụ đang làm")
			if not state.autoPollen then
				return nil, "Auto Quest đã dừng", true
			end
		end
	end

	if state.autoPollen then
		local selected = state.selectedZone
		if selected and isZoneFarmable(selected) then
			return selected
		end
		local fallback = chooseBestZone("Any", selected)
		if fallback then
			setStatus("Bãi đã chọn không khả dụng, chuyển sang " .. fallback)
			return fallback
		end
		return nil, "Không có bãi nào khả dụng", false
	end

	if state.autoQuest then
		return nil, WAIT, false
	end
	return nil, "Đã dừng", true
end

-- ===== THU HOẠCH =====
-- Đi bộ tới pos bằng Humanoid:MoveTo (không dịch chuyển tức thời).
-- Trả về "ok", "fail" (không tới được/quá thời gian) hoặc "stuck" (không di chuyển được).
local function walkTo(pos, id)
	local hum = getHumanoid()
	local hrp = getHRP()
	if not hum or not hrp then return "fail" end

	local finished, reached = false, false
	local conn = hum.MoveToFinished:Connect(function(r)
		finished = true
		reached = r
	end)
	hum:MoveTo(pos)

	local dist = (hrp.Position - pos).Magnitude
	local speed = math.max(hum.WalkSpeed, 1)
	local timeout = dist / speed + CONFIG.WalkExtraTime

	local lastPos = hrp.Position
	local lastMove = os.clock()
	local t0 = os.clock()
	local result = "fail"

	while not finished do
		if not isActive(id) or not hrp.Parent then break end
		if os.clock() - t0 > timeout then break end

		if (hrp.Position - lastPos).Magnitude > 2 then
			lastPos = hrp.Position
			lastMove = os.clock()
		elseif os.clock() - lastMove > CONFIG.StuckTime then
			result = "stuck"
			break
		end
		task.wait(0.1)
	end

	conn:Disconnect()
	if finished and reached then
		result = "ok"
	end
	return result
end

-- Chọn token tốt nhất: gần nhân vật, và bị phạt nặng nếu nằm trong vùng nguy hiểm của quái
local function pickToken(items, center, tried, monsters, hrpPos)
	if not items then return nil, nil end
	local best, bestPos, bestScore = nil, nil, -math.huge
	for _, item in ipairs(items:GetChildren()) do
		if item.Parent and not tried[item] then
			local pos = getPivot(item)
			if pos and (pos.Position - center).Magnitude <= CONFIG.CollectRadius then
				local score = -(pos.Position - hrpPos).Magnitude
				if nearestMonsterDist(pos.Position, monsters) < CONFIG.MonsterDangerRadius then
					score -= CONFIG.DangerPenalty
				end
				if score > bestScore then
					best, bestPos, bestScore = item, pos.Position, score
				end
			end
		end
	end
	return best, bestPos
end

-- Chọn điểm tuần tra trong lõi bãi: xa quái, gần nhân vật, tránh vùng nguy hiểm
local function pickPatrolPoint(center, monsters, hrpPos)
	local best, bestScore = nil, -math.huge
	for _ = 1, CONFIG.PatrolSamples do
		local angle = math.random() * math.pi * 2
		local r = math.random() * CONFIG.CollectRadius * 0.6
		local p = center + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
		local score = math.min(nearestMonsterDist(p, monsters), 60) - (p - hrpPos).Magnitude * 0.1
		if nearestMonsterDist(p, monsters) < CONFIG.MonsterDangerRadius then
			score -= CONFIG.DangerPenalty
		end
		if score > bestScore then
			best, bestScore = p, score
		end
	end
	return best
end

-- Đi tới target, tự đi vòng qua waypoint nếu đường đi cắt vùng nguy hiểm
local function walkSafe(target, id, monsters)
	local hrp = getHRP()
	if not hrp then return "fail" end
	local wp = routeWaypoint(hrp.Position, target, monsters)
	if wp then
		local r = walkTo(wp, id)
		if r ~= "ok" then return r end
	end
	return walkTo(target, id)
end

-- Gom token trong bãi, tránh quái, tuần tra nhẹ khi hết token.
-- Trả về "ok" (kết thúc lượt bình thường) hoặc "stuck" (bãi có vấn đề, nên blacklist).
local function collectInZone(zone, id)
	local center = getPivot(zone)
	if not center then return "ok" end

	local items = Workspace:FindFirstChild("Collectibles")
	local centerPos = center.Position
	local maxRange = CONFIG.CollectRadius * 1.5 + 10

	local tried = {}
	local count, sinceTool, idle, stuckCount = 0, 0, 0, 0
	local t0 = os.clock()

	while isActive(id) do
		if count >= CONFIG.MaxTokensPerPass or os.clock() - t0 > CONFIG.MaxPassTime then
			return "ok"
		end
		-- Túi đầy và đang bật Auto Convert: kết thúc lượt để chuyển hóa
		if isPollenFull() then
			return "ok"
		end

		local hrp = getHRP()
		if not hrp then return "ok" end
		-- Bị kéo ra xa bãi (rubberband): bỏ cả bãi
		if (hrp.Position - centerPos).Magnitude > maxRange then
			return "stuck"
		end

		local monsters = getMonsterList()
		local item, pos = pickToken(items, centerPos, tried, monsters, hrp.Position)
		local target
		if item then
			tried[item] = true
			idle = 0
			target = pos
		else
			idle += 1
			if idle > CONFIG.PatrolSteps then
				return "ok"
			end
			target = pickPatrolPoint(centerPos, monsters, hrp.Position)
			if not target then return "ok" end
		end

		local res = walkSafe(target, id, monsters)
		if res == "stuck" then
			stuckCount += 1
			if stuckCount >= CONFIG.StuckLimit then
				return "stuck"
			end
		elseif res == "ok" and item then
			count += 1
		end

		sinceTool += 1
		if sinceTool >= CONFIG.UseToolEvery then
			useTool()
			sinceTool = 0
		end
		task.wait(0.1)
	end
	return "ok"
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

local function runFarmLoop(id)
	while isActive(id) do
		local p, cap = readStats()
		if p == nil then
			stopFarm("Không đọc được CoreStats")
			break
		end

		-- Đầy túi (kể cả khi vừa bật Auto Convert giữa chừng): chuyển hóa rồi nghỉ ngắn
		if state.autoConvert and cap and cap > 0 and p >= cap then
			setStatus("Đầy túi, đang chuyển hóa...")
			local ok, err = convertPollen(function() return isActive(id) end)
			if not ok then
				if isActive(id) then
					stopFarm("Lỗi chuyển hóa: " .. tostring(err))
				end
				break
			end

			-- Nghỉ ngắn để game cập nhật trạng thái, rồi kiểm tra lại cờ trước khi farm tiếp
			setStatus("Đã chuyển hóa, nghỉ ngắn...")
			local t = os.clock()
			while isActive(id) and os.clock() - t < CONFIG.PostConvertRest do
				task.wait(0.1)
			end
			if not isActive(id) then break end
			if not (state.autoPollen or state.autoQuest) then
				stopFarm("Đã dừng farm")
				break
			end
			continue
		end

		local zoneName, reason, notified = resolveTarget()
		if not zoneName then
			if reason == WAIT then
				setStatus("Đang chờ nhiệm vụ phấn hoa...")
				task.wait(CONFIG.QuestPollInterval)
				continue
			end
			if isActive(id) then
				stopFarm(reason, notified)
			end
			break
		end

		local zone = getZone(zoneName)
		local center = getPivot(zone)
		if not center then
			blacklistZone(zoneName)
			task.wait(0.5)
			continue
		end

		if not isActive(id) then break end
		setStatus("Đang farm: " .. zoneName)
		useTool()

		local hrp = getHRP()
		if not hrp then
			if isActive(id) then
				stopFarm("Chưa có nhân vật")
			end
			break
		end

		-- Chỉ bay tween khi còn xa tâm bãi; đã gần thì đi bộ
		if (hrp.Position - center.Position).Magnitude > CONFIG.TweenEnterDistance then
			if not travelTo(center * CFrame.new(0, 5, 0)) then
				if isActive(id) then
					stopFarm("Di chuyển bị gián đoạn (có thể do respawn)")
				end
				break
			end
			if not isActive(id) then break end

			-- Bị rubberband/đẩy ra khỏi bãi: blacklist và chuyển bãi khác
			hrp = getHRP()
			if hrp and (hrp.Position - center.Position).Magnitude > CONFIG.ArriveTolerance then
				blacklistZone(zoneName)
				setStatus("Bị đẩy ra khỏi " .. zoneName .. ", chuyển bãi khác")
				continue
			end
		end

		if not isActive(id) then break end
		local result = collectInZone(zone, id)
		if result == "stuck" and isActive(id) then
			blacklistZone(zoneName)
			setStatus("Bãi " .. zoneName .. " bị kẹt, chuyển bãi khác")
		end
		task.wait(0.2)
	end

	-- Chỉ đánh dấu dừng nếu vòng lặp này vẫn là vòng lặp hiện tại
	if state.loopId == id then
		state.running = false
	end
end

-- Chạy vòng lặp được bọc pcall: lỗi nội bộ không làm kẹt trạng thái running
local function startFarm()
	if state.running then return end
	state.running = true
	state.loopId += 1
	local id = state.loopId

	task.spawn(function()
		local ok, err = pcall(runFarmLoop, id)
		if not ok then
			warn("[Debug] Lỗi vòng lặp farm: " .. tostring(err))
			if state.loopId == id then
				state.running = false
				stopTween()
				endCameraLock()
				setStatus("Lỗi nội bộ, đã dừng farm")
				notify("Auto dừng", "Lỗi nội bộ: " .. tostring(err))
			end
		end
	end)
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

TabFarm:AddToggle("AutoSpam", {
	Title = "Auto Đè/Bấm gặt (độc lập)",
	Default = false,
	Callback = function(v) state.autoSpam = v end,
})

TabFarm:AddToggle("AutoSpamWithFarm", {
	Title = "Tự bật Auto Đè/Bấm khi farm",
	Default = false,
	Callback = function(v) state.autoSpamWithFarm = v end,
})

TabFarm:AddToggle("HoldClick", {
	Title = "Giữ nhấn VirtualInput (thử nghiệm)",
	Default = false,
	Callback = function(v) state.holdClick = v end,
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
			local ok, res, err = pcall(convertPollen, function() return true end)
			state.busy = false
			endCameraLock()
			if not ok then
				notify("Chuyển hóa lỗi", tostring(res))
			elseif res then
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
	Title = "Auto Quest (chỉ nhiệm vụ phấn hoa)",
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

-- Dọn dẹp khi respawn: tween cũ đã hỏng, khôi phục camera, tắt farm
LocalPlayer.CharacterAdded:Connect(function()
	stopTween()
	if state.running or state.autoPollen or state.autoQuest then
		turnOffAllFarm("Nhân vật đã respawn, đã tắt farm")
	end
end)

notify("Debug sẵn sàng", "Nhấn RightShift hoặc nút DBG để ẩn/hiện menu")

--[[
HƯỚNG DẪN ĐIỀN DỮ LIỆU:
1. Tọa độ shop: mở Command Bar trong Studio (View → Command Bar) và chạy, ví dụ:
   print(workspace:FindFirstChild("Noob Shop", true):GetPivot())
   Dán kết quả vào SHOP_CFRAMES, ví dụ: ["Noob Shop"] = CFrame.new(10, 5, -20),
2. FIELD_DATA: điền RequiredBees (số ong mở khóa) đúng với game. Nếu CoreStats
   không có IntValue số ong tên "Bees", sửa CONFIG.BeeStatName cho khớp.
3. MONSTER_RADIUS: nếu quái có bán kính nguy hiểm khác nhau, thêm vào bảng theo
   đúng tên Model (ví dụ ["Mantis"] = 24). Quái phải nằm trong workspace.Monsters
   và có HumanoidRootPart hoặc là BasePart/Model.
4. Bãi phải là Model hoặc BasePart có kích thước hợp lệ trong FlowerZones.
5. Auto Đè/Bấm và "Giữ nhấn VirtualInput" là best-effort: tool:Activate() ổn định hơn,
   còn VirtualInputManager có thể không hoạt động trên mobile tùy executor.
]]
