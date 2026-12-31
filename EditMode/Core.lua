if ElvUI then return end

local addonName, ns = ...

-- Edit Mode is only ever read and hooked, never called or written to. Anything an addon writes there
-- taints it, and Blizzard then gets blocked from moving action bars in combat. So links are saved
-- here, and frames are moved with the widget methods Edit Mode keeps as SetPointBase and
-- ClearAllPointsBase.

local next, format, Round = next, format, Round
local UIParent, InCombatLockdown, IsAltKeyDown = UIParent, InCombatLockdown, IsAltKeyDown
local Manager = EditModeManagerFrame

ns.frames = {} -- [name] = Edit Mode system frame

-- The active layout's data:
-- links[child name] = { parent = frame name, point, relativePoint, x, y }
-- positions[name] = { point, x, y }, for frames moved by this addon rather than by Edit Mode
local layout = { links = {}, positions = {} }
local activeStore, activeName
local snapshot -- copy of it to go back to if Edit Mode's unsaved changes are discarded; nil without any

function ns.GetLinks() return layout.links end

function ns.DisplayName(name)
	local frame = ns.frames[name]
	return frame and frame:GetSystemName() or name
end

function ns.CollectLinked(name, found)
	for child, link in next, layout.links do
		if link.parent == name and not found[child] then
			found[child] = true
			ns.CollectLinked(child, found)
		end
	end

	return found
end

function ns.IsLinked(name)
	for child, link in next, layout.links do
		if child == name or link.parent == name then return true end
	end

	return false
end

function ns.GetGroup(name)
	local root = name
	while layout.links[root] do root = layout.links[root].parent end

	return ns.CollectLinked(root, { [root] = true })
end

function ns.GetRoots()
	local roots = {}
	for _, link in next, layout.links do
		if not layout.links[link.parent] then roots[link.parent] = true end
	end

	return roots
end

-- All positions and offsets are in UIParent's scale; frames have scales of their own.
local function Scale(region)
	return region:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

local function RegionPoint(region, point)
	local x, y, width, height = region:GetRect()
	if not x then return end

	if point:find('RIGHT') then x = x + width elseif not point:find('LEFT') then x = x + width / 2 end
	if point:find('TOP') then y = y + height elseif not point:find('BOTTOM') then y = y + height / 2 end

	local scale = Scale(region)
	return x * scale, y * scale
end

-- Uses Edit Mode's selection box, since some frames are larger than what they show.
function ns.PointPosition(frame, point)
	local x, y = RegionPoint(frame.Selection, point)
	if x then return x, y end

	return RegionPoint(frame, point)
end

function ns.PointDistance(frame, parent, point, relativePoint)
	local x, y = ns.PointPosition(frame, point)
	local px, py = ns.PointPosition(parent, relativePoint)
	if x and px then return x - px, y - py end
end

local function CreateLink(frame, parent, point, relativePoint)
	local x, y = ns.PointDistance(frame, parent, point, relativePoint)
	if not x then return end

	return { parent = parent:GetName(), point = point, relativePoint = relativePoint, x = Round(x), y = Round(y) }
end

function ns.FacingPoints(frame, parent)
	local x, y = ns.PointPosition(frame, 'CENTER')
	local left, bottom = ns.PointPosition(parent, 'BOTTOMLEFT')
	local right, top = ns.PointPosition(parent, 'TOPRIGHT')

	if x and left then
		if y > top then return 'BOTTOM', 'TOP' end
		if y < bottom then return 'TOP', 'BOTTOM' end
		if x > right then return 'LEFT', 'RIGHT' end
		if x < left then return 'RIGHT', 'LEFT' end
	end

	return 'CENTER', 'CENTER'
end

local function Pin(frame, point, relativePoint, x, y)
	local scale = Scale(frame)
	frame:ClearAllPointsBase()
	frame:SetPointBase(point, UIParent, relativePoint, x / scale, y / scale)
end

-- Moves the frame so that the given point of its selection box ends up at x, y.
local function Place(frame, point, x, y)
	local shownX, shownY = ns.PointPosition(frame, point)
	local frameX, frameY = RegionPoint(frame, point)
	if frameX then Pin(frame, point, 'BOTTOMLEFT', x + frameX - shownX, y + frameY - shownY) end
end

local function SavePosition(frame)
	local x, y = RegionPoint(frame, 'CENTER')
	if not x then return end

	-- Measured from the nearest screen edges, so it holds when the resolution changes.
	local width, height = UIParent:GetSize()
	local point = y >= height / 2 and 'TOP' or 'BOTTOM'
	if x >= width * 2 / 3 then point = point..'RIGHT' elseif x <= width / 3 then point = point..'LEFT' end

	x, y = RegionPoint(frame, point)
	local screenX, screenY = RegionPoint(UIParent, point)
	layout.positions[frame:GetName()] = { point = point, x = x - screenX, y = y - screenY }
end

local function RestorePosition(name)
	local frame, position = ns.frames[name], layout.positions[name]
	if frame and position then Pin(frame, position.point, position.point, position.x, position.y) end
end

-- Edit Mode can have snapped the root to a frame that is linked, and placing that one would then
-- move the root away from its own group, or in circles if it is in the same group.
local function ReleaseRoot(root)
	local _, relativeTo = root:GetPoint()
	while relativeTo and relativeTo ~= UIParent do
		if layout.links[relativeTo:GetName() or ''] then
			SavePosition(root)
			RestorePosition(root:GetName())
			return
		end
		_, relativeTo = relativeTo:GetPoint()
	end
end

local function PlaceChildren(name)
	local parent = ns.frames[name]
	for child, link in next, layout.links do
		if link.parent == name then
			local frame = ns.frames[child]
			if frame and parent then
				local x, y = ns.PointPosition(parent, link.relativePoint)
				if x then Place(frame, link.point, x + link.x, y + link.y) end
			end
			PlaceChildren(child)
		end
	end
end

local queued, waitingForCombat
local dragged, draggedAlone

-- Children are placed on the screen instead of being anchored to their parent: Edit Mode anchors
-- some frames to each other by itself, and errors if that makes a circle with ours.
function ns.Apply()
	queued = false
	if dragged then return end
	if InCombatLockdown() then
		waitingForCombat = true
		return
	end

	for name in next, layout.positions do RestorePosition(name) end
	for name in next, ns.GetRoots() do
		if ns.frames[name] then ReleaseRoot(ns.frames[name]) end
		PlaceChildren(name)
	end

	ns.Refresh()
end

-- Waits a frame, because Edit Mode reads positions back right after setting them.
local function QueueApply()
	if queued or waitingForCombat or not (next(layout.links) or next(layout.positions)) then return end

	queued = true
	C_Timer.After(0, ns.Apply)
end

function ns.SetLink(name, point, relativePoint, parentName)
	local link = CreateLink(ns.frames[name], ns.frames[parentName], point, relativePoint)
	if not link then return end

	layout.links[name] = link
	layout.positions[name] = nil
	ns.Apply()
end

function ns.LinkTo(name, parentName)
	if name == parentName or ns.CollectLinked(name, {})[parentName] then
		print(format('|cff1784d1%s:|r %s is already linked to %s.', addonName, ns.DisplayName(parentName), ns.DisplayName(name)))
		return false
	end

	local point, relativePoint = ns.FacingPoints(ns.frames[name], ns.frames[parentName])
	ns.SetLink(name, point, relativePoint, parentName)
	return true
end

-- The root has no link of its own, so unlinking it breaks up the whole group.
function ns.Unlink(name)
	local names = layout.links[name] and { [name] = true } or ns.CollectLinked(name, {})
	for child in next, names do
		layout.links[child] = nil
		if ns.frames[child] then SavePosition(ns.frames[child]) end
	end
	ns.Apply()
end

function ns.ShiftLink(name, x, y)
	local link = layout.links[name]
	link.x, link.y = Round(link.x + x), Round(link.y + y)
	ns.Apply()
end

local function RefitLinks(name)
	for child, link in next, layout.links do
		if child == name or link.parent == name then
			local frame, parent = ns.frames[child], ns.frames[link.parent]
			layout.links[child] = frame and parent and CreateLink(frame, parent, link.point, link.relativePoint) or link
		end
	end
end

-- Runs after Edit Mode has moved the frame and saved its new position.
local function OnMoved(frame, alone)
	local name = frame:GetName()
	if InCombatLockdown() then
		QueueApply()
		return
	end

	local link = layout.links[name]
	if alone then RefitLinks(name) end

	if not link then
		layout.positions[name] = nil
	elseif not alone then
		local child = frame
		while link do
			local parent = ns.frames[link.parent]
			local x, y = ns.PointPosition(child, link.point)
			if not parent or not x then break end

			Place(parent, link.relativePoint, x - link.x, y - link.y)
			child, link = parent, layout.links[link.parent]
		end
		if child ~= frame then SavePosition(child) end
	end

	ns.Apply()
end

local function OnDragStart(frame)
	if not frame.isDragging or InCombatLockdown() then return end

	dragged, draggedAlone = frame, IsAltKeyDown()
	if draggedAlone then return end

	-- Hanging the group off the frame also keeps Edit Mode from snapping it to its own group.
	local x, y = RegionPoint(frame, 'BOTTOMLEFT')
	for name in next, ns.GetGroup(frame:GetName()) do
		local member = ns.frames[name]
		local memberX, memberY
		if member and member ~= frame then memberX, memberY = RegionPoint(member, 'BOTTOMLEFT') end
		if memberX then
			local scale = Scale(member)
			member:ClearAllPointsBase()
			member:SetPointBase('BOTTOMLEFT', frame, 'BOTTOMLEFT', (memberX - x) / scale, (memberY - y) / scale)
		end
	end
end

local function OnDragStop(frame)
	if frame ~= dragged then return end

	dragged = nil
	OnMoved(frame, draggedAlone)
end

local MOVEMENT_KEYS = { UP = true, DOWN = true, LEFT = true, RIGHT = true }

local function OnMovementKey(frame, key)
	if MOVEMENT_KEYS[key] and frame:CanBeMoved() then OnMoved(frame, IsAltKeyDown()) end
end

local function OnReset(frame)
	local name = frame:GetName()
	layout.links[name] = nil
	layout.positions[name] = nil
	ns.Apply()
end

local function RegisterFrame(frame)
	local name = frame:GetName()
	if not name or ns.frames[name] or not frame.SetPointBase or not frame.Selection then return end

	ns.frames[name] = frame
	hooksecurefunc(frame, 'SetPoint', QueueApply)
	hooksecurefunc(frame, 'OnDragStart', OnDragStart)
	hooksecurefunc(frame, 'OnDragStop', OnDragStop)
	hooksecurefunc(frame, 'ProcessMovementKey', OnMovementKey)
	hooksecurefunc(frame, 'ResetToDefaultPosition', OnReset)
	frame:HookScript('OnSizeChanged', QueueApply)
	ns.HookSelection(name, frame.Selection)
end

local function GetStore(layoutType)
	return layoutType == Enum.EditModeLayoutType.Character and iscAnchorCharDB or iscAnchorDB
end

local function LoadLayout()
	local info = Manager:GetActiveLayoutInfo()
	if not info or not info.layoutName then return end

	activeStore, activeName = GetStore(info.layoutType), info.layoutName
	layout = activeStore[activeName] or { links = {}, positions = {} }
	activeStore[activeName] = layout
	QueueApply()
	ns.Refresh()
end

local function RestoreSnapshot()
	if snapshot then activeStore[activeName] = snapshot end
	snapshot = nil
end

local function HookManager()
	hooksecurefunc(Manager, 'RegisterSystemFrame', function(_, frame) RegisterFrame(frame) end)

	-- Edit Mode reports a change before the hooks above act on it, so this is the state before it.
	hooksecurefunc(Manager, 'SetHasActiveChanges', function(_, active)
		if active and activeStore and not snapshot then snapshot = CopyTable(layout) end
	end)

	-- Also runs inside UpdateLayoutInfo, which still needs the snapshot. SaveLayouts itself is too
	-- late to hook: saving can close Edit Mode before it returns.
	hooksecurefunc(Manager, 'ClearActiveChangesFlags', function()
		if not Manager.layoutApplyInProgress then snapshot = nil end
	end)

	-- Runs when changes are reverted, Edit Mode closes and the layout switches.
	hooksecurefunc(Manager, 'UpdateLayoutInfo', function()
		dragged = nil
		RestoreSnapshot()
		LoadLayout()
	end)

	hooksecurefunc(Manager, 'RevertSystemChanges', function(_, frame)
		local name = frame:GetName()
		if not name or not snapshot then return end

		if not Manager:HasActiveChanges() then
			RestoreSnapshot()
			LoadLayout()
			return
		end

		local link, position = snapshot.links[name], snapshot.positions[name]
		if not (link and ns.CollectLinked(name, {})[link.parent]) then
			layout.links[name] = link and CopyTable(link)
		end
		layout.positions[name] = not layout.links[name] and position and CopyTable(position) or nil
		ns.Apply()
	end)

	-- Copied when the dialog opens, because creating the layout first reverts the current one.
	local copied, renamed
	hooksecurefunc(Manager, 'ShowNewLayoutDialog', function(_, info)
		info = info or Manager:GetActiveLayoutInfo()
		local source = GetStore(info.layoutType)[info.layoutName]
		copied = source and CopyTable(source)
	end)
	hooksecurefunc(Manager, 'MakeNewLayout', function(_, _, layoutType, name, isImported)
		if not name or name == '' then return end

		GetStore(layoutType)[name] = not isImported and copied or nil
		LoadLayout()
	end)

	hooksecurefunc(Manager, 'ShowRenameLayoutDialog', function(_, _, info) renamed = info.layoutName end)
	hooksecurefunc(Manager, 'RenameLayout', function(_, index)
		local info = Manager:GetLayouts()[index]
		if not info or not renamed or info.layoutName == renamed then return end

		local store = GetStore(info.layoutType)
		store[info.layoutName], store[renamed] = store[renamed], nil
		renamed = nil
		LoadLayout()
	end)
end

local events = CreateFrame('Frame')
events:RegisterEvent('ADDON_LOADED')
events:RegisterEvent('PLAYER_ENTERING_WORLD')
events:RegisterEvent('PLAYER_REGEN_ENABLED')
events:RegisterEvent('DISPLAY_SIZE_CHANGED')
events:RegisterEvent('UI_SCALE_CHANGED')
events:SetScript('OnEvent', function(_, event, name)
	if event == 'ADDON_LOADED' then
		if name ~= addonName then return end

		iscAnchorDB = iscAnchorDB or {}
		iscAnchorCharDB = iscAnchorCharDB or {}
		HookManager()
		for _, frame in next, Manager.registeredSystemFrames do RegisterFrame(frame) end
		ns.HookDialog()
		LoadLayout()
	elseif event ~= 'PLAYER_REGEN_ENABLED' then
		QueueApply()
	elseif waitingForCombat then
		waitingForCombat = false
		QueueApply()
	end
end)
