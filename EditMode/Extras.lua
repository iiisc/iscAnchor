local _, ns = ...

-- Frames Edit Mode leaves out. Each gets a holder with the methods Edit Mode's own frames have, so
-- the rest of the addon can treat them the same. Once a holder is moved or linked, its frame hangs
-- on it; until then the holder follows the frame.

local ipairs, InCombatLockdown = ipairs, InCombatLockdown
local Manager = EditModeManagerFrame

-- Sizes are given for frames that are empty or tiny until they have something to show, along with
-- the edge those grow from.
local EXTRAS = {
	{ name = 'UIErrorsFrame', label = 'Error Messages' },
	{ name = 'TargetFrameToT', label = 'Target of Target' },
	{ name = 'FocusFrameToT', label = 'Focus Target' },
	{ name = 'GroupLootContainer', label = 'Loot Rolls', width = 256, height = 80, edge = 'BOTTOM' },
	{ name = 'AlertFrame', label = 'Alerts', width = 250, height = 60, edge = 'BOTTOM' },
	{ name = 'UIWidgetTopCenterContainerFrame', label = 'Zone Objectives', width = 220, height = 50, edge = 'TOP' },
	{ name = 'TotemFrame', label = 'Totems', width = 120, height = 36 },
	{ name = 'TicketStatusFrame', label = 'Ticket Status' },
}

local holders = {}

local function GetPoints(holder)
	local points, isHeld = {}, false
	for i = 1, holder.heldFrame:GetNumPoints() do
		local point = { holder.heldFrame:GetPoint(i) }
		if point[2] == holder then isHeld = true else points[#points + 1] = point end
	end

	return points, isHeld
end

-- Puts frames that are no longer moved back where Blizzard had them.
function ns.ReleaseTargets()
	for _, holder in ipairs(holders) do
		local target, edge = holder.heldFrame, holder.edge
		local scale = ns.Scale(target)
		holder:SetSize((holder.info.width or target:GetWidth()) * scale, (holder.info.height or target:GetHeight()) * scale)

		if not ns.IsMoved(holder:GetName()) then
			local _, isHeld = GetPoints(holder)
			holder:ClearAllPointsBase()
			if isHeld then
				target:ClearAllPoints()
				for _, point in ipairs(holder.points) do target:SetPoint(unpack(point, 1, 5)) end
			end

			if target:GetLeft() then
				holder:SetPointBase(edge, target, edge, 0, 0)
			else
				holder:SetPointBase('CENTER', UIParent, 'CENTER', 0, 0)
			end
		end
	end
end

-- Blizzard re-places some of these as it goes, also in combat.
function ns.HoldTargets()
	for _, holder in ipairs(holders) do
		local target = holder.heldFrame
		local _, relativeTo = holder:GetPoint()
		if ns.IsMoved(holder:GetName()) and relativeTo ~= target and not ns.IsPlacedByElvUI(target)
			and not (InCombatLockdown() and target:IsProtected()) then
			local points, isHeld = GetPoints(holder)
			if not isHeld or #points > 0 then
				holder.points = points
				target:ClearAllPoints()
				target:SetPoint(holder.edge, holder, holder.edge, 0, 0)
			end
		end
	end
end

local function CreateBox(holder)
	local box = CreateFrame('Frame', nil, holder, 'BackdropTemplate')
	box:SetAllPoints()
	box:SetFrameStrata('MEDIUM')
	box:SetFrameLevel(1000)
	box:SetBackdrop({ bgFile = 'Interface\\Buttons\\WHITE8X8', edgeFile = 'Interface\\Buttons\\WHITE8X8', edgeSize = 2 })
	box:SetBackdropColor(0, 0.55, 1, 0.3)
	box:SetBackdropBorderColor(0.35, 0.8, 1, 0.9)
	box:EnableMouse(true)
	box:RegisterForDrag('LeftButton')
	box:Hide()

	local label = box:CreateFontString(nil, 'OVERLAY', 'GameFontHighlight')
	label:SetPoint('CENTER')
	label:SetText(holder.info.label)

	box:SetScript('OnDragStart', function() holder:OnDragStart() end)
	box:SetScript('OnDragStop', function() holder:OnDragStop() end)
	box:SetScript('OnMouseUp', function(_, button)
		if button == 'RightButton' then holder:ResetToDefaultPosition() end
	end)
	box:SetScript('OnEnter', function(self)
		GameTooltip:SetOwner(self, 'ANCHOR_CURSOR')
		GameTooltip:SetText(holder.info.label)
		GameTooltip:AddLine('Right-click to reset to default position.', 1, 1, 1)
		GameTooltip:Show()
	end)
	box:SetScript('OnLeave', function() GameTooltip:Hide() end)
	return box
end

local function CreateHolder(info, target)
	local holder = CreateFrame('Frame', 'iscAnchor'..info.name, UIParent)
	holder.info, holder.heldFrame, holder.edge = info, target, info.edge or 'CENTER'
	holder:SetMovable(true)
	holder:SetClampedToScreen(true)
	holder:SetDontSavePosition(true)
	holder.SetPointBase, holder.ClearAllPointsBase = holder.SetPoint, holder.ClearAllPoints
	holder.ProcessMovementKey, holder.HasActiveChanges = nop, nop
	holder.Selection = CreateBox(holder)

	function holder:GetSystemName() return info.label end
	function holder:ResetToDefaultPosition() ns.BeforePanelChange() end

	function holder:OnDragStart()
		if InCombatLockdown() then return end

		ns.BeforePanelChange()
		if not ns.IsMoved(self:GetName()) then
			ns.PinInPlace(self)
			ns.HoldTargets()
		end
		self:StartMoving()
		self.isDragging = true
	end

	function holder:OnDragStop()
		self:StopMovingOrSizing()
		self.isDragging = false
	end

	return holder
end

local function ShowBoxes(shown)
	for _, holder in ipairs(holders) do holder.Selection:SetShown(shown and ns.CanLink(holder:GetName())) end
end

function ns.CreateExtras(register, onTargetMoved)
	for _, info in ipairs(EXTRAS) do
		local target = _G[info.name]
		if target then
			local holder = CreateHolder(info, target)
			holders[#holders + 1] = holder
			register(holder)
			hooksecurefunc(target, 'SetPoint', onTargetMoved)
		end
	end

	Manager:HookScript('OnShow', function()
		ShowBoxes(true)
		onTargetMoved()
	end)
	Manager:HookScript('OnHide', function() ShowBoxes(false) end)
end
