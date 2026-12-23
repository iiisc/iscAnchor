local addonName = ...
local E, _, _, P = unpack(ElvUI)
local ACH = E.Libs.ACH
local Sticky = E.Libs.SimpleSticky

local next, format, sort, concat, tinsert = next, format, sort, table.concat, tinsert

-- Only the relationships are stored ([child] = parent, by mover name). Positions stay in
-- E.db.movers as normal screen positions, so the layout survives without this addon.
P.iscAnchorLinks = {}

-- Without this ElvUI drops the links when a profile is exported or shared.
E:GetModule('Distributor').GeneratedKeys.profile.iscAnchorLinks = true

local function CollectLinked(name, found)
	for child, parent in next, E.db.iscAnchorLinks do
		if parent == name and not found[child] then
			found[child] = true
			CollectLinked(child, found)
		end
	end

	return found
end

local function GetFollowers(name)
	local followers = {}
	for child in next, CollectLinked(name, {}) do
		local holder = E.CreatedMovers[child] -- nil while the element is disabled
		if holder then followers[holder.mover] = true end
	end

	return followers
end

local function PlaceAndSave(mover, nudgeX, nudgeY)
	local x, y, point = E:CalculateMoverPoints(mover, nudgeX, nudgeY)
	mover:ClearAllPoints()
	mover:SetPoint(point, UIParent, point, x, y)
	E:SaveMoverPosition(mover.name)
end

local dragging = {} -- [dragged mover] = followers currently anchored to it

hooksecurefunc(Sticky, 'StartMoving', function(_, mover)
	local followers = GetFollowers(mover.name)
	if not next(followers) then return end

	-- An unmoved mover can still be anchored to one of its followers by ElvUI's default
	-- layout, which would make the anchoring below circular.
	local x, y = mover:GetCenter()
	mover:ClearAllPoints()
	mover:SetPoint('CENTER', UIParent, 'BOTTOMLEFT', x, y)

	for follower in next, followers do
		local fx, fy = follower:GetCenter()
		follower:ClearAllPoints()
		follower:SetPoint('CENTER', mover, 'CENTER', fx - x, fy - y)
	end

	-- Followers keep a constant distance, so snapping to them would never let go.
	local info = Sticky.data[mover]
	if info.frameList then
		local snapTo = {}
		for _, frame in next, info.frameList do
			if not followers[frame] then tinsert(snapTo, frame) end
		end
		info.frameList = snapTo
	end

	dragging[mover] = followers
end)

hooksecurefunc(Sticky, 'StopMoving', function(_, mover)
	local followers = dragging[mover]
	if not followers then return end

	dragging[mover] = nil

	-- Saved positions are rounded. Apply that to the parent before reading the followers,
	-- otherwise each is rounded on its own and the group drifts apart over time.
	PlaceAndSave(mover)
	E:SetMoverPoints(mover.name)

	for follower in next, followers do
		PlaceAndSave(follower)
		if follower.postdrag then
			follower.postdrag(follower, E:GetScreenQuadrant(follower))
		end
	end
end)

hooksecurefunc(E, 'NudgeMover', function(_, nudgeX, nudgeY)
	local mover = E.MoverNudgeFrame.child
	if not mover or Sticky.data[mover] then return end

	for follower in next, GetFollowers(mover.name) do
		PlaceAndSave(follower, nudgeX, nudgeY)
	end
end)

local selected

local function DisplayName(name)
	local holder = E:GetMoverHolder(name)
	return holder and holder.mover.textString or name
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

local function LinkList()
	local lines = {}
	for child, parent in next, E.db.iscAnchorLinks do
		tinsert(lines, format('%s  |cff1784d1>|r  %s', DisplayName(child), DisplayName(parent)))
	end
	sort(lines)

	return #lines > 0 and concat(lines, '\n') or 'No elements are linked.'
end

E.Libs.EP:RegisterPlugin(addonName, function()
	local group = ACH:Group('isc Anchor')
	E.Options.args.iscAnchor = group

	group.args.header = ACH:Header('isc Anchor', 1)
	group.args.help = ACH:Description('Anchor one element to another. Moving an element in Toggle Anchors also moves everything anchored to it. Moving an anchored element on its own only changes its distance to the group.', 2, 'medium')
	group.args.element = ACH:Select('Element', nil, 3, ElementValues, nil, nil, function() return selected end, function(_, value) selected = value end, nil, nil, true)
	group.args.parent = ACH:Select('Anchor To', nil, 4, ParentValues, nil, nil, function() return selected and E.db.iscAnchorLinks[selected] end, function(_, value) E.db.iscAnchorLinks[selected] = value end, function() return not selected end, nil, true)
	group.args.unlink = ACH:Execute('Unlink', nil, 5, function() E.db.iscAnchorLinks[selected] = nil end, nil, nil, nil, nil, nil, function() return not (selected and E.db.iscAnchorLinks[selected]) end)
	group.args.links = ACH:Group('Current Links', nil, 6)
	group.args.links.inline = true
	group.args.links.args.list = ACH:Description(LinkList, 1, 'medium')
end)
