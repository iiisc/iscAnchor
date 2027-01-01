local addonName, ns = ...

-- Edit Mode is only ever read and hooked, apart from enabling two buttons. Any value an addon sets there
-- taints it, and Blizzard then gets blocked from moving action bars in combat. So links are saved
-- here, and frames are moved with the widget methods Edit Mode keeps as SetPointBase and
-- ClearAllPointsBase.

local next, format, Round = next, format, Round
local UIParent, InCombatLockdown, IsAltKeyDown = UIParent, InCombatLockdown, IsAltKeyDown
local Manager = EditModeManagerFrame
local E = ElvUI and ElvUI[1]

ns.frames = {} -- [name] = Edit Mode system frame

-- The active layout's data:
-- links[child name] = { parent = frame name, point, relativePoint, x, y }
-- positions[name] = { point, x, y }, for frames moved by this addon rather than by Edit Mode
-- sizes[name] = { width, height } of linked frames as Edit Mode shows them
local layout = { links = {}, positions = {}, sizes = {} }
local activeStore, activeName
local snapshot -- copy of it to go back to if unsaved changes are discarded; nil without any
local editModeChanged -- whether Edit Mode has unsaved changes of its own, besides those made in the panel

function ns.GetLinks() return layout.links end

function ns.DisplayName(name)
	local frame = ns.frames[name]
	return frame and frame:GetSystemName() or name
end

-- ElvUI anchors the Blizzard frames it has movers for (chat, minimap, objectives) to its own
-- holders or movers, and puts them back whenever they move. Moving those here as well would be a
-- tug of war.
local function IsPlacedByElvUI(frame)
	if not E then return false end

	local _, region = frame:GetPoint()
	return DoesAncestryInclude(E.UIParent, region) or DoesAncestryInclude(frame.mover, region)
end
ns.IsPlacedByElvUI = IsPlacedByElvUI

function ns.CanLink(name)
	local frame = ns.frames[name]
	frame = frame and frame.heldFrame or frame
	if not frame or IsPlacedByElvUI(frame) then return false end

	return not (E and DoesAncestryInclude(E.HiddenFrame, frame)) -- where ElvUI puts the frames it replaces
end

function ns.IsMoved(name)
	return layout.links[name] ~= nil or layout.positions[name] ~= nil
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

local function GetRoot(name)
	while layout.links[name] do name = layout.links[name].parent end
	return name
end

function ns.GetGroup(name)
	local root = GetRoot(name)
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
ns.Scale = Scale

-- How far across and up a region the point is, from 0 to 1.
local function PointFractions(point)
	return point:find('LEFT') and 0 or point:find('RIGHT') and 1 or 0.5,
		point:find('BOTTOM') and 0 or point:find('TOP') and 1 or 0.5
end

local function RegionPoint(region, point)
	local x, y, width, height = region:GetRect()
	if not x then return end

	local across, up = PointFractions(point)
	local scale = Scale(region)
	return (x + width * across) * scale, (y + height * up) * scale
end

local function IsShownInEditMode(frame)
	return Manager:IsEditModeActive() and frame.Selection:IsShown()
end

local function SaveSize(name)
	local frame = ns.frames[name]
	if frame and IsShownInEditMode(frame) then
		local width, height = frame:GetSize()
		layout.sizes[name] = { width = width, height = height }
	end
end

-- Uses Edit Mode's selection box, since some frames are larger than what they show.
-- Outside Edit Mode this is where the point would be at the size the frame has there: the party
-- frame shrinks to nothing without a party, and would pull everything linked to it along.
function ns.PointPosition(frame, point)
	local x, y = RegionPoint(frame.Selection, point)
	if not x then x, y = RegionPoint(frame, point) end

	local size, anchor = layout.sizes[frame:GetName()], frame:GetPoint()
	if x and size and anchor and not IsShownInEditMode(frame) then
		local across, up = PointFractions(point)
		local anchorAcross, anchorUp = PointFractions(anchor)
		local width, height = frame:GetSize()
		local scale = Scale(frame)
		x = x + (size.width - width) * (across - anchorAcross) * scale
		y = y + (size.height - height) * (up - anchorUp) * scale
	end

	return x, y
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
	if IsPlacedByElvUI(frame) then return end

	local scale = Scale(frame)
	frame:ClearAllPointsBase()
	frame:SetPointBase(point, UIParent, relativePoint, x / scale, y / scale)
end

-- The corner that has to stay put when the frame's members come and go, for the frames that have one.
local function FixedCorner(frame)
	return frame.alwaysUseTopLeftAnchor and 'TOPLEFT' or frame.alwaysUseTopRightAnchor and 'TOPRIGHT'
end

-- Moves the frame so that the given point of its selection box ends up at x, y.
local function Place(frame, point, x, y)
	local shownX, shownY = ns.PointPosition(frame, point)
	local anchor = FixedCorner(frame) or point
	local frameX, frameY = RegionPoint(frame, anchor)
	if frameX then Pin(frame, anchor, 'BOTTOMLEFT', x + frameX - shownX, y + frameY - shownY) end
end

local function SavePosition(frame)
	local x, y = RegionPoint(frame, 'CENTER')
	if not x then return end

	-- Measured from the nearest screen edges, so it holds when the resolution changes.
	local width, height = UIParent:GetSize()
	local point = FixedCorner(frame)
	if not point then
		point = y >= height / 2 and 'TOP' or 'BOTTOM'
		if x >= width * 2 / 3 then point = point..'RIGHT' elseif x <= width / 3 then point = point..'LEFT' end
	end

	x, y = RegionPoint(frame, point)
	local screenX, screenY = RegionPoint(UIParent, point)
	layout.positions[frame:GetName()] = { point = point, x = x - screenX, y = y - screenY }
end

local function RestorePosition(name)
	local frame, position = ns.frames[name], layout.positions[name]
	if frame and position then Pin(frame, position.point, position.point, position.x, position.y) end
end

function ns.PinInPlace(frame)
	SavePosition(frame)
	RestorePosition(frame:GetName())
end

-- Edit Mode can have snapped the root to a frame that is linked, and placing that one would then
-- move the root away from its own group, or in circles if it is in the same group.
local function ReleaseRoot(root)
	local _, relativeTo = root:GetPoint()
	while relativeTo and relativeTo ~= UIParent do
		if layout.links[relativeTo:GetName() or ''] then
			ns.PinInPlace(root)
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
		ns.HoldTargets()
		return
	end

	for child, link in next, layout.links do
		SaveSize(child)
		SaveSize(link.parent)
	end
	ns.ReleaseTargets()
	for name in next, layout.positions do RestorePosition(name) end
	for name in next, ns.GetRoots() do
		if ns.frames[name] then ReleaseRoot(ns.frames[name]) end
		PlaceChildren(name)
	end
	ns.HoldTargets()

	ns.Refresh()
end

-- Waits a frame, because Edit Mode reads positions back right after setting them.
local function QueueApply()
	if queued then return end

	queued = true
	C_Timer.After(0, ns.Apply)
end

local function TakeSnapshot()
	if activeStore and not snapshot then snapshot = CopyTable(layout) end
end

-- Edit Mode doesn't know about changes made in the panel. Its buttons save and revert without
-- checking for changes of its own, so enabling them is enough.
local function EnableButtons()
	Manager.SaveChangesButton:SetEnabled(true)
	Manager.RevertAllChangesButton:SetEnabled(true)
end

function ns.BeforePanelChange()
	TakeSnapshot()
	EnableButtons()
end

function ns.SetLink(name, point, relativePoint, parentName)
	local link = CreateLink(ns.frames[name], ns.frames[parentName], point, relativePoint)
	if not link then return end

	ns.BeforePanelChange()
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
	ns.BeforePanelChange()
	local names = layout.links[name] and { [name] = true } or ns.CollectLinked(name, {})
	for child in next, names do
		layout.links[child] = nil
		if ns.frames[child] then SavePosition(ns.frames[child]) end
	end
	ns.Apply()
end

function ns.ShiftLink(name, x, y)
	ns.BeforePanelChange()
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
		if frame.heldFrame then SavePosition(frame) end -- Edit Mode doesn't save these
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
		if member and member ~= frame and not IsPlacedByElvUI(member) then memberX, memberY = RegionPoint(member, 'BOTTOMLEFT') end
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
	layout.sizes = layout.sizes or {}
	activeStore[activeName] = layout
	QueueApply()
	ns.Refresh()
end

local function ForgetSnapshot()
	snapshot, editModeChanged = nil, nil
end

local function RestoreSnapshot()
	if snapshot then activeStore[activeName] = snapshot end
	ForgetSnapshot()
end

local function HookManager()
	hooksecurefunc(Manager, 'RegisterSystemFrame', function(_, frame) RegisterFrame(frame) end)

	-- Edit Mode reports a change before the hooks above act on it, so this is the state before it.
	hooksecurefunc(Manager, 'SetHasActiveChanges', function(_, active)
		if Manager.layoutApplyInProgress then return end

		if active then TakeSnapshot() end
		editModeChanged = active
	end)

	-- The first step of saving. Any later is too late: saving runs UpdateLayoutInfo before it returns,
	-- and a snapshot that still exists then would undo the links being saved.
	hooksecurefunc(Manager, 'PrepareSystemsForSave', ForgetSnapshot)

	-- Runs when changes are reverted, Edit Mode closes and the layout switches. The last two only
	-- warn about Edit Mode's own changes, so without any of those the panel's changes are kept.
	hooksecurefunc(Manager, 'UpdateLayoutInfo', function()
		dragged = nil
		local info = Manager:GetActiveLayoutInfo()
		local isRevert = Manager:IsEditModeActive() and info and info.layoutName == activeName
		if editModeChanged or isRevert then RestoreSnapshot() else ForgetSnapshot() end
		LoadLayout()
	end)

	hooksecurefunc(Manager, 'RevertSystemChanges', function(_, frame)
		local name = frame:GetName()
		if not name or not snapshot then return end

		local link, position = snapshot.links[name], snapshot.positions[name]
		if not (link and ns.CollectLinked(name, {})[link.parent]) then
			layout.links[name] = link and CopyTable(link)
		end
		layout.positions[name] = not layout.links[name] and position and CopyTable(position) or nil

		-- Dragging the frame moved its whole group, and with it the root.
		local root = GetRoot(name)
		local rootFrame = ns.frames[root]
		if root ~= name and rootFrame and not rootFrame:HasActiveChanges() then
			position = snapshot.positions[root]
			layout.positions[root] = position and CopyTable(position)
		end

		if not editModeChanged then
			if tCompare(layout.links, snapshot.links, 2) and tCompare(layout.positions, snapshot.positions, 2) then
				ForgetSnapshot()
			else
				EnableButtons()
			end
		end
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
		ns.CreateExtras(RegisterFrame, QueueApply)
		ns.HookDialog()
		LoadLayout()
	elseif event ~= 'PLAYER_REGEN_ENABLED' then
		QueueApply()
	elseif waitingForCombat then
		waitingForCombat = false
		QueueApply()
	end
end)
