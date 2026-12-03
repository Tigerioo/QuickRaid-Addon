local _, QR = ...

QR.UI = QR.UI or {}
QR.Theme = {}

QR.Theme.BACKDROP_PANEL = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

QR.Theme.BACKDROP_CARD = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    tile = false,
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

QR.Theme.COLORS = {
    panelBg    = { 0.08, 0.09, 0.12, 0.95 },
    hudBg      = { 0.04, 0.05, 0.07, 0.76 },
    headerBg   = { 0.15, 0.12, 0.08, 0.96 },
    cardBg     = { 0.10, 0.12, 0.16, 0.94 },
    slotBg     = { 0.11, 0.13, 0.18, 0.92 },
    goldBorder = { 0.65, 0.52, 0.28, 1.00 },
    goldBright = { 1.00, 0.82, 0.00, 1.00 },
    dimBorder  = { 0.22, 0.26, 0.34, 0.95 },
    online     = { 0.22, 0.83, 0.43, 1.00 },
    altOnline  = { 0.22, 0.71, 1.00, 1.00 },
    busy       = { 0.95, 0.75, 0.21, 1.00 },
    offline    = { 0.45, 0.48, 0.54, 1.00 },
    waiting    = { 0.40, 0.44, 0.52, 0.85 },
    noaddon    = { 0.64, 0.69, 0.78, 1.00 },
    orange     = { 0.94, 0.54, 0.22, 1.00 },
}

function QR.Theme.ApplyPanelStyle(frame, isHUD)
    if not frame.SetBackdrop then return end
    frame:SetBackdrop(QR.Theme.BACKDROP_PANEL)
    local bg = isHUD and QR.Theme.COLORS.hudBg or QR.Theme.COLORS.panelBg
    local bd = QR.Theme.COLORS.goldBorder
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4])
end

function QR.Theme.ApplyCardStyle(frame, bgColor, borderColor)
    if not frame.SetBackdrop then return end
    frame:SetBackdrop(QR.Theme.BACKDROP_CARD)
    local bg = bgColor or QR.Theme.COLORS.cardBg
    local bd = borderColor or QR.Theme.COLORS.dimBorder
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4])
end

function QR.Theme.CreateButton(parent, width, height, text, style, globalName)
    local btn = CreateFrame("Button", globalName, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    btn:SetBackdrop(QR.Theme.BACKDROP_CARD)

    local palette = {
        primary = {
            bg = { 0.50, 0.11, 0.11, 1.0 },
            hover = { 0.66, 0.15, 0.15, 1.0 },
            border = { 0.82, 0.65, 0.32, 1.0 },
            text = { 1.0, 0.84, 0.10, 1.0 },
        },
        gold = {
            bg = { 0.56, 0.40, 0.13, 1.0 },
            hover = { 0.68, 0.50, 0.18, 1.0 },
            border = { 0.92, 0.78, 0.44, 1.0 },
            text = { 1.0, 0.95, 0.80, 1.0 },
        },
        cyan = {
            bg = { 0.10, 0.32, 0.48, 1.0 },
            hover = { 0.14, 0.42, 0.62, 1.0 },
            border = { 0.36, 0.78, 1.00, 1.0 },
            text = { 0.90, 0.97, 1.00, 1.0 },
        },
        secondary = {
            bg = { 0.15, 0.18, 0.24, 1.0 },
            hover = { 0.22, 0.26, 0.34, 1.0 },
            border = { 0.44, 0.37, 0.25, 1.0 },
            text = { 0.90, 0.87, 0.80, 1.0 },
        },
        danger = {
            bg = { 0.34, 0.10, 0.10, 1.0 },
            hover = { 0.50, 0.14, 0.14, 1.0 },
            border = { 0.75, 0.30, 0.30, 1.0 },
            text = { 1.0, 0.72, 0.72, 1.0 },
        },
    }

    local p = palette[style or "secondary"] or palette.secondary
    btn._qrPalette = p
    btn:SetBackdropColor(p.bg[1], p.bg[2], p.bg[3], p.bg[4])
    btn:SetBackdropBorderColor(p.border[1], p.border[2], p.border[3], p.border[4])

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetText(text or "")
    fs:SetTextColor(p.text[1], p.text[2], p.text[3], p.text[4])
    btn._label = fs

    function btn:SetLabel(newText)
        self._label:SetText(newText or "")
    end

    function btn:SetActiveStyle(isActive)
        self._active = isActive and true or false
        if isActive then
            self:SetBackdropColor(0.26, 0.20, 0.10, 1.0)
            self:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
            self._label:SetTextColor(1.0, 0.86, 0.20, 1.0)
        else
            local pal = self._qrPalette
            self:SetBackdropColor(pal.bg[1], pal.bg[2], pal.bg[3], pal.bg[4])
            self:SetBackdropBorderColor(pal.border[1], pal.border[2], pal.border[3], pal.border[4])
            self._label:SetTextColor(pal.text[1], pal.text[2], pal.text[3], pal.text[4])
        end
    end

    btn:SetScript("OnEnter", function(self)
        if not self:IsEnabled() or self._active then return end
        local pal = self._qrPalette
        self:SetBackdropColor(pal.hover[1], pal.hover[2], pal.hover[3], pal.hover[4])
    end)
    btn:SetScript("OnLeave", function(self)
        if self._active then return end
        local pal = self._qrPalette
        self:SetBackdropColor(pal.bg[1], pal.bg[2], pal.bg[3], pal.bg[4])
    end)

    return btn
end

function QR.Theme.CreateInput(parent, width, height, placeholder)
    local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    box:SetSize(width, height)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetBackdrop(QR.Theme.BACKDROP_CARD)
    box:SetBackdropColor(0.05, 0.06, 0.09, 0.96)
    box:SetBackdropBorderColor(0.32, 0.36, 0.46, 1.0)

    local ph = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    ph:SetPoint("LEFT", 7, 0)
    ph:SetText(placeholder or "")
    box._placeholder = ph

    box:SetScript("OnTextChanged", function(self)
        ph:SetShown((self:GetText() or "") == "")
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEditFocusGained", function(self)
        self:SetBackdropBorderColor(0.85, 0.70, 0.35, 1.0)
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(0.32, 0.36, 0.46, 1.0)
    end)
    return box
end

function QR.Theme.CreateCheckbox(parent, labelText, initialChecked, onChanged)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetChecked(initialChecked and true or false)
    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 3, 0)
    lbl:SetText(labelText or "")
    cb._label = lbl
    cb:SetScript("OnClick", function(self)
        if onChanged then onChanged(self:GetChecked() and true or false) end
    end)
    return cb
end

function QR.Theme.GetStatusColor(status)
    if status == "online" then return QR.Theme.COLORS.online end
    if status == "alt_online" then return QR.Theme.COLORS.altOnline end
    if status == "busy" then return QR.Theme.COLORS.busy end
    if status == "noaddon" then return QR.Theme.COLORS.noaddon end
    if status == "waiting" then return QR.Theme.COLORS.waiting end
    return QR.Theme.COLORS.offline
end

function QR.Theme.GetStatusLabel(status)
    if status == "online" then return "|cFF38D36E大号在线|r" end
    if status == "alt_online" then return "|cFF38B6FF正玩小号 (在线)|r" end
    if status == "busy" then return "|cFFF2BE35副本/暂离|r" end
    if status == "noaddon" then return "|cFFA8B3C6无插件占位|r" end
    if status == "waiting" then return "|cFF8A92A3名单待上线|r" end
    return "|cFF7A8291已离线|r"
end

function QR.Theme.ShowMemberTooltip(owner, m, raid)
    if not GameTooltip or not m then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local cc = QR.Compat.GetClassColor(m.classFile)
    local roleInfo = QR.ROLES[m.role] or QR.ROLES.DPS
    local disp = QR.Compat.DisplayName(m.name)
    local title = disp
    if m.alias and m.alias ~= "" and m.alias ~= disp then
        title = title .. " |cFFFFD100(" .. m.alias .. ")|r"
    end
    if raid and QR.Compat.SamePlayer(m.key, raid.leader) then
        local roleTag = (raid.size == 5) and "[队长]" or "[团长]"
        title = title .. " |cFFFFD100" .. roleTag .. "|r"
    end
    GameTooltip:AddLine(title, cc.r, cc.g, cc.b)
    if raid and raid.size == 5 then
        local lvPart = (m.level and m.level > 0) and ("Lv." .. m.level .. " · ") or ""
        GameTooltip:AddDoubleLine("虚拟小队", string.format("%s%s · %s", lvPart, cc.label, roleInfo.label), 0.7, 0.7, 0.7, 0.45, 0.85, 1.0)
    else
        GameTooltip:AddDoubleLine("排班位置", string.format("第 %d 队 · %s · %s", m.group or 1, cc.label, roleInfo.label), 0.7, 0.7, 0.7, 1, 0.9, 0.5)
    end
    GameTooltip:AddDoubleLine("当前状态", QR.Theme.GetStatusLabel(m.status), 0.7, 0.7, 0.7, 1, 1, 1)

    if m.dead then
        GameTooltip:AddDoubleLine("生命状态", "|cFFFF4444阵亡求救中|r", 0.7, 0.7, 0.7, 1, 0.3, 0.3)
    elseif m.hpPct ~= nil then
        local hpTxt = (m.hpPct >= 0) and (tostring(m.hpPct) .. "%") or "战斗受限"
        local cbtTxt = m.inCombat and " |cFFF08A38(战斗中)|r" or ""
        GameTooltip:AddDoubleLine("生命值", hpTxt .. cbtTxt, 0.7, 0.7, 0.7, 0.35, 0.90, 0.55)
    end
    if m.level and m.level > 0 and m.xpPct and m.xpPct > 0 then
        GameTooltip:AddDoubleLine("升级进度", string.format("Lv.%d (%d%% XP)", m.level, m.xpPct), 0.7, 0.7, 0.7, 0.78, 0.62, 1.0)
    end

    if m.status == "alt_online" and m.activeChar then
        local ac = QR.Compat.GetClassColor(m.activeClass)
        GameTooltip:AddDoubleLine("当前在线小号", QR.Compat.DisplayName(m.activeChar) .. " (" .. ac.label .. ")", 0.7, 0.7, 0.7, 0.35, 0.82, 1.0)
        if m.unverifiedAlt then
            GameTooltip:AddLine("[提示] 陌生小号认领，请团长在排班面板核实确认", 0.95, 0.55, 0.22)
        end
    end
    if m.zone and m.zone ~= "" then
        GameTooltip:AddDoubleLine("所在地图", m.zone, 0.7, 0.7, 0.7, 0.85, 0.88, 0.95)
    end
    if m.mapID and m.mapX and m.mapY then
        local mapName = QR.Compat.GetMapName(m.mapID)
        local coordStr = string.format("%.1f, %.1f", m.mapX * 100, m.mapY * 100)
        if mapName and mapName ~= "" then coordStr = mapName .. " (" .. coordStr .. ")" end
        GameTooltip:AddDoubleLine("大地图坐标", coordStr, 0.7, 0.7, 0.7, 0.45, 0.82, 1.0)
    end
    if m.inParty then
        GameTooltip:AddLine("提示：正在普通小队中（开组前自动提醒退队）", 0.45, 0.75, 1.0)
    end
    if m.readyState == "ready" then
        GameTooltip:AddLine("就位确认：已就绪", 0.22, 0.83, 0.43)
    elseif m.readyState == "late" then
        GameTooltip:AddLine("就位确认：晚 5 分钟", 0.95, 0.75, 0.21)
    end
    if QR.State:IsLeader() then
        if m.status == "alt_online" then
            GameTooltip:AddLine("左键拖动换队 · 右键催切大号 · Ctrl+左键密语其小号", 0.55, 0.78, 0.95)
        else
            GameTooltip:AddLine("左键拖动换队 · 右键切职责 · Ctrl+左键密语 · Shift+右键移出", 0.62, 0.66, 0.75)
        end
    else
        GameTooltip:AddLine("Ctrl+左键可直接密语对方当前在线角色", 0.62, 0.66, 0.75)
    end
    GameTooltip:Show()
end
