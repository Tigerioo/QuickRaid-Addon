local _, QR = ...

-- Unified Taint-Safe World Map Teammate Pin Layer (5-man Virtual Party + 10/20/25/40-man Raid)
--   - Crimson SOS Ring: Teammate dead / requesting help
--   - Gold Ring: Raid Leader (in raid mode)
--   - Cyan Ring: Member currently online on an alt
--   - Dark Outline + Class Fill: Online scheduled main / party member
--   - Automatically hides when inside a real raid (never overlaps Blizzard's native raid blips)
QR.UI.WorldMapPins = {
    layer = nil,
    toggleBtn = nil,
    pins = {},
    visiblePins = {},
    hooked = false,
}

local CIRCLE_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"

local function getMapCanvas()
    if not WorldMapFrame then return nil end
    if WorldMapFrame.GetCanvas then
        local ok, canvas = pcall(WorldMapFrame.GetCanvas, WorldMapFrame)
        if ok and canvas then return canvas end
    end
    if WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child then
        return WorldMapFrame.ScrollContainer.Child
    end
    return WorldMapDetailFrame or WorldMapFrame
end

local function getViewedMapID()
    if not WorldMapFrame then return nil end
    if WorldMapFrame.GetMapID then
        local ok, mapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
        if ok and type(mapID) == "number" and mapID > 0 then
            return mapID
        end
    end
    return nil
end

local function getCanvasZoomFactor()
    if WorldMapFrame and WorldMapFrame.GetCanvasScale then
        local ok, s = pcall(WorldMapFrame.GetCanvasScale, WorldMapFrame)
        if ok and type(s) == "number" and s > 0.05 then
            return math.max(0.55, math.min(1.25, 1.0 / s))
        end
    end
    return 1.0
end

local function applyCircleMask(parent, tex)
    if parent.CreateMaskTexture and tex.AddMaskTexture then
        local mask = parent:CreateMaskTexture()
        mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(tex)
        tex:AddMaskTexture(mask)
        return mask
    end
    return nil
end

function QR.UI.WorldMapPins:CreatePin(index)
    local pin = CreateFrame("Button", nil, self.layer)
    pin:SetSize(16, 16)
    pin:EnableMouse(true)
    pin:RegisterForClicks("LeftButtonUp")
    pin:SetFrameLevel((self.layer:GetFrameLevel() or 10) + 5)

    local ring = pin:CreateTexture(nil, "BACKGROUND")
    ring:SetAllPoints(pin)
    ring:SetColorTexture(0.05, 0.06, 0.09, 0.96)
    applyCircleMask(pin, ring)
    pin._ring = ring

    local fill = pin:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetColorTexture(1, 1, 1, 1)
    applyCircleMask(pin, fill)
    pin._fill = fill

    local core = pin:CreateTexture(nil, "OVERLAY")
    core:SetSize(4, 4)
    core:SetPoint("CENTER", 0, 0)
    core:SetColorTexture(1.0, 0.94, 0.55, 1.0)
    applyCircleMask(pin, core)
    core:Hide()
    pin._core = core

    pin:SetScript("OnEnter", function(selfBtn)
        self:ShowPinTooltip(selfBtn)
    end)
    pin:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    pin:SetScript("OnClick", function(selfBtn)
        if selfBtn._member and IsControlKeyDown and IsControlKeyDown() then
            QR.State:WhisperMemberSmart(selfBtn._member.key)
        end
    end)

    pin:Hide()
    self.pins[index] = pin
    return pin
end

function QR.UI.WorldMapPins:ShowPinTooltip(hoveredPin)
    if not GameTooltip or not hoveredPin or not hoveredPin._member then return end

    local stacked = {}
    local hx, hy = hoveredPin._px or 0, hoveredPin._py or 0
    for i = 1, #self.visiblePins do
        local p = self.visiblePins[i]
        if p and p._member then
            local dx = (p._px or 0) - hx
            local dy = (p._py or 0) - hy
            if (dx * dx + dy * dy) <= 196 then
                stacked[#stacked + 1] = p
            end
        end
    end

    local isParty = QR.State:IsPartyMode()
    if #stacked <= 1 then
        local m = hoveredPin._member
        QR.Theme.ShowMemberTooltip(hoveredPin, m, QR.State.raid)
        if m.mapX and m.mapY then
            local zoneName = QR.Compat.GetMapName(m.mapID) or m.zone or "艾泽拉斯"
            GameTooltip:AddDoubleLine("精确坐标", string.format("%s (%.1f, %.1f)", zoneName, m.mapX * 100, m.mapY * 100),
                0.7, 0.7, 0.7, 0.55, 0.85, 1.0)
            GameTooltip:Show()
        end
        return
    end

    GameTooltip:SetOwner(hoveredPin, "ANCHOR_RIGHT")
    local headerText = isParty
        and string.format("|cFF52D1FFQuickRaid 虚拟小队 (%d 人在此处)|r", #stacked)
        or string.format("|cFFFFD100QuickRaid 虚拟团员 (%d 人在此处)|r", #stacked)
    GameTooltip:AddLine(headerText)
    for i = 1, #stacked do
        local m = stacked[i]._member
        local cc = QR.Compat.GetClassColor(m.classFile)
        local roleInfo = QR.ROLES[m.role] or QR.ROLES.DPS
        local disp = QR.Compat.DisplayName(m.name)
        local aliasPart = (m.alias and m.alias ~= "" and m.alias ~= disp) and ("(" .. m.alias .. ")") or ""
        local isRL = QR.State.raid and QR.Compat.SamePlayer(m.key, QR.State.raid.leader)
        local left = string.format("%s%s%s", (isRL and not isParty) and "|cFFFFD100[团长]|r " or "", disp, aliasPart)
        local right
        if m.dead then
            right = "|cFFFF4444阵亡求救|r"
        elseif isParty then
            right = (m.level and m.level > 0) and ("Lv." .. m.level) or roleInfo.label
        else
            right = string.format("第%d队 %s", m.group or 1, roleInfo.label)
        end
        if m.status == "alt_online" and m.activeChar then
            right = "|cFF38B6FF小号:" .. QR.Compat.DisplayName(m.activeChar) .. "|r · " .. right
        end
        GameTooltip:AddDoubleLine(left, right, cc.r, cc.g, cc.b, 0.85, 0.88, 0.95)
    end
    GameTooltip:AddLine("Ctrl+左键点击圆点可直接密语", 0.62, 0.68, 0.78)
    GameTooltip:Show()
end

function QR.UI.WorldMapPins:EnsureLayer()
    if self.layer then return true end
    local canvas = getMapCanvas()
    if not canvas then return false end

    local layer = CreateFrame("Frame", "QuickRaidWorldMapLayer", canvas)
    layer:SetAllPoints(canvas)
    layer:SetFrameLevel((canvas:GetFrameLevel() or 5) + 80)
    self.layer = layer

    local elapsedAcc = 0
    layer:SetScript("OnUpdate", function(_, elapsed)
        elapsedAcc = elapsedAcc + (elapsed or 0)
        if elapsedAcc < 0.30 then return end
        elapsedAcc = 0
        local z = getCanvasZoomFactor()
        if math.abs(z - (self._lastZoom or 1.0)) >= 0.04 then
            self._lastZoom = z
            for i = 1, #self.visiblePins do
                self.visiblePins[i]:SetScale(z)
            end
        end
    end)

    local parentForToggle = WorldMapFrame or canvas
    local tBtn = QR.Theme.CreateButton(parentForToggle, 138, 22, "虚拟团点位: 开", "secondary")
    tBtn:SetPoint("BOTTOMLEFT", parentForToggle, "BOTTOMLEFT", 14, 14)
    tBtn:SetFrameStrata("HIGH")
    tBtn:SetScript("OnClick", function()
        local cur = QR.State.db.settings.showWorldMapPins ~= false
        QR.State.db.settings.showWorldMapPins = not cur
        self:Refresh()
    end)
    tBtn:Hide()
    self.toggleBtn = tBtn

    if not self.hooked and WorldMapFrame then
        self.hooked = true
        if WorldMapFrame.HookScript then
            WorldMapFrame:HookScript("OnShow", function()
                if QR.State.raid and not QR.State.isDemoMode then
                    QR.State:ReportLocationIfChanged(true)
                    if QR.State:IsLeader() then QR.State:FlushLocationBroadcast() end
                end
                self:Refresh()
            end)
            WorldMapFrame:HookScript("OnHide", function()
                if self.layer then self.layer:Hide() end
                if self.toggleBtn then self.toggleBtn:Hide() end
            end)
        end
        if hooksecurefunc then
            if WorldMapFrame.OnMapChanged then
                hooksecurefunc(WorldMapFrame, "OnMapChanged", function() self:Refresh() end)
            end
            if WorldMapFrame.SetMapID then
                hooksecurefunc(WorldMapFrame, "SetMapID", function() self:Refresh() end)
            end
        end
    end

    return true
end

function QR.UI.WorldMapPins:Init()
    self:EnsureLayer()
    QR.Events:On("MAP_POSITIONS_UPDATED", function() self:Refresh() end)
    QR.Events:On("STATE_CHANGED", function() self:Refresh() end)
end

function QR.UI.WorldMapPins:HideAllPins()
    for i = 1, #self.pins do
        self.pins[i]:Hide()
        self.pins[i]._member = nil
    end
    self.visiblePins = {}
end

function QR.UI.WorldMapPins:Refresh()
    if not self:EnsureLayer() then return end

    local raid = QR.State.raid
    local hideForRealRaid = QR.State.db and QR.State.db.settings
        and QR.State.db.settings.autoHideInRealRaid
        and QR.Compat.IsInRealRaid()
        and not QR.State.isDemoMode

    if not raid or hideForRealRaid or not QR.Compat.IsWorldMapShown() then
        self:HideAllPins()
        self.layer:Hide()
        if self.toggleBtn then self.toggleBtn:Hide() end
        return
    end

    local isParty = QR.State:IsPartyMode()
    local showPins = (QR.State.db.settings.showWorldMapPins ~= false)
    local modeLabel = isParty and "小队点位" or "虚拟团点位"
    if self.toggleBtn then
        self.toggleBtn:Show()
        self.toggleBtn:SetActiveStyle(showPins)
    end

    if not showPins then
        self:HideAllPins()
        self.layer:Hide()
        if self.toggleBtn then self.toggleBtn:SetLabel(modeLabel .. ": 关") end
        return
    end

    local viewedMapID = getViewedMapID()
    local canvas = getMapCanvas()
    local cw = (canvas and canvas.GetWidth and canvas:GetWidth()) or 0
    local ch = (canvas and canvas.GetHeight and canvas:GetHeight()) or 0
    if not viewedMapID or cw <= 10 or ch <= 10 then
        self:HideAllPins()
        self.layer:Hide()
        if self.toggleBtn then self.toggleBtn:SetLabel(modeLabel .. " (0)") end
        return
    end

    self.layer:Show()
    self:HideAllPins()

    local zoomScale = getCanvasZoomFactor()
    self._lastZoom = zoomScale
    local count = 0

    local myMember = QR.State:GetMyMember()
    local myKey = myMember and myMember.key or nil
    for _, m in pairs(raid.members) do
        local isSelf = myKey and QR.Compat.SamePlayer(m.key, myKey)
        local isActiveStatus = (m.status == "online" or m.status == "alt_online" or m.status == "busy")
        if not isSelf and isActiveStatus and not m.inInstance and m.mapID and m.mapX and m.mapY then
            local tx, ty = QR.Compat.TranslateMapPosition(m.mapID, m.mapX, m.mapY, viewedMapID)
            if tx and ty then
                count = count + 1
                local pin = self.pins[count] or self:CreatePin(count)
                local px, py = tx * cw, ty * ch
                pin._member = m
                pin._px, pin._py = px, py

                local isRL = QR.Compat.SamePlayer(m.key, raid.leader)
                local dispCls = (m.status == "alt_online" and m.activeClass) or m.classFile
                local cc = QR.Compat.GetClassColor(dispCls)
                pin:SetScale(zoomScale)

                if m.dead then
                    pin:SetSize(19, 19)
                    pin._ring:SetColorTexture(0.98, 0.20, 0.20, 1.0)
                    pin._fill:SetColorTexture(0.35, 0.06, 0.06, 1.0)
                    pin._core:Show()
                elseif isRL and not isParty then
                    pin:SetSize(18, 18)
                    pin._ring:SetColorTexture(1.0, 0.82, 0.0, 1.0)
                    pin._fill:SetColorTexture(cc.r, cc.g, cc.b, 1.0)
                    pin._core:Show()
                elseif m.status == "alt_online" or isParty then
                    pin:SetSize(16, 16)
                    pin._ring:SetColorTexture(0.22, 0.78, 1.0, 1.0)
                    pin._fill:SetColorTexture(cc.r, cc.g, cc.b, 1.0)
                    pin._core:Hide()
                else
                    pin:SetSize(15, 15)
                    pin._ring:SetColorTexture(0.05, 0.06, 0.09, 0.96)
                    pin._fill:SetColorTexture(cc.r, cc.g, cc.b, 1.0)
                    pin._core:Hide()
                end

                pin:ClearAllPoints()
                pin:SetPoint("CENTER", self.layer, "TOPLEFT", px, -py)
                pin:Show()
                self.visiblePins[#self.visiblePins + 1] = pin
            end
        end
    end

    if self.toggleBtn then
        self.toggleBtn:SetLabel(string.format("%s (%d)", modeLabel, count))
    end
end
