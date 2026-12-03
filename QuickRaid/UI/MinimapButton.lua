local _, QR = ...

QR.UI.Minimap = {
    button = nil,
}

local function updateButtonPosition(btn, angleDeg)
    local rad = math.rad(angleDeg or 215)
    local radius = 80
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    btn:ClearAllPoints()
    if Minimap then
        btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
    else
        btn:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -140, -140)
    end
end

function QR.UI.Minimap:Init()
    local parent = Minimap or UIParent
    local btn = CreateFrame("Button", "QuickRaidMinimapButton", parent, "BackdropTemplate")
    btn:SetSize(30, 30)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    btn:SetBackdrop(QR.Theme.BACKDROP_CARD)
    btn:SetBackdropColor(0.46, 0.10, 0.10, 0.96)
    btn:SetBackdropBorderColor(0.95, 0.78, 0.30, 1.0)

    local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("CENTER", 0, 0)
    lbl:SetText("QR")
    lbl:SetTextColor(1.0, 0.86, 0.20, 1.0)
    btn._label = lbl

    updateButtonPosition(btn, QR.State.db.settings.minimapAngle)

    btn:SetScript("OnDragStart", function(selfBtn)
        selfBtn:SetScript("OnUpdate", function()
            if not Minimap or not GetCursorPosition then return end
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            QR.State.db.settings.minimapAngle = angle
            updateButtonPosition(selfBtn, angle)
        end)
    end)

    btn:SetScript("OnDragStop", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            QR.UI.Manager:Toggle()
        else
            if QR.State.raid then
                QR.UI.RaidHUD:Toggle()
            else
                QR.UI.Manager:Toggle()
            end
        end
    end)

    btn:SetScript("OnEnter", function(selfBtn)
        if not GameTooltip then return end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
        GameTooltip:AddLine(string.format("|cFFFFD100QuickRaid [%s]|r · 虚拟组队", QR.Compat.GetClientLabel()))
        GameTooltip:AddDoubleLine("我的称呼", QR.Identity:GetAlias(), 0.7, 0.7, 0.7, 1, 0.9, 0.5)
        if QR.Follows then
            local fTotal, fOnline = QR.Follows:GetCounts()
            if fTotal > 0 then
                GameTooltip:AddDoubleLine("我的关注", string.format("%d 在线 / 共 %d 人", fOnline, fTotal), 0.7, 0.7, 0.7, 0.35, 0.85, 1.0)
            end
        end
        if QR.State.raid then
            local total, online, altOnline, busy = QR.State:GetMemberCount()
            local me = QR.State:GetMyMember()
            if QR.State:IsPartyMode() then
                GameTooltip:AddDoubleLine("当前虚拟小队", string.format("%s (%d/5人)", QR.State.raid.title, total), 0.7, 0.7, 0.7, 0.35, 0.85, 1.0)
                GameTooltip:AddDoubleLine("在线状态", string.format("%d在线 + %d小号", online + busy, altOnline), 0.7, 0.7, 0.7, 0.22, 0.83, 0.43)
            else
                GameTooltip:AddDoubleLine("当前活动", string.format("%s (%d人)", QR.State.raid.title, QR.State.raid.size), 0.7, 0.7, 0.7, 1, 0.9, 0.5)
                GameTooltip:AddDoubleLine("在线状态", string.format("%d大号 + %d小号 / %d人", online + busy, altOnline, total), 0.7, 0.7, 0.7, 0.22, 0.83, 0.43)
                if me then
                    GameTooltip:AddDoubleLine("我的位置", "第 " .. (me.group or 1) .. " 队", 0.7, 0.7, 0.7, 1, 0.82, 0)
                end
            end
            GameTooltip:AddLine("左键：切换左上角轻量框体", 0.65, 0.7, 0.78)
            GameTooltip:AddLine("右键：打开 QuickRaid 主面板（自动暂隐悬浮框）", 0.65, 0.7, 0.78)
            GameTooltip:AddLine("提示：/q 发队聊，按 M 看世界地图队友点位", 0.45, 0.82, 1.0)
        else
            local joinedCnt = 0
            for _ in pairs(QR.State.db.joinedTeams) do joinedCnt = joinedCnt + 1 end
            GameTooltip:AddDoubleLine("已绑定永久团队", joinedCnt .. " 个", 0.7, 0.7, 0.7, 0.35, 0.82, 1.0)
            GameTooltip:AddLine("左键 / 右键：打开 QuickRaid 主面板", 0.65, 0.7, 0.78)
        end
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    self.button = btn
    QR.Events:On("STATE_CHANGED", function() self:Refresh() end)
    QR.Events:On("FOLLOWS_CHANGED", function() self:Refresh() end)
    QR.Events:On("TEAM_CHANGED", function() self:Refresh() end)
    self:Refresh()
end

function QR.UI.Minimap:Refresh()
    if not self.button then return end
    local raid = QR.State.raid
    if raid then
        if QR.State:IsPartyMode() then
            self.button._label:SetText("小队")
            self.button:SetBackdropColor(0.08, 0.34, 0.50, 0.98)
        else
            local me = QR.State:GetMyMember()
            self.button._label:SetText(me and (tostring(me.group or 1) .. "队") or "QR")
            self.button:SetBackdropColor(0.54, 0.12, 0.12, 0.98)
        end
    else
        self.button._label:SetText("QR")
        self.button:SetBackdropColor(0.16, 0.19, 0.26, 0.92)
    end
end
