if not ElvUI then return end -- EditMode takes over

local addonName = ...
local E, _, _, P = unpack(ElvUI)
local ACH = E.Libs.ACH
local Sticky = E.Libs.SimpleSticky

local next, format, sort, tinsert, wipe, type = next, format, sort, tinsert, wipe, type
local UIParent, CreateFrame, IsShiftKeyDown, IsAltKeyDown = UIParent, CreateFrame, IsShiftKeyDown, IsAltKeyDown
local min, max = math.min, math.max

-- [child mover name] = { parent = mover name, point, relativePoint, x, y }. Linked movers are
-- anchored directly to their parent, so the offsets also hold when either one changes size.
-- E.db.movers still gets normal screen positions, so the layout survives without this addon.
P.iscAnchorLinks = {}

-- Without this ElvUI drops the links when a profile is exported or shared.
E:GetModule('Distributor').GeneratedKeys.profile.iscAnchorLinks = true

local function GetMover(name)
	local holder = E:GetMoverHolder(name)
	return holder and holder.mover
end

local function GetParent(name)
	local link = E.db.iscAnchorLinks[name]
	local parent = link and GetMover(link.parent)
	if parent then return parent, link end
end

local function GetRoot(mover)
	local parent = GetParent(mover.name)
	return parent and GetRoot(parent) or mover
end

local function CollectLinked(name, found)
	for child, link in next, E.db.iscAnchorLinks do
		if link.parent == name and not found[child] then
			found[child] = true
			CollectLinked(child, found)
		end
	end

	return found
end

-- Returns the group as a set of movers, or nil when the mover isn't linked to anything.
local function GetGroup(mover)
	local root = GetRoot(mover)
	local group = { [root] = true }
	for name in next, CollectLinked(root.name, {}) do
		local member = GetMover(name)
		if member then group[member] = true end
	end

	if next(group, next(group)) then return group end
end

local function ScreenPoint(mover, nudgeX, nudgeY)
	local x, y, point = E:CalculateMoverPoints(mover, nudgeX, nudgeY)
	return point, E:Round(x), E:Round(y)
end

-- [mover] = the mover it is anchored to. Differs from the links during a profile switch.
local attached = {}

local function Pin(mover, nudgeX, nudgeY)
	local point, x, y = ScreenPoint(mover, nudgeX, nudgeY)
	mover:ClearAllPoints()
	mover:SetPoint(point, UIParent, point, x, y)
	attached[mover] = nil
end

local function DetachChildren(mover)
	for child, parent in next, attached do
		if parent == mover then
			if child:GetCenter() then
				Pin(child)
			else
				child:ClearAllPoints()
				attached[child] = nil
			end
		end
	end
end

-- Goes through the parents first: SetPoint errors on circular anchors, and a parent can still be
-- anchored to this mover by ElvUI's default layout, a drag or the previous profile.
local function Attach(mover)
	local parent, link = GetParent(mover.name)
	if not parent then return end

	if GetParent(parent.name) then
		Attach(parent)
	else
		local _, relativeTo = parent:GetPoint()
		if relativeTo ~= UIParent and relativeTo ~= E.UIParent and parent:GetCenter() then
			Pin(parent)
		end
	end

	mover:ClearAllPoints()
	mover:SetPoint(link.point, parent, link.relativePoint, link.x, link.y)
	attached[mover] = parent
end

-- Turns the anchors between the mover and its root around, so the group hangs off the mover.
local function LeadGroup(mover)
	Pin(mover)

	local parent, link = GetParent(mover.name)
	while parent do
		parent:ClearAllPoints()
		parent:SetPoint(link.relativePoint, mover, link.point, -link.x, -link.y)

		mover = parent
		parent, link = GetParent(mover.name)
	end

	return mover
end

local function SaveGroup(mover)
	if not E.db.movers then E.db.movers = {} end

	for member in next, GetGroup(mover) or { [mover] = true } do
		local point, x, y = ScreenPoint(member)
		E.db.movers[member.name] = format('%s,UIParent,%s,%d,%d', point, point, x, y)

		if member.postdrag then
			member.postdrag(member, E:GetScreenQuadrant(member))
		end
	end
end

local function PointPosition(frame, point)
	local x, y = frame:GetCenter()
	if point:find('LEFT') then x = frame:GetLeft() elseif point:find('RIGHT') then x = frame:GetRight() end
	if point:find('TOP') then y = frame:GetTop() elseif point:find('BOTTOM') then y = frame:GetBottom() end

	return x, y
end

local function PointDistance(mover, parent, point, relativePoint)
	local x, y = PointPosition(mover, point)
	local px, py = PointPosition(parent, relativePoint)
	return x - px, y - py
end

-- The offsets are taken from the current positions, so nothing jumps.
local function CreateLink(mover, parent, point, relativePoint)
	local x, y = PointDistance(mover, parent, point, relativePoint)
	return { parent = parent.name, point = point, relativePoint = relativePoint, x = E:Round(x), y = E:Round(y) }
end

-- Fits the links on both sides of the mover to the current positions. All of them are read before
-- anything is attached again, since attaching by an old link would move the mover back.
local function RefitLinks(mover)
	local refitted = {}
	for name, link in next, E.db.iscAnchorLinks do
		if name == mover.name or link.parent == mover.name then
			local child, parent = GetMover(name), GetMover(link.parent)
			if child and parent then
				E.db.iscAnchorLinks[name] = CreateLink(child, parent, link.point, link.relativePoint)
				tinsert(refitted, child)
			end
		end
	end

	for _, child in next, refitted do Attach(child) end
end

local alone -- the mover being dragged without its group

hooksecurefunc(Sticky, 'StartMoving', function(_, mover)
	alone = nil

	local group = GetGroup(mover)
	if not group then return end

	if IsAltKeyDown() then
		alone = mover
		DetachChildren(mover)
		return
	end

	LeadGroup(mover)

	-- The group keeps a constant distance, so snapping to its members would never let go.
	local info = Sticky.data[mover]
	if info.frameList then
		local snapTo = {}
		for _, frame in next, info.frameList do
			if not group[frame] then tinsert(snapTo, frame) end
		end
		info.frameList = snapTo
	end
end)

-- ElvUI ends both dragging and nudging by saving the moved element's new position.
hooksecurefunc(E, 'SaveMoverPosition', function(_, name)
	local mover = GetMover(name)
	if not mover or not GetGroup(mover) then return end

	if mover == alone then
		alone = nil
		RefitLinks(mover)
	else
		Pin(LeadGroup(mover))
		Attach(mover)
	end
	SaveGroup(mover)
end)

-- Wrapped rather than hooked: ElvUI places the mover by its default anchor when it has no saved
-- position, which errors if that anchor depends on a child that is still attached to the mover.
local SetMoverPoints = E.SetMoverPoints
function E:SetMoverPoints(name, ...)
	local holder = E.CreatedMovers[name]
	if not holder then return end

	DetachChildren(holder.mover)

	SetMoverPoints(self, name, ...)
	attached[holder.mover] = nil

	Attach(holder.mover)
	for child, link in next, E.db.iscAnchorLinks do
		local mover = link.parent == name and GetMover(child)
		if mover then Attach(mover) end
	end
end

-- A linked element would otherwise go straight back to its link offset.
local ResetMovers = E.ResetMovers
function E:ResetMovers(arg)
	local links = E.db.iscAnchorLinks
	if not arg or arg == '' then
		wipe(links)
		return ResetMovers(self, arg)
	end

	local mover
	for name, holder in next, E.CreatedMovers do
		if name == arg or holder.mover.textString == arg then
			mover = holder.mover
			links[name] = nil
			break
		end
	end

	ResetMovers(self, arg)

	-- Elements linked to it moved along. Its own position stays unsaved, which means default.
	if mover and GetGroup(mover) then
		SaveGroup(mover)
		E.db.movers[mover.name] = nil
	end
end

local function FacingPoints(mover, parent)
	local x, y = mover:GetCenter()
	if y > parent:GetTop() then return 'BOTTOM', 'TOP' end
	if y < parent:GetBottom() then return 'TOP', 'BOTTOM' end
	if x > parent:GetRight() then return 'LEFT', 'RIGHT' end
	if x < parent:GetLeft() then return 'RIGHT', 'LEFT' end

	return 'CENTER', 'CENTER'
end

-- Version 1.0 stored only the parent's name.
local function MigrateLinks()
	for child, link in next, E.db.iscAnchorLinks do
		if type(link) == 'string' then
			local mover, parent = GetMover(child), GetMover(link)
			if mover and parent then
				E.db.iscAnchorLinks[child] = CreateLink(mover, parent, FacingPoints(mover, parent))
				Attach(mover)
			end
		end
	end
end
hooksecurefunc(E, 'LoadMovers', MigrateLinks)
hooksecurefunc(E, 'UpdateEnd', MigrateLinks) -- profile switch

local selected
local preview -- the preview widget currently on the options page

local POINTS = {
	TOPLEFT = 'Top Left', TOP = 'Top', TOPRIGHT = 'Top Right',
	LEFT = 'Left', CENTER = 'Center', RIGHT = 'Right',
	BOTTOMLEFT = 'Bottom Left', BOTTOM = 'Bottom', BOTTOMRIGHT = 'Bottom Right',
}

local function DisplayName(name)
	local mover = GetMover(name)
	return mover and mover.textString or name
end

local function ElementValues()
	local values = {}
	for name in next, E.CreatedMovers do
		values[name] = DisplayName(name)
	end

	return values
end

local function ParentValues()
	local values = ElementValues()
	if selected then
		for name in next, CollectLinked(selected, { [selected] = true }) do
			values[name] = nil
		end
	end

	return values
end

local function SetLink(mover, link)
	E.db.iscAnchorLinks[mover.name] = link
	Attach(mover)
	SaveGroup(mover)

	-- Dragging a slider doesn't rebuild the page until the mouse is released.
	if preview then preview:Draw() end
end

local function LinkTo(mover, parent)
	SetLink(mover, CreateLink(mover, parent, FacingPoints(mover, parent)))
end

local function Unlink(name)
	local mover = GetMover(name)
	E.db.iscAnchorLinks[name] = nil
	if mover then
		Pin(mover)
		SaveGroup(mover)
	end
end

-- The root has no link of its own, so unlinking it breaks up the whole group.
local function UnlinkElement(name)
	if E.db.iscAnchorLinks[name] then
		Unlink(name)
	else
		for child in next, CollectLinked(name, {}) do Unlink(child) end
	end
end

local function IsLinked(name)
	for child, link in next, E.db.iscAnchorLinks do
		if child == name or link.parent == name then return true end
	end

	return false
end

local function UnlinkText(name)
	return name and not E.db.iscAnchorLinks[name] and IsLinked(name) and 'Unlink All' or 'Unlink'
end

local function NotLinked()
	return not (selected and GetParent(selected))
end

local linking -- the mover waiting for its parent to be clicked in Toggle Anchors

local function LinkStatus(name)
	if linking then return 'Click a target (Esc cancels)' end

	local link = E.db.iscAnchorLinks[name]
	if link then return 'Anchored to '..DisplayName(link.parent) end

	local count = 0
	for _ in next, CollectLinked(name, {}) do count = count + 1 end
	return count > 0 and format('Group root (%d linked)', count) or ''
end

local function UpdateNudgeWindow()
	local nudge = E.MoverNudgeFrame
	local name = nudge.child.name
	nudge.desc:SetText(LinkStatus(name))
	nudge.iscLink:SetText(linking and 'Cancel' or 'Link To')
	nudge.iscUnlink:SetText(UnlinkText(name))
	nudge.iscUnlink:SetEnabled(not linking and IsLinked(name))
end

-- Without a color, ElvUI's OnShow restores the normal one.
local function Paint(mover, r, g, b)
	mover:GetScript('OnShow')(mover, r, g, b)
end

local function Highlight(mover, r, g, b)
	Paint(mover, r, g, b)

	-- ElvUI dims everything except the hovered mover.
	if mover:IsShown() then
		E:UIFrameFadeIn(mover, 0.2, mover:GetAlpha(), 1)
	end
end

local function HighlightGroup(mover)
	for member in next, GetGroup(mover) or {} do Highlight(member, 0.3, 1, 0.3) end

	local parent = GetParent(mover.name)
	if parent then Highlight(parent, 0.3, 0.7, 1) end
end

-- Elements hanging off the one being linked can't be its target.
local function CanLinkTo(mover)
	return mover ~= linking and not CollectLinked(linking.name, {})[mover.name]
end

local function RestoreColors()
	local blocked = linking and CollectLinked(linking.name, {})
	for _, holder in next, E.CreatedMovers do
		local mover = holder.mover
		if mover:IsShown() then
			if mover == linking then
				Paint(mover, 1, 0.8, 0.2)
			elseif blocked and blocked[mover.name] then
				Paint(mover, 0.35, 0.35, 0.35)
			else
				Paint(mover)
			end
		end
	end
end

local function SetLinking(mover)
	linking = mover
	UpdateNudgeWindow()
	RestoreColors()
end

local function PickParent(mover)
	-- ElvUI toggles the nudge window on every click.
	E.MoverNudgeFrame:Show()

	if mover == linking then
		SetLinking(nil)
	elseif not CanLinkTo(mover) then
		E:Print(format('%s is already linked to %s.', mover.textString, linking.textString))
	else
		LinkTo(linking, mover)
		selected = linking.name
		SetLinking(nil)
		HighlightGroup(mover)
	end
end

local function OnMoverEnter(mover)
	if not linking then
		HighlightGroup(mover)
	elseif CanLinkTo(mover) then
		Highlight(mover, 0.3, 1, 0.3)
	end
end

local function OnMoverClick(mover)
	if linking then
		PickParent(mover)
	else
		selected = mover.name -- so the options page opens on it
	end
end

hooksecurefunc(E, 'CreateMover', function(_, _, name)
	local mover = GetMover(name)
	if not mover or mover.iscAnchorHooked then return end

	mover.iscAnchorHooked = true
	mover:HookScript('OnEnter', OnMoverEnter)
	mover:HookScript('OnLeave', RestoreColors)
	mover:HookScript('OnClick', OnMoverClick) -- doesn't fire after a drag
end)

hooksecurefunc(E, 'CreateMoverPopup', function()
	local S = E:GetModule('Skins')
	local nudge = E.MoverNudgeFrame

	-- Makes room for a row between the reset button and the arrows, which hang off the bottom.
	nudge:Size(200, 138)
	nudge.xOffset:Point('BOTTOMRIGHT', nudge, 'CENTER', -6, 22)
	nudge.yOffset:Point('BOTTOMLEFT', nudge, 'CENTER', 16, 22)
	nudge.resetButton:Point('TOP', nudge, 'CENTER', 0, 16)
	nudge.desc:Point('TOPLEFT', 6, -15)
	nudge.desc:Point('BOTTOMRIGHT', -6, 28)
	nudge.desc:SetWordWrap(false)

	local link = CreateFrame('Button', nil, nudge, 'UIPanelButtonTemplate')
	link:Size(85, 25)
	link:Point('BOTTOMRIGHT', nudge, 'BOTTOM', -2, 31)
	link:SetScript('OnClick', function() SetLinking(not linking and nudge.child) end)
	S:HandleButton(link)
	nudge.iscLink = link

	local unlink = CreateFrame('Button', nil, nudge, 'UIPanelButtonTemplate')
	unlink:Size(85, 25)
	unlink:Point('BOTTOMLEFT', nudge, 'BOTTOM', 2, 31)
	unlink:SetScript('OnClick', function()
		UnlinkElement(nudge.child.name)
		UpdateNudgeWindow()
	end)
	S:HandleButton(unlink)
	nudge.iscUnlink = unlink

	nudge:HookScript('OnKeyDown', function(_, key)
		local cancel = linking and key == 'ESCAPE'
		nudge:SetPropagateKeyboardInput(not cancel) -- keeps Escape from also opening the game menu
		if cancel then SetLinking(nil) end
	end)

	E.MoverPopupWindow:HookScript('OnHide', function() linking = nil end)
end)

-- Runs whenever another element is hovered.
hooksecurefunc(E, 'AssignFrameToNudge', UpdateNudgeWindow)

local function GetLinkValue(info)
	local link = selected and E.db.iscAnchorLinks[selected]
	return link and link[info[#info]]
end

local function SetPointValue(info, value)
	local parent, link = GetParent(selected)
	link[info[#info]] = value
	local mover = GetMover(selected)
	SetLink(mover, CreateLink(mover, parent, link.point, link.relativePoint))
end

local function SetOffset(info, value)
	local _, link = GetParent(selected)
	link[info[#info]] = value
	SetLink(GetMover(selected), link)
end

local function ShiftSelected(x, y)
	local _, link = GetParent(selected)
	link.x, link.y = E:Round(link.x + x), E:Round(link.y + y)
	SetLink(GetMover(selected), link)
end

-- alignX and alignY are 1 for the axis to align, 0 for the one to leave alone.
local function Align(point, alignX, alignY)
	return function()
		local x, y = PointDistance(GetMover(selected), GetParent(selected), point, point)
		ShiftSelected(-x * alignX, -y * alignY)
	end
end

-- [point facing the parent] = the direction away from the parent
local AWAY = { BOTTOM = { 0, 1 }, TOP = { 0, -1 }, LEFT = { 1, 0 }, RIGHT = { -1, 0 } }

-- Returns nil when the selected element is on top of its parent, so there is no gap to set.
local function GetGap()
	if NotLinked() then return end

	local mover, parent = GetMover(selected), GetParent(selected)
	local point, relativePoint = FacingPoints(mover, parent)
	local away = AWAY[point]
	if not away then return end

	local x, y = PointDistance(mover, parent, point, relativePoint)
	return E:Round(x * away[1] + y * away[2]), away
end

local function SetGap(_, value)
	local gap, away = GetGap()
	if gap then ShiftSelected((value - gap) * away[1], (value - gap) * away[2]) end
end

local function NudgeSelected(x, y)
	if IsShiftKeyDown() then x, y = x * 10, y * 10 end

	if GetParent(selected) then
		ShiftSelected(x, y)
	else
		-- Everything hangs off the root, so moving it alone means shifting its children back.
		local root = GetMover(selected)
		Pin(root, x, y)

		for child, childLink in next, E.db.iscAnchorLinks do
			if childLink.parent == selected then
				childLink.x, childLink.y = childLink.x - x, childLink.y - y
				local mover = GetMover(child)
				if mover then Attach(mover) end
			end
		end
		SaveGroup(root)
	end

	E:RefreshGUI()
end

local PREVIEW_HEIGHT, PREVIEW_PADDING, ARROWS_WIDTH = 220, 10, 90

local function SelectBox(box)
	selected = box.name
	E:RefreshGUI()
end

local function GetBox(widget, index)
	local box = widget.boxes[index]
	if not box then
		box = CreateFrame('Button', nil, widget.frame)
		box:SetTemplate('Transparent')
		box:SetScript('OnClick', SelectBox)
		box.text = box:CreateFontString(nil, 'OVERLAY')
		box.text:FontTemplate(nil, 10)
		box.text:SetAllPoints()
		box.text:SetWordWrap(false)
		widget.boxes[index] = box
	end

	return box
end

local previewMethods = {
	OnAcquire = function(self)
		preview = self
		self:SetHeight(PREVIEW_HEIGHT)
	end,
	OnRelease = function(self)
		if preview == self then preview = nil end
	end,
	OnWidthSet = function(self, width)
		self.previewWidth = width
		self:Draw()
	end,
	-- AceConfigDialog calls these on every description control.
	SetText = function(self, text) self.message:SetText(text) end,
	SetFontObject = function() end,

	Draw = function(self)
		for _, box in next, self.boxes do box:Hide() end

		local mover = selected and GetMover(selected)
		local group = mover and GetGroup(mover)
		self.message:SetShown(not group)
		self.arrows:SetShown(group ~= nil)
		if not group or not self.previewWidth then return end

		local members, left, right, bottom, top = {}, math.huge, -math.huge, math.huge, -math.huge
		for member in next, group do
			-- Disabled elements are missing from CreatedMovers.
			if E.CreatedMovers[member.name] and member:GetCenter() then
				tinsert(members, member)
				left, right = min(left, member:GetLeft()), max(right, member:GetRight())
				bottom, top = min(bottom, member:GetBottom()), max(top, member:GetTop())
			end
		end
		if #members == 0 then return end

		local width, height = self.previewWidth - ARROWS_WIDTH - PREVIEW_PADDING * 2, PREVIEW_HEIGHT - PREVIEW_PADDING * 2
		local scale = min(width / max(right - left, 1), height / max(top - bottom, 1), 1)
		local offsetX = PREVIEW_PADDING + (width - (right - left) * scale) / 2
		local offsetY = PREVIEW_PADDING + (height - (top - bottom) * scale) / 2

		for index, member in next, members do
			local box = GetBox(self, index)
			local isSelected = member.name == selected
			box.name = member.name
			box.text:SetText(DisplayName(member.name))
			box:SetSize(max(member:GetWidth() * scale, 1), max(member:GetHeight() * scale, 1))
			box:ClearAllPoints()
			box:SetPoint('BOTTOMLEFT', self.frame, 'BOTTOMLEFT', offsetX + (member:GetLeft() - left) * scale, offsetY + (member:GetBottom() - bottom) * scale)
			box:SetFrameLevel(self.frame:GetFrameLevel() + (isSelected and 3 or 1))

			local r, g, b = 0.6, 0.6, 0.6
			if isSelected then r, g, b = 0.3, 1, 0.3 end
			box:SetBackdropBorderColor(r, g, b)
			box.text:SetTextColor(r, g, b)
			box:Show()
		end
	end,
}

local function CreateArrow(arrows, direction, x, y)
	local button = CreateFrame('Button', nil, arrows)
	E:GetModule('Skins'):HandleNextPrevButton(button, direction)
	button:SetSize(22, 22)
	button:SetPoint('CENTER', arrows, 'CENTER', x * 24, y * 24)
	button:SetScript('OnClick', function() NudgeSelected(x, y) end)
end

E.Libs.AceGUI:RegisterWidgetType('iscAnchorPreview', function()
	local frame = CreateFrame('Frame', nil, UIParent)
	frame:SetTemplate('Transparent')
	frame:Hide()

	local message = frame:CreateFontString(nil, 'OVERLAY')
	message:FontTemplate()
	message:SetPoint('CENTER')

	local arrows = CreateFrame('Frame', nil, frame)
	arrows:SetSize(ARROWS_WIDTH, PREVIEW_HEIGHT)
	arrows:SetPoint('RIGHT')
	CreateArrow(arrows, 'up', 0, 1)
	CreateArrow(arrows, 'down', 0, -1)
	CreateArrow(arrows, 'left', -1, 0)
	CreateArrow(arrows, 'right', 1, 0)

	local widget = { type = 'iscAnchorPreview', frame = frame, message = message, arrows = arrows, boxes = {} }
	for name, method in next, previewMethods do widget[name] = method end

	return E.Libs.AceGUI:RegisterAsWidget(widget)
end, 1)

local function SortedByDisplayName(set)
	local names = {}
	for name in next, set do tinsert(names, name) end
	sort(names, function(a, b) return DisplayName(a) < DisplayName(b) end)
	return names
end

local function BuildLinkRows(rows)
	local links, order = E.db.iscAnchorLinks, 0
	wipe(rows)

	local function Add(row)
		order = order + 1
		row.order = order
		rows['row'..order] = row
	end

	local function AddChildren(parent)
		local children = {}
		for child, link in next, links do
			if link.parent == parent then children[child] = true end
		end

		for _, child in next, SortedByDisplayName(children) do
			local link = links[child]
			local text = format('%s (%s)  %s>|r  %s (%s)  X %d, Y %d', DisplayName(child), POINTS[link.point], E.InfoColor, DisplayName(parent), POINTS[link.relativePoint], link.x, link.y)
			Add(ACH:Execute(text, 'Select this element.', nil, function() selected = child end, nil, nil, 2.5))
			Add(ACH:Execute('Unlink', nil, nil, function() Unlink(child) end, nil, nil, 0.6))
			AddChildren(child)
		end
	end

	local roots = {}
	for _, link in next, links do
		local parent = link.parent
		if parent and not links[parent] then roots[parent] = true end
	end

	for _, root in next, SortedByDisplayName(roots) do
		Add(ACH:Description(E.InfoColor..DisplayName(root)..'|r', nil, 'medium'))
		AddChildren(root)
	end

	if order == 0 then Add(ACH:Description('No elements are linked.', nil, 'medium')) end
end

E.Libs.EP:RegisterPlugin(addonName, function()
	local group = ACH:Group('iscAnchor')
	E.Options.args.iscAnchor = group

	local offsetRange = { softMin = -200, softMax = 200, min = -4000, max = 4000, step = 1 }

	group.args.header = ACH:Header('iscAnchor', 1)
	group.args.help = ACH:Description('Link elements into a group. Moving any element of the group in Toggle Anchors moves the whole group. Hold Alt while dragging to move only that element. Hovering an element there highlights its group in green and the element it is anchored to in blue. To link from there, click an element, press Link To and click the element to anchor it to. Resetting an element there also unlinks it.', 2, 'medium')
	group.args.element = ACH:Select('Element', nil, 3, ElementValues, nil, nil, function() return selected end, function(_, value) selected = value end, nil, nil, true)
	group.args.parent = ACH:Select('Anchor To', nil, 4, ParentValues, nil, nil, GetLinkValue, function(_, name) LinkTo(GetMover(selected), GetMover(name)) end, function() return not (selected and E.CreatedMovers[selected]) end, nil, true)
	group.args.unlink = ACH:Execute(function() return UnlinkText(selected) end, nil, 5, function() UnlinkElement(selected) end, nil, nil, nil, nil, nil, function() return not (selected and IsLinked(selected)) end)

	group.args.offsets = ACH:Group('Position', nil, 6, nil, nil, nil, NotLinked)
	group.args.offsets.inline = true
	group.args.offsets.args.point = ACH:Select('Anchor Point', 'The point on the selected element. Changing it keeps the element in place and recalculates the offsets.', 1, POINTS, nil, nil, GetLinkValue, SetPointValue)
	group.args.offsets.args.relativePoint = ACH:Select('Attach To Point', 'The point on the element it is anchored to. Changing it keeps the element in place and recalculates the offsets.', 2, POINTS, nil, nil, GetLinkValue, SetPointValue)
	group.args.offsets.args.x = ACH:Range('X-Offset', nil, 3, offsetRange, nil, GetLinkValue, SetOffset)
	group.args.offsets.args.y = ACH:Range('Y-Offset', nil, 4, offsetRange, nil, GetLinkValue, SetOffset)

	group.args.align = ACH:Group('Align With Parent', nil, 7, nil, nil, nil, NotLinked)
	group.args.align.inline = true
	group.args.align.args.left = ACH:Execute('Left Edges', nil, 1, Align('LEFT', 1, 0))
	group.args.align.args.centerX = ACH:Execute('Center Horizontally', nil, 2, Align('CENTER', 1, 0))
	group.args.align.args.right = ACH:Execute('Right Edges', nil, 3, Align('RIGHT', 1, 0))
	group.args.align.args.top = ACH:Execute('Top Edges', nil, 4, Align('TOP', 0, 1))
	group.args.align.args.centerY = ACH:Execute('Center Vertically', nil, 5, Align('CENTER', 0, 1))
	group.args.align.args.bottom = ACH:Execute('Bottom Edges', nil, 6, Align('BOTTOM', 0, 1))
	group.args.align.args.gap = ACH:Range('Gap', 'The space between the element and the one it is anchored to.', 7, { min = 0, softMax = 100, max = 4000, step = 1 }, nil, function() return (GetGap()) end, SetGap, function() return not GetGap() end)

	group.args.preview = ACH:Group('Preview', nil, 8)
	group.args.preview.inline = true
	group.args.preview.args.help = ACH:Description('Click an element to select it, then use the arrows to nudge it relative to the element it is anchored to. Hold Shift to nudge by 10.', 1, 'medium')
	group.args.preview.args.frame = ACH:Description('Select a linked element to preview its group.', 2)
	group.args.preview.args.frame.dialogControl = 'iscAnchorPreview'

	-- Links also change outside this page, so the rows are rebuilt each time it is drawn.
	local links = ACH:Group(nil, nil, 9)
	links.inline = true
	links.name = function()
		BuildLinkRows(links.args)
		return 'Current Links'
	end
	group.args.links = links
end)

E:AddSlashCommand('ISCANCHOR', '/iscanchor', function() E:ToggleOptions('iscAnchor') end)
