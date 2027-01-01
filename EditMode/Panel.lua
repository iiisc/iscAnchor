local _, ns = ...

local next, format, sort, tonumber, max = next, format, sort, tonumber, math.max
local CountTable, GetKeysArray, Round = CountTable, GetKeysArray, Round
local CreateFrame, IsShiftKeyDown = CreateFrame, IsShiftKeyDown
local Dialog = EditModeSystemSettingsDialog

local POINTS = {
	{ 'TOPLEFT', 'Top Left' }, { 'TOP', 'Top' }, { 'TOPRIGHT', 'Top Right' },
	{ 'LEFT', 'Left' }, { 'CENTER', 'Center' }, { 'RIGHT', 'Right' },
	{ 'BOTTOMLEFT', 'Bottom Left' }, { 'BOTTOM', 'Bottom' }, { 'BOTTOMRIGHT', 'Bottom Right' },
}

local WIDTH, HEIGHT, MARGIN, LIST_HEIGHT, ROW_HEIGHT = 320, 462, 16, 110, 18
local LIST_WIDTH = WIDTH - MARGIN * 2 - 24 -- leaves room for the scroll bar

local panel
local selected -- name of the frame the panel is about
local linking -- name of the frame waiting for its parent to be clicked
local hovered

local function SelectedLink()
	return ns.GetLinks()[selected]
end

local function SelectedFrames()
	local link = SelectedLink()
	if link then return ns.frames[selected], ns.frames[link.parent] end
end

local function SortedByDisplayName(set)
	local names = GetKeysArray(set)
	sort(names, function(a, b) return ns.DisplayName(a) < ns.DisplayName(b) end)
	return names
end

-- [point facing the parent] = the direction away from the parent
local AWAY = { BOTTOM = { 0, 1 }, TOP = { 0, -1 }, LEFT = { 1, 0 }, RIGHT = { -1, 0 } }

-- Returns nil when the frame is on top of its parent, so there is no gap to set.
local function GetGap()
	local frame, parent = SelectedFrames()
	if not parent then return end

	local point, relativePoint = ns.FacingPoints(frame, parent)
	local away = AWAY[point]
	if not away then return end

	local x, y = ns.PointDistance(frame, parent, point, relativePoint)
	return Round(x * away[1] + y * away[2]), away
end

local function SetGap(value)
	local gap, away = GetGap()
	ns.ShiftLink(selected, (value - gap) * away[1], (value - gap) * away[2])
end

-- alignX and alignY are 1 for the axis to align, 0 for the one to leave alone.
local function Align(point, alignX, alignY)
	local frame, parent = SelectedFrames()
	if not parent then return end

	local x, y = ns.PointDistance(frame, parent, point, point)
	if x then ns.ShiftLink(selected, -x * alignX, -y * alignY) end
end

local overlays = {}

local function SetOverlay(name, r, g, b)
	local frame = ns.frames[name]
	if not frame then return end

	local overlay = overlays[name]
	if not overlay then
		overlay = CreateFrame('Frame', nil, UIParent)
		overlay:SetFrameStrata('HIGH')
		overlay:SetAllPoints(frame.Selection)
		overlay.fill = overlay:CreateTexture(nil, 'OVERLAY')
		overlay.fill:SetAllPoints()
		overlays[name] = overlay
	end
	overlay.fill:SetColorTexture(r, g, b, 0.35)
	overlay:SetShown(frame.Selection:IsVisible())
end

local function UpdateOverlays()
	for _, overlay in next, overlays do overlay:Hide() end

	if linking then
		local blocked = ns.CollectLinked(linking, { [linking] = true })
		for name in next, blocked do SetOverlay(name, 0.1, 0.1, 0.1) end
		SetOverlay(linking, 1, 0.8, 0.2)
		if hovered and not blocked[hovered] then SetOverlay(hovered, 0.3, 1, 0.3) end
	elseif hovered and ns.IsLinked(hovered) then
		for name in next, ns.GetGroup(hovered) do SetOverlay(name, 0.3, 1, 0.3) end

		local link = ns.GetLinks()[hovered]
		if link then SetOverlay(link.parent, 0.3, 0.7, 1) end
	end
end

-- Runs after Edit Mode's own handler, which has then opened its dialog. Clicks are what counts, since
-- Edit Mode does nothing when the clicked frame is already selected, and never selects the extras.
function ns.HookSelection(name, selection)
	selection:HookScript('OnMouseDown', function() ns.Select(name) end)
	selection:HookScript('OnEnter', function()
		hovered = name
		UpdateOverlays()
	end)
	selection:HookScript('OnLeave', function()
		hovered = nil
		UpdateOverlays()
	end)
end

local function CreateLabel(text, y)
	local label = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormal')
	label:SetPoint('TOPLEFT', MARGIN, y - 5)
	label:SetText(text)
end

local function CreateButton(text, width, x, y, onClick)
	local button = CreateFrame('Button', nil, panel, 'UIPanelButtonTemplate')
	button:SetSize(width, 22)
	button:SetPoint('TOPLEFT', x, y)
	button:SetText(text)
	button:SetScript('OnClick', onClick)
	return button
end

local function CreateDropdown(text, y, generate)
	CreateLabel(text, y)
	local dropdown = CreateFrame('DropdownButton', nil, panel, 'WowStyle1DropdownTemplate')
	dropdown:SetPoint('TOPRIGHT', -MARGIN, y)
	dropdown:SetWidth(180)
	dropdown:SetupMenu(generate)
	return dropdown
end

local function CreatePointDropdown(text, y, key)
	local function IsSelected(point)
		local link = SelectedLink()
		return link and link[key] == point
	end
	-- Keeps the frame in place and recalculates the offsets.
	local function SetSelected(point)
		local link = SelectedLink()
		if not link or not ns.frames[link.parent] then return end

		ns.SetLink(selected, key == 'point' and point or link.point, key == 'relativePoint' and point or link.relativePoint, link.parent)
	end

	return CreateDropdown(text, y, function(_, root)
		for _, point in ipairs(POINTS) do root:CreateRadio(point[2], IsSelected, SetSelected, point[1]) end
	end)
end

local function GenerateParentMenu(_, root)
	root:SetScrollMode(400)

	local function IsSelected(name)
		local link = SelectedLink()
		return link and link.parent == name
	end
	local function SetSelected(name) ns.LinkTo(selected, name) end

	local blocked = ns.CollectLinked(selected, { [selected] = true })
	for _, name in ipairs(SortedByDisplayName(ns.frames)) do
		if not blocked[name] and ns.CanLink(name) then root:CreateRadio(ns.DisplayName(name), IsSelected, SetSelected, name) end
	end
end

local function CreateNumberRow(text, y, get, set)
	CreateLabel(text, y)

	local box = CreateFrame('EditBox', nil, panel, 'InputBoxTemplate')
	box:SetSize(60, 20)
	box:SetPoint('TOPRIGHT', -MARGIN - 30, y)
	box:SetAutoFocus(false)
	box:SetJustifyH('CENTER')

	local function Step(direction)
		local value = get()
		if value then set(value + direction * (IsShiftKeyDown() and 10 or 1)) end
	end
	local minus = CreateButton('-', 24, WIDTH - MARGIN - 124, y, function() Step(-1) end)
	local plus = CreateButton('+', 24, WIDTH - MARGIN - 24, y, function() Step(1) end)

	function box:Update()
		local value = get()
		if not self:HasFocus() then self:SetText(value or '') end
		self:SetEnabled(value ~= nil)
		minus:SetEnabled(value ~= nil)
		plus:SetEnabled(value ~= nil)
	end

	box:SetScript('OnEnterPressed', function(self)
		local value = tonumber(self:GetText())
		self:ClearFocus()
		if value and get() then set(value) end
	end)
	box:SetScript('OnEscapePressed', box.ClearFocus)
	box:SetScript('OnEditFocusLost', box.Update)
	return box
end

local function CreateOffsetRow(text, y, key)
	return CreateNumberRow(text, y, function()
		local link = SelectedLink()
		return link and link[key]
	end, function(value)
		local link = SelectedLink()
		ns.ShiftLink(selected, key == 'x' and value - link.x or 0, key == 'y' and value - link.y or 0)
	end)
end

local function GetRow(index)
	local row = panel.rows[index]
	if not row then
		row = CreateFrame('Button', nil, panel.list)
		row:SetSize(LIST_WIDTH, ROW_HEIGHT)
		row:SetPoint('TOPLEFT', 0, -(index - 1) * ROW_HEIGHT)
		row:SetHighlightTexture('Interface\\QuestFrame\\UI-QuestTitleHighlight', 'ADD')
		row:SetScript('OnClick', function(self)
			selected = self.name
			ns.Refresh()
		end)

		row.unlink = CreateFrame('Button', nil, row, 'UIPanelCloseButton')
		row.unlink:SetSize(ROW_HEIGHT, ROW_HEIGHT)
		row.unlink:SetPoint('RIGHT')
		row.unlink:SetScript('OnClick', function() ns.Unlink(row.name) end)

		row.text = row:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightSmall')
		row.text:SetPoint('LEFT')
		row.text:SetPoint('RIGHT', row.unlink, 'LEFT')
		row.text:SetJustifyH('LEFT')
		row.text:SetWordWrap(false)
		panel.rows[index] = row
	end

	return row
end

local function UpdateList()
	for _, row in next, panel.rows do row:Hide() end

	local links, count = ns.GetLinks(), 0

	local function AddChildren(parent, indent)
		local children = {}
		for child, link in next, links do
			if link.parent == parent then children[child] = true end
		end

		for _, child in ipairs(SortedByDisplayName(children)) do
			count = count + 1
			local row = GetRow(count)
			row.name = child
			row.text:SetText(format('%s%s  |cff1784d1>|r  %s', indent, ns.DisplayName(child), ns.DisplayName(parent)))
			row:Show()
			AddChildren(child, indent..'   ')
		end
	end

	for _, root in ipairs(SortedByDisplayName(ns.GetRoots())) do AddChildren(root, '') end

	panel.list:SetHeight(max(count * ROW_HEIGHT, 1))
	panel.noLinks:SetShown(count == 0)
end

local function CreatePanel()
	panel = CreateFrame('Frame', nil, UIParent)
	panel:SetSize(WIDTH, HEIGHT)
	panel:SetFrameStrata('DIALOG')
	panel:SetFrameLevel(200)
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:Hide()
	panel:SetScript('OnHide', function()
		linking = nil
		UpdateOverlays()
	end)
	CreateFrame('Frame', nil, panel, 'DialogBorderTranslucentTemplate')
	CreateFrame('Button', nil, panel, 'UIPanelCloseButton'):SetPoint('TOPRIGHT')

	panel.title = panel:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightLarge')
	panel.title:SetPoint('TOP', 0, -15)
	panel.status = panel:CreateFontString(nil, 'ARTWORK', 'GameFontNormalSmall')
	panel.status:SetPoint('TOP', 0, -38)

	local half = (WIDTH - MARGIN * 2 - 4) / 2
	panel.link = CreateButton('Link To', half, MARGIN, -56, function()
		linking = not linking and selected or nil
		ns.Refresh()
	end)
	panel.unlink = CreateButton('Unlink', half, MARGIN + half + 4, -56, function() ns.Unlink(selected) end)

	panel.parent = CreateDropdown('Anchor To', -86, GenerateParentMenu)
	panel.point = CreatePointDropdown('Anchor Point', -114, 'point')
	panel.relativePoint = CreatePointDropdown('Attach To Point', -142, 'relativePoint')

	panel.numbers = {
		CreateOffsetRow('X-Offset', -172, 'x'),
		CreateOffsetRow('Y-Offset', -197, 'y'),
		CreateNumberRow('Gap', -222, GetGap, SetGap),
	}

	CreateLabel('Align With Parent', -248)
	local third = (WIDTH - MARGIN * 2 - 8) / 3
	panel.align = {}
	for index, info in ipairs({
		{ 'Left', 'LEFT', 1, 0 }, { 'Center (H)', 'CENTER', 1, 0 }, { 'Right', 'RIGHT', 1, 0 },
		{ 'Top', 'TOP', 0, 1 }, { 'Center (V)', 'CENTER', 0, 1 }, { 'Bottom', 'BOTTOM', 0, 1 },
	}) do
		local column, row = (index - 1) % 3, index > 3 and 1 or 0
		panel.align[index] = CreateButton(info[1], third, MARGIN + column * (third + 4), -270 - row * 25, function()
			Align(info[2], info[3], info[4])
		end)
	end

	CreateLabel('Current Links', -320)
	local scroll = CreateFrame('ScrollFrame', nil, panel, 'UIPanelScrollFrameTemplate')
	scroll:SetPoint('TOPLEFT', MARGIN, -340)
	scroll:SetSize(LIST_WIDTH, LIST_HEIGHT)
	panel.list = CreateFrame('Frame', nil, scroll)
	panel.list:SetSize(LIST_WIDTH, 1)
	scroll:SetScrollChild(panel.list)
	panel.rows = {}
	panel.noLinks = panel:CreateFontString(nil, 'ARTWORK', 'GameFontDisableSmall')
	panel.noLinks:SetPoint('TOPLEFT', MARGIN, -342)
	panel.noLinks:SetText('No frames are linked.')
end

local function StatusText()
	if linking then return 'Click the frame to anchor it to' end

	local link = SelectedLink()
	if link then return 'Anchored to '..ns.DisplayName(link.parent) end

	local count = CountTable(ns.CollectLinked(selected, {}))
	return count > 0 and format('Group root (%d linked)', count) or 'Not linked'
end

function ns.Refresh()
	UpdateOverlays()
	if not panel or not panel:IsShown() then return end

	local isChild, isLinked = SelectedLink() ~= nil, ns.IsLinked(selected)
	panel.title:SetText(ns.DisplayName(selected))
	panel.status:SetText(StatusText())
	panel.link:SetText(linking and 'Cancel' or 'Link To')
	panel.unlink:SetText(isLinked and not isChild and 'Unlink All' or 'Unlink')
	panel.unlink:SetEnabled(isLinked and not linking)

	panel.point:SetEnabled(isChild)
	panel.relativePoint:SetEnabled(isChild)
	panel.parent:GenerateMenu()
	panel.point:GenerateMenu()
	panel.relativePoint:GenerateMenu()
	for _, box in ipairs(panel.numbers) do box:Update() end
	for _, button in ipairs(panel.align) do button:SetEnabled(isChild) end
	UpdateList()
end

function ns.HidePanel()
	if panel then panel:Hide() end
end

function ns.Select(name)
	if not ns.CanLink(name) then return ns.HidePanel() end

	if not linking then
		selected = name
	elseif name == linking or ns.LinkTo(linking, name) then
		selected = linking
		linking = nil
	end

	if not panel then CreatePanel() end
	for _, box in ipairs(panel.numbers) do box:ClearFocus() end

	panel:ClearAllPoints()
	if not Dialog:IsShown() then
		-- On the other half of the screen, to not cover the frame.
		local x = ns.PointPosition(ns.frames[name], 'CENTER')
		local side = x and x > UIParent:GetWidth() / 2 and 'LEFT' or 'RIGHT'
		panel:SetPoint(side, UIParent, side, side == 'LEFT' and 250 or -250, 0)
	elseif (Dialog:GetLeft() or WIDTH) >= WIDTH then
		panel:SetPoint('TOPRIGHT', Dialog, 'TOPLEFT', -4, 0)
	else
		panel:SetPoint('TOPLEFT', Dialog, 'TOPRIGHT', 4, 0)
	end
	panel:Show()
	ns.Refresh()
end

function ns.HookDialog()
	hooksecurefunc(Dialog, 'AttachToSystemFrame', function(_, frame)
		if not ns.frames[frame:GetName() or ''] then ns.HidePanel() end
	end)
	Dialog:HookScript('OnHide', ns.HidePanel)
	EditModeManagerFrame:HookScript('OnHide', ns.HidePanel) -- the dialog isn't open for the extras
end
