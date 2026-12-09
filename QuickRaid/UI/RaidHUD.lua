local _, QR = ...

-- Unified Adaptive On-Screen HUD (QuickRaidHUDFrame):
--   - Clean 2-row chrome:
--       Row 1 (26px): Title + Window controls ([面板] [锁] [-])
--       Row 2 (24px): Live status summary + Mode action buttons ([拉真队]/[转团本]/[队聊] or [活动码]/[开组]/[聊])
--   - Size == 5 (Virtual Party): Spacious single-column party cards (Lv / safe HP / micro XP / zone)
--   - Size >= 10 (Virtual Raid): Native Blizzard multi-column grid (10/20/25/40)
--   - BOTH modes share the collapsible bottom /q quick-chat & [坐标] bar!
--   - Strict Single-Window Rule: auto-hides whenever ManagerFrame is open.
QR.UI.RaidHUD = {
    frame = nil,
    groups = {},
    partyRows = {},
    dragGhost = nil,
    draggingKey = nil,
    manualHidden = false,
    chatBarOpen = false,
}

local GROUP_W = 116
local SLOT_H = 22
local SLOT_GAP = 2
local GROUP_HEADER_H = 16
local GROUP_H = GROUP_HEADER_H + 5 * (SLOT_H + SLOT_GAP) + 4
local GROUP_GAP = 5
local HEADER_H = 26
local SUB_H = 26
local PARTY_W = 312
local PARTY_ROW_H = 44
local PARTY_ROW_GAP = 4
local CHAT_BAR_H = 28
local STATUS_BAR_TEX = "Interface\\TargetingFrame\\UI-StatusBar"

function QR.UI.RaidHUD:Init()
    local f = CreateFrame("Frame", "QuickRaidHUDFrame", UIParent, "BackdropTemplate")
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    QR.Theme.ApplyCardStyle(f, QR.Theme.COLORS.hudBg, { 0.48, 0.38, 0.22, 0.88 })

    local pos = QR.State.db.settings.hudPos
    f:ClearAllPoints()
    f:SetPoint(pos.point or "TOPLEFT", UIParent, pos.relPoint or "TOPLEFT", pos.x or 18, pos.y or -120)
    f:SetScale(QR.State.db.settings.hudScale or 1.0)

    -- ==================== ROW 1: CLEAN TITLEBAR (26px) ====================
    local hdr = CreateFrame("Frame", nil, f, "BackdropTemplate")
    hdr:SetPoint("TOPLEFT", 3, -3)
    hdr:SetPoint("TOPRIGHT", -3, -3)
    hdr:SetHeight(HEADER_H)
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    QR.Theme.ApplyCardStyle(hdr, { 0.10, 0.09, 0.07, 0.94 }, { 0.55, 0.44, 0.24, 0.92 })
    hdr:SetScript("OnDragStart", function()
        if not QR.State.db.settings.hudLocked then f:StartMoving() end
    end)
    hdr:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint()
        QR.State.db.settings.hudPos = { point = p, relPoint = rp, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
    end)
    f._header = hdr

    local titleText = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleText:SetPoint("LEFT", 8, 0)
    titleText:SetJustifyH("LEFT")
    titleText:SetWordWrap(false)
    f._titleText = titleText

    -- Only lightweight window controls live in Row 1 (plenty of breathing room!)
    local btnCollapse = QR.Theme.CreateButton(hdr, 24, 20, "-", "secondary")
    btnCollapse:SetPoint("RIGHT", -4, 0)
    btnCollapse:SetScript("OnClick", function()
        QR.State.db.settings.hudCollapsed = not QR.State.db.settings.hudCollapsed
        self:Refresh()
    end)
    f._btnCollapse = btnCollapse

    local btnLock = QR.Theme.CreateButton(hdr, 28, 20, "锁", "secondary")
    btnLock:SetPoint("RIGHT", btnCollapse, "LEFT", -4, 0)
    btnLock:SetScript("OnClick", function()
        QR.State.db.settings.hudLocked = not QR.State.db.settings.hudLocked
        QR.Compat.Print(QR.State.db.settings.hudLocked and "悬浮框体位置已锁定。" or "悬浮框体已解锁，拖动顶部标题栏可移动位置。")
        self:Refresh()
    end)
    f._btnLock = btnLock

    local btnMgr = QR.Theme.CreateButton(hdr, 46, 20, "面板", "gold")
    btnMgr:SetPoint("RIGHT", btnLock, "LEFT", -4, 0)
    btnMgr:SetScript("OnClick", function() QR.UI.Manager:Show("raid") end)
    f._btnMgr = btnMgr

    local btnCols = QR.Theme.CreateButton(hdr, 38, 20, "4列", "secondary")
    btnCols:SetPoint("RIGHT", btnMgr, "LEFT", -4, 0)
    btnCols:SetScript("OnClick", function()
        local maxG = QR.State:GetMaxGroups()
        local cur = QR.State.db.settings.hudColumns or 4
        if maxG == 5 then
            QR.State.db.settings.hudColumns = (cur == 5) and 2 or 5
        else
            QR.State.db.settings.hudColumns = (cur >= 4) and 2 or 4
        end
        self:Refresh()
    end)
    f._btnCols = btnCols

    -- ==================== ROW 2: STATUS + QUICK ACTION BAR (26px) ====================
    local sub = CreateFrame("Frame", nil, f, "BackdropTemplate")
    sub:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -3)
    sub:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", 0, -3)
    sub:SetHeight(SUB_H)
    QR.Theme.ApplyCardStyle(sub, { 0.05, 0.06, 0.09, 0.90 }, { 0.22, 0.20, 0.15, 0.80 })
    f._subBar = sub

    local btnChat = QR.Theme.CreateButton(sub, 44, 20, "队聊", "cyan")
    btnChat:SetPoint("RIGHT", -4, 0)
    btnChat:SetScript("OnClick", function()
        self.chatBarOpen = not self.chatBarOpen
        self:Refresh()
        if self.chatBarOpen and f._chatInput then
            f._chatInput:SetFocus()
        end
    end)
    f._btnChat = btnChat

    -- 5-man Party-mode actions (Row 2 right, crisp 5px spacing!)
    local btnUpgrade = QR.Theme.CreateButton(sub, 56, 20, "转团本", "gold")
    btnUpgrade:SetPoint("RIGHT", btnChat, "LEFT", -5, 0)
    btnUpgrade:SetScript("OnClick", function()
        if QR.UI.Manager then
            QR.UI.Manager.showUpgradeDrawer = true
            QR.UI.Manager:Show("raid")
        end
    end)
    btnUpgrade:Hide()
    f._btnUpgrade = btnUpgrade

    local btnRealParty = QR.Theme.CreateButton(sub, 56, 20, "拉真队", "primary")
    btnRealParty:SetPoint("RIGHT", btnUpgrade, "LEFT", -5, 0)
    btnRealParty:SetScript("OnClick", function()
        QR.State:InviteOnlinePartyToRealGroup()
    end)
    btnRealParty:Hide()
    f._btnRealParty = btnRealParty

    -- Raid-mode actions (Row 2 right, crisp 5px spacing!)
    local btnLaunch = QR.Theme.CreateButton(sub, 46, 20, "开组", "primary")
    btnLaunch:SetPoint("RIGHT", btnChat, "LEFT", -5, 0)
    btnLaunch:SetScript("OnClick", function() QR.UI.Launch:Show() end)
    btnLaunch:Hide()
    f._btnLaunch = btnLaunch

    local btnCode = QR.Theme.CreateButton(sub, 56, 20, "活动码", "cyan")
    btnCode:SetPoint("RIGHT", btnLaunch, "LEFT", -5, 0)
    btnCode:SetScript("OnClick", function()
        local code, err = QR.State:ExportActivityCode()
        if code then
            QR.UI.Dialogs:ShowCopyCode("复制活动码 · 发微信群/YY", "团员粘贴此码即可一键自助加入：", code)
        elseif err then
            QR.Compat.PrintError(err)
        end
    end)
    btnCode:Hide()
    f._btnCode = btnCode

    local subText = sub:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("LEFT", 8, 0)
    subText:SetPoint("RIGHT", btnChat, "LEFT", -6, 0)
    subText:SetJustifyH("LEFT")
    subText:SetWordWrap(false)
    f._subText = subText

    -- Drag ghost (for raid mode)
    local ghost = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    ghost:SetSize(GROUP_W - 4, SLOT_H)
    ghost:SetFrameStrata("TOOLTIP")
    QR.Theme.ApplyCardStyle(ghost, { 0.22, 0.18, 0.10, 0.95 }, QR.Theme.COLORS.goldBright)
    local gTxt = ghost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gTxt:SetPoint("CENTER", 0, 0)
    ghost._text = gTxt
    ghost:Hide()
    self.dragGhost = ghost

    -- ==================== MODE A: 5-MAN VIRTUAL PARTY LIST ====================
    local partyBox = CreateFrame("Frame", nil, f)
    partyBox:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -4)
    partyBox:SetSize(PARTY_W - 6, 5 * PARTY_ROW_H + 4 * PARTY_ROW_GAP)
    partyBox:Hide()
    f._partyBox = partyBox

    self.partyRows = {}
    for i = 1, 5 do
        local row = CreateFrame("Button", nil, partyBox, "BackdropTemplate")
        row:SetSize(PARTY_W - 6, PARTY_ROW_H)
        row:SetPoint("TOPLEFT", 0, -((i - 1) * (PARTY_ROW_H + PARTY_ROW_GAP)))
        QR.Theme.ApplyCardStyle(row, { 0.07, 0.09, 0.13, 0.94 }, { 0.18, 0.22, 0.30, 0.92 })
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetPoint("TOPLEFT", 1, -1)
        stripe:SetPoint("BOTTOMLEFT", 1, 1)
        stripe:SetWidth(3)
        row._stripe = stripe

        local hpBar = row:CreateTexture(nil, "ARTWORK")
        hpBar:SetPoint("TOPLEFT", 4, -1)
        hpBar:SetPoint("BOTTOMLEFT", 4, 3)
        hpBar:SetWidth(PARTY_W - 12)
        hpBar:SetTexture(STATUS_BAR_TEX)
        row._hpBar = hpBar

        local hpShade = row:CreateTexture(nil, "ARTWORK", nil, 1)
        hpShade:SetPoint("TOPLEFT", 4, -1)
        hpShade:SetPoint("BOTTOMRIGHT", -1, 3)
        hpShade:SetColorTexture(0, 0, 0, 0.44)
        row._hpShade = hpShade

        local xpBar = row:CreateTexture(nil, "OVERLAY")
        xpBar:SetPoint("BOTTOMLEFT", 4, 1)
        xpBar:SetHeight(2)
        xpBar:SetWidth(1)
        xpBar:SetColorTexture(0.68, 0.36, 0.98, 0.95)
        xpBar:Hide()
        row._xpBar = xpBar

        local lvTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lvTxt:SetPoint("TOPLEFT", 9, -5)
        lvTxt:SetWidth(40)
        lvTxt:SetJustifyH("LEFT")
        row._lvTxt = lvTxt

        local statusBadge = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        statusBadge:SetPoint("TOPRIGHT", -8, -5)
        statusBadge:SetJustifyH("RIGHT")
        row._statusBadge = statusBadge

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", lvTxt, "RIGHT", 2, 0)
        nameTxt:SetPoint("RIGHT", statusBadge, "LEFT", -6, 0)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row._nameTxt = nameTxt

        local hpTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hpTxt:SetPoint("BOTTOMRIGHT", -8, 6)
        hpTxt:SetJustifyH("RIGHT")
        row._hpTxt = hpTxt

        local zoneTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        zoneTxt:SetPoint("BOTTOMLEFT", 9, 6)
        zoneTxt:SetPoint("RIGHT", hpTxt, "LEFT", -8, 0)
        zoneTxt:SetJustifyH("LEFT")
        zoneTxt:SetWordWrap(false)
        row._zoneTxt = zoneTxt

        row:SetScript("OnEnter", function(selfBtn)
            if selfBtn._member then
                QR.Theme.ShowMemberTooltip(selfBtn, selfBtn._member, QR.State.raid)
            end
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(selfBtn, button)
            local m = selfBtn._member
            if not m then return end
            if button == "LeftButton" and IsControlKeyDown and IsControlKeyDown() then
                QR.State:WhisperMemberSmart(m.key)
            elseif button == "RightButton" and QR.State:IsLeader() then
                if IsShiftKeyDown and IsShiftKeyDown() then
                    QR.State:KickMember(m.key)
                else
                    local order = { TANK = "HEALER", HEALER = "DPS", DPS = "TANK" }
                    QR.State:SetMemberRole(m.key, order[m.role] or "DPS")
                end
            end
        end)

        row:Hide()
        self.partyRows[i] = row
    end

    -- ==================== MODE B: 10/20/25/40 RAID GRID ====================
    local grid = CreateFrame("Frame", nil, f)
    grid:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -4)
    f._grid = grid

    for g = 1, 8 do
        local gBox = CreateFrame("Frame", nil, grid, "BackdropTemplate")
        gBox:SetSize(GROUP_W, GROUP_H)
        QR.Theme.ApplyCardStyle(gBox, { 0.04, 0.05, 0.07, 0.82 }, { 0.18, 0.20, 0.26, 0.85 })
        gBox._groupIndex = g

        local gHead = gBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        gHead:SetPoint("TOPLEFT", 4, -2)
        gBox._head = gHead

        local gCount = gBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        gCount:SetPoint("TOPRIGHT", -4, -2)
        gBox._count = gCount

        gBox._slots = {}
        for s = 1, 5 do
            local row = CreateFrame("Button", nil, gBox, "BackdropTemplate")
            row:SetSize(GROUP_W - 4, SLOT_H)
            row:SetPoint("TOPLEFT", 2, -(GROUP_HEADER_H + (s - 1) * (SLOT_H + SLOT_GAP)))
            QR.Theme.ApplyCardStyle(row, { 0.08, 0.09, 0.12, 0.90 }, { 0.12, 0.14, 0.18, 0.9 })
            row._groupIndex = g
            row._slotIndex = s
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:RegisterForDrag("LeftButton")

            local barTex = row:CreateTexture(nil, "ARTWORK")
            barTex:SetPoint("TOPLEFT", 1, -1)
            barTex:SetPoint("BOTTOMRIGHT", -1, 1)
            barTex:SetTexture(STATUS_BAR_TEX)
            row._barTex = barTex

            local shade = row:CreateTexture(nil, "ARTWORK", nil, 1)
            shade:SetPoint("TOPLEFT", 1, -1)
            shade:SetPoint("BOTTOMRIGHT", -1, 1)
            shade:SetColorTexture(0, 0, 0, 0.30)
            row._shade = shade

            local roleTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            roleTxt:SetPoint("LEFT", 4, 0)
            roleTxt:SetWidth(12)
            roleTxt:SetJustifyH("CENTER")
            row._roleTxt = roleTxt

            local dot = row:CreateTexture(nil, "OVERLAY")
            dot:SetSize(6, 6)
            dot:SetPoint("RIGHT", -4, 0)
            row._dot = dot

            local tagTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            tagTxt:SetPoint("RIGHT", dot, "LEFT", -3, 0)
            tagTxt:SetJustifyH("RIGHT")
            row._tagTxt = tagTxt

            local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameTxt:SetPoint("LEFT", roleTxt, "RIGHT", 2, 0)
            nameTxt:SetPoint("RIGHT", tagTxt, "LEFT", -2, 0)
            nameTxt:SetJustifyH("LEFT")
            nameTxt:SetWordWrap(false)
            row._nameTxt = nameTxt

            row:SetScript("OnEnter", function(selfBtn)
                if selfBtn._member then
                    QR.Theme.ShowMemberTooltip(selfBtn, selfBtn._member, QR.State.raid)
                end
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)

            row:SetScript("OnDragStart", function(selfBtn)
                if not QR.State:IsLeader() or not selfBtn._member then return end
                self.draggingKey = selfBtn._member.key
                self.dragGhost._text:SetText("换队: " .. QR.Compat.ColorizeName(QR.Compat.DisplayName(selfBtn._member.name), selfBtn._member.classFile))
                self.dragGhost:Show()
                self.dragGhost:SetScript("OnUpdate", function(gf)
                    if GetCursorPosition then
                        local cx, cy = GetCursorPosition()
                        local scale = UIParent:GetEffectiveScale() or 1
                        gf:ClearAllPoints()
                        gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / scale, cy / scale)
                    end
                end)
            end)

            row:SetScript("OnDragStop", function()
                if not self.draggingKey then return end
                local dragged = self.draggingKey
                self.draggingKey = nil
                self.dragGhost:SetScript("OnUpdate", nil)
                self.dragGhost:Hide()

                local maxG = QR.State:GetMaxGroups()
                for tg = 1, maxG do
                    local tbBox = self.groups[tg]
                    if tbBox and tbBox:IsShown() then
                        for ts = 1, 5 do
                            local tSlot = tbBox._slots[ts]
                            if tSlot and tSlot.IsMouseOver and tSlot:IsMouseOver() then
                                QR.State:MoveOrSwapMember(dragged, tg, ts)
                                return
                            end
                        end
                        if tbBox.IsMouseOver and tbBox:IsMouseOver() then
                            QR.State:MoveOrSwapMember(dragged, tg, nil)
                            return
                        end
                    end
                end
            end)

            row:SetScript("OnClick", function(selfBtn, button)
                local m = selfBtn._member
                if not m then return end
                if button == "LeftButton" and IsControlKeyDown and IsControlKeyDown() then
                    QR.State:WhisperMemberSmart(m.key)
                    return
                end
                if button == "RightButton" and QR.State:IsLeader() then
                    if IsShiftKeyDown and IsShiftKeyDown() then
                        QR.State:KickMember(m.key)
                    elseif m.status == "alt_online" then
                        QR.State:PromptSwitchToMain(m.key)
                    else
                        local order = { TANK = "HEALER", HEALER = "DPS", DPS = "TANK" }
                        QR.State:SetMemberRole(m.key, order[m.role] or "DPS")
                    end
                end
            end)

            gBox._slots[s] = row
        end
        self.groups[g] = gBox
    end

    -- ==================== SHARED BOTTOM /q QUICK CHAT BAR (28px) ====================
    local chatBar = CreateFrame("Frame", nil, f, "BackdropTemplate")
    chatBar:SetPoint("BOTTOMLEFT", 3, 3)
    chatBar:SetPoint("BOTTOMRIGHT", -3, 3)
    chatBar:SetHeight(CHAT_BAR_H - 4)
    QR.Theme.ApplyCardStyle(chatBar, { 0.05, 0.07, 0.10, 0.96 }, { 0.24, 0.56, 0.78, 0.92 })
    chatBar:Hide()
    f._chatBar = chatBar

    local btnPos = QR.Theme.CreateButton(chatBar, 42, 20, "坐标", "secondary")
    btnPos:SetPoint("LEFT", 3, 0)
    btnPos:SetScript("OnClick", function()
        QR.State:SendGroupChat("pos")
    end)

    local btnSend = QR.Theme.CreateButton(chatBar, 42, 20, "发送", "cyan")
    btnSend:SetPoint("RIGHT", -3, 0)

    local chatIn = QR.Theme.CreateInput(chatBar, 140, 20, "/q 发队聊消息...")
    chatIn:ClearAllPoints()
    chatIn:SetPoint("LEFT", btnPos, "RIGHT", 4, 0)
    chatIn:SetPoint("RIGHT", btnSend, "LEFT", -4, 0)
    local function doQuickChat()
        local txt = QR.Compat.Trim(chatIn:GetText())
        if txt ~= "" then
            QR.State:SendGroupChat(txt)
            chatIn:SetText("")
        end
        chatIn:ClearFocus()
    end
    btnSend:SetScript("OnClick", doQuickChat)
    chatIn:SetScript("OnEnterPressed", doQuickChat)
    f._chatInput = chatIn

    self.frame = f
    f:Hide()

    QR.Events:On("STATE_CHANGED", function()
        if QR.State.raid then self.manualHidden = false end
        self:Refresh()
    end)
    QR.Events:On("LAUNCH_CHANGED", function() self:Refresh() end)
end

function QR.UI.RaidHUD:ShowOnScreen(openChat)
    self.manualHidden = false
    if QR.State.db and QR.State.db.settings then
        QR.State.db.settings.hudCollapsed = false
    end
    if openChat then
        self.chatBarOpen = true
    end
    -- Strict single-window rule: close Manager window before displaying HUD
    if QR.UI.Manager and QR.UI.Manager.frame and QR.UI.Manager.frame:IsShown() then
        QR.UI.Manager.frame:Hide()
    end
    self:Refresh()
    if self.frame and self.frame:IsShown() then
        if self.frame.Raise then self.frame:Raise() end
        if openChat and self.frame._chatInput then
            self.frame._chatInput:SetFocus()
        end
    end
end

function QR.UI.RaidHUD:Toggle()
    if not self.frame then return end
    if self.frame:IsShown() then
        self.manualHidden = true
        self.frame:Hide()
    else
        self.manualHidden = false
        if QR.UI.Manager and QR.UI.Manager.frame and QR.UI.Manager.frame:IsShown() then
            QR.UI.Manager.frame:Hide()
        end
        self:Refresh()
    end
end

function QR.UI.RaidHUD:Refresh()
    local f = self.frame
    if not f then return end

    local raid = QR.State.raid
    if not raid or self.manualHidden then
        f:Hide()
        return
    end
    -- Strict single-window rule: automatically hide top-left HUD while main Manager window is open
    if QR.UI.Manager and QR.UI.Manager:IsShown() then
        f:Hide()
        return
    end
    if QR.State.db.settings.autoHideInRealRaid and QR.Compat.IsInRealRaid() and not QR.State.isDemoMode then
        f:Hide()
        return
    end

    local isParty = QR.State:IsPartyMode()
    local isLeader = QR.State:IsLeader()
    local total, online, altOnline, busy = QR.State:GetMemberCount()
    local myMember = QR.State:GetMyMember()
    local myMKey = myMember and myMember.key or nil
    local collapsed = QR.State.db.settings.hudCollapsed
    local chatExtraH = self.chatBarOpen and (CHAT_BAR_H + 3) or 0
    local chromeH = HEADER_H + SUB_H + 10

    f._btnCollapse:SetLabel(collapsed and "+" or "-")
    f._btnLock:SetActiveStyle(QR.State.db.settings.hudLocked)
    f._btnChat:SetActiveStyle(self.chatBarOpen)
    f._chatBar:SetShown(self.chatBarOpen)

    if isParty then
        -- ==================== 5-MAN VIRTUAL PARTY MODE ====================
        f._grid:Hide()
        f._btnCols:Hide()
        f._btnLaunch:Hide()
        f._btnCode:Hide()

        -- Row 1: Spacious title + 3 compact window controls ([面板] [锁] [-])
        f._titleText:ClearAllPoints()
        f._titleText:SetPoint("LEFT", f._header, "LEFT", 8, 0)
        f._titleText:SetPoint("RIGHT", f._btnMgr, "LEFT", -8, 0)

        -- Row 2: Compact status on left + spacious action buttons on right
        f._btnUpgrade:SetShown(isLeader)
        f._btnRealParty:SetShown(isLeader)
        local subLeftAnchor = isLeader and f._btnRealParty or f._btnChat
        f._subText:ClearAllPoints()
        f._subText:SetPoint("LEFT", f._subBar, "LEFT", 8, 0)
        f._subText:SetPoint("RIGHT", subLeftAnchor, "LEFT", -6, 0)

        local ordered = {}
        for _, m in pairs(raid.members) do ordered[#ordered + 1] = m end
        table.sort(ordered, function(a, b)
            local aRL = QR.Compat.SamePlayer(a.key, raid.leader)
            local bRL = QR.Compat.SamePlayer(b.key, raid.leader)
            if aRL ~= bRL then return aRL end
            return (a.slot or 9) < (b.slot or 9)
        end)

        local visibleCount = math.max(1, math.min(5, #ordered))
        local listH = visibleCount * PARTY_ROW_H + math.max(0, visibleCount - 1) * PARTY_ROW_GAP
        local frameH = collapsed and (chromeH + chatExtraH) or (chromeH + 4 + listH + 3 + chatExtraH)
        f:SetSize(PARTY_W, frameH)
        f:SetBackdropBorderColor(0.24, 0.58, 0.82, 0.95)
        f._header:SetBackdropBorderColor(0.28, 0.68, 0.92, 0.95)

        f._titleText:SetText(string.format("|cFF52D1FF%s|r |cFFAEB6C8(%d/5)|r", raid.title, total))
        if raid.pendingJoin and not isLeader then
            f._subText:SetText(string.format("|cFFF2BE35连接 %s 中...|r", QR.Compat.DisplayName(raid.leader)))
        else
            local altStr = altOnline > 0 and string.format(" |cFF38B6FF+%d小|r", altOnline) or ""
            f._subText:SetText(string.format("|cFF38D36E%d在线|r%s", online + busy, altStr))
        end

        f._partyBox:SetShown(not collapsed)
        if not collapsed then
            local maxBarW = PARTY_W - 12
            for i = 1, 5 do
                local row = self.partyRows[i]
                local m = ordered[i]
                row._member = m
                if m then
                    local dispCls = (m.status == "alt_online" and m.activeClass) or m.classFile
                    local cc = QR.Compat.GetClassColor(dispCls)
                    local isMe = myMKey and QR.Compat.SamePlayer(m.key, myMKey)
                    local isRL = QR.Compat.SamePlayer(m.key, raid.leader)
                    local isOff = (m.status == "offline" or m.status == "waiting")

                    row._stripe:SetColorTexture(cc.r, cc.g, cc.b, isOff and 0.45 or 1.0)
                    row._lvTxt:SetText((m.level and m.level > 0) and string.format("|cFFFFD100Lv.%d|r", m.level) or "|cFF8A92A3Lv.?|r")

                    local disp = QR.Compat.DisplayName((m.status == "alt_online" and m.activeChar) or m.name)
                    local aliasLabel = (m.alias and m.alias ~= "" and m.alias ~= disp) and (m.alias .. "(" .. disp .. ")") or disp
                    row._nameTxt:SetText((isRL and "|cFFFFD100*|r" or "") .. QR.Compat.ColorizeName(aliasLabel, dispCls))

                    local badge = ""
                    local hpRatio = 1.0
                    local hpColorR, hpColorG, hpColorB, hpColorA = cc.r * 0.72, cc.g * 0.72, cc.b * 0.72, 0.86
                    local hpText = ""

                    if isOff then
                        badge = "|cFF7A8291离线|r"
                        hpRatio = 0.01
                        hpText = "离线"
                        row:SetBackdropBorderColor(0.16, 0.18, 0.24, 0.80)
                    elseif m.dead then
                        badge = "|cFFFF4444阵亡|r"
                        hpRatio = 1.0
                        hpColorR, hpColorG, hpColorB, hpColorA = 0.65, 0.10, 0.10, 0.85
                        hpText = "|cFFFF5555求救|r"
                        row:SetBackdropBorderColor(0.98, 0.22, 0.22, 1.0)
                    else
                        if m.inCombat then
                            badge = "|cFFF08A38战斗中|r"
                            row:SetBackdropBorderColor(0.94, 0.54, 0.22, 1.0)
                        elseif m.status == "alt_online" then
                            badge = "|cFF5ED0FF小号|r"
                            row:SetBackdropBorderColor(0.22, 0.74, 1.0, 1.0)
                        elseif m.inInstance then
                            badge = "|cFFFFE066副本|r"
                            row:SetBackdropBorderColor(isMe and 1.0 or 0.20, isMe and 0.86 or 0.24, isMe and 0.0 or 0.34, 0.95)
                        elseif m.inParty then
                            badge = "|cFF99D0FF真队|r"
                            row:SetBackdropBorderColor(isMe and 1.0 or 0.20, isMe and 0.86 or 0.24, isMe and 0.0 or 0.34, 0.95)
                        elseif isMe then
                            row:SetBackdropBorderColor(1.0, 0.86, 0.0, 1.0)
                        else
                            row:SetBackdropBorderColor(0.18, 0.22, 0.30, 0.92)
                        end

                        if m.hpPct ~= nil and m.hpPct >= 0 then
                            hpRatio = math.max(0.03, math.min(1.0, m.hpPct / 100))
                            hpText = m.hpPct .. "%"
                            if m.hpPct < 35 then
                                hpColorR, hpColorG, hpColorB, hpColorA = 0.82, 0.20, 0.18, 0.90
                            elseif m.hpPct < 70 then
                                hpColorR, hpColorG, hpColorB, hpColorA = 0.85, 0.56, 0.14, 0.88
                            end
                        else
                            -- Secret Value HP (WoW 12.x): render clean class-colored bar without misleading text
                            hpRatio = 1.0
                            hpText = ""
                        end
                    end

                    row._statusBadge:SetText(badge)
                    row._hpBar:SetWidth(math.max(2, math.floor(maxBarW * hpRatio)))
                    row._hpBar:SetVertexColor(hpColorR, hpColorG, hpColorB, hpColorA)
                    row._hpTxt:SetText(hpText)
                    row._zoneTxt:SetText(m.zone or "")

                    if not isOff and m.xpPct and m.xpPct > 0 then
                        row._xpBar:SetWidth(math.max(2, math.floor(maxBarW * math.min(1.0, m.xpPct / 100))))
                        row._xpBar:Show()
                    else
                        row._xpBar:Hide()
                    end
                    row:Show()
                else
                    row:Hide()
                end
            end
        end

        f:Show()
        return
    end

    -- ==================== 10/20/25/40 VIRTUAL RAID MODE ====================
    f._partyBox:Hide()
    f._btnUpgrade:Hide()
    f._btnRealParty:Hide()
    f:SetBackdropBorderColor(0.48, 0.38, 0.22, 0.88)
    f._header:SetBackdropBorderColor(0.55, 0.44, 0.24, 0.92)

    local maxG = QR.State:GetMaxGroups()
    local myGroup = myMember and myMember.group or 1

    local cols = QR.State.db.settings.hudColumns or 4
    if maxG <= 2 then
        cols = 2
    elseif maxG == 5 then
        cols = (cols == 2) and 2 or 5
    elseif cols > maxG then
        cols = maxG
    end
    local rows = math.ceil(maxG / cols)

    local gridW = cols * GROUP_W + (cols - 1) * GROUP_GAP
    local minW = isLeader and 376 or 276
    local frameW = collapsed and minW or math.max(minW, gridW + 8)
    local frameH = collapsed and (chromeH + chatExtraH) or (chromeH + 4 + rows * GROUP_H + (rows - 1) * GROUP_GAP + 3 + chatExtraH)

    f:SetSize(frameW, frameH)
    local showCols = (maxG > 2 and not collapsed)
    f._btnCols:SetShown(showCols)
    f._btnCols:SetLabel(cols .. "列")

    -- Row 1: Title + compact window controls ([列数] [面板] [锁] [-])
    local leftHdrAnchor = showCols and f._btnCols or f._btnMgr
    f._titleText:ClearAllPoints()
    f._titleText:SetPoint("LEFT", f._header, "LEFT", 8, 0)
    f._titleText:SetPoint("RIGHT", leftHdrAnchor, "LEFT", -8, 0)

    -- Row 2: Live status + RL actions ([活动码] [开组] [队聊])
    f._btnLaunch:SetShown(isLeader)
    f._btnCode:SetShown(isLeader)
    local leftSubAnchor = isLeader and f._btnCode or f._btnChat
    f._subText:ClearAllPoints()
    f._subText:SetPoint("LEFT", f._subBar, "LEFT", 8, 0)
    f._subText:SetPoint("RIGHT", leftSubAnchor, "LEFT", -6, 0)

    f._titleText:SetText(string.format("|cFFFFD100%s|r |cFFAEB6C8(%d人)|r", raid.title, raid.size))
    if raid.pendingJoin and not isLeader then
        f._subText:SetText(string.format("|cFFF2BE35连接团长 %s 中...|r", QR.Compat.DisplayName(raid.leader)))
    else
        local altStr = altOnline > 0 and string.format(" |cFF38B6FF+%d小|r", altOnline) or ""
        local groupPrefix = myMember and string.format("|cFFFFD100★%d队|r", myGroup) or "|cFFFFD100★场外|r"
        f._subText:SetText(string.format("%s · |cFF38D36E%d大|r%s/%d · %s", groupPrefix, online + busy, altStr, total, raid.startTime))
    end

    f._grid:SetShown(not collapsed)
    if not collapsed then
        local matrix = QR.State:GetGroupMatrix()

        for g = 1, 8 do
            local gBox = self.groups[g]
            if g <= maxG then
                local colIdx = (g - 1) % cols
                local rowIdx = math.floor((g - 1) / cols)
                gBox:ClearAllPoints()
                gBox:SetPoint("TOPLEFT", f._grid, "TOPLEFT", colIdx * (GROUP_W + GROUP_GAP), -(rowIdx * (GROUP_H + GROUP_GAP)))
                gBox:Show()

                local countInGroup = 0
                local isMyGroup = (myMember ~= nil and g == myGroup)
                if isMyGroup then
                    gBox:SetBackdropBorderColor(0.95, 0.78, 0.22, 1.0)
                    gBox._head:SetText("|cFFFFD100第" .. g .. "队 ★|r")
                else
                    gBox:SetBackdropBorderColor(0.20, 0.23, 0.30, 0.85)
                    gBox._head:SetText("|cFFD8C28B第" .. g .. "队|r")
                end

                for s = 1, 5 do
                    local row = gBox._slots[s]
                    local m = matrix[g] and matrix[g][s] or nil
                    row._member = m
                    if m then
                        countInGroup = countInGroup + 1
                        local cc = QR.Compat.GetClassColor(m.classFile)
                        local roleInfo = QR.ROLES[m.role] or QR.ROLES.DPS
                        local isMe = myMKey and QR.Compat.SamePlayer(m.key, myMKey)
                        local isRL = QR.Compat.SamePlayer(m.key, raid.leader)

                        if m.status == "offline" or m.status == "waiting" then
                            row._barTex:SetVertexColor(0.20, 0.22, 0.26, 0.58)
                            row._shade:SetColorTexture(0, 0, 0, 0.45)
                        elseif m.dead then
                            row._barTex:SetVertexColor(0.60, 0.12, 0.12, 0.88)
                            row._shade:SetColorTexture(0.15, 0, 0, 0.35)
                        elseif m.status == "alt_online" then
                            row._barTex:SetVertexColor(cc.r * 0.65, cc.g * 0.72, math.min(1, cc.b * 0.85 + 0.18), 0.90)
                            row._shade:SetColorTexture(0, 0.08, 0.16, 0.28)
                        elseif m.status == "noaddon" then
                            row._barTex:SetVertexColor(cc.r * 0.50, cc.g * 0.50, cc.b * 0.50, 0.78)
                            row._shade:SetColorTexture(0, 0, 0, 0.40)
                        else
                            row._barTex:SetVertexColor(cc.r * 0.85, cc.g * 0.85, cc.b * 0.85, 0.94)
                            row._shade:SetColorTexture(0, 0, 0, 0.28)
                        end

                        if m.dead then
                            row:SetBackdropBorderColor(0.98, 0.20, 0.20, 1.0)
                        elseif isMe then
                            row:SetBackdropBorderColor(1.0, 0.86, 0.0, 1.0)
                        elseif m.status == "alt_online" then
                            row:SetBackdropBorderColor(0.22, 0.74, 1.0, 1.0)
                        else
                            row:SetBackdropBorderColor(0.08, 0.09, 0.12, 0.95)
                        end

                        row._roleTxt:SetText("|c" .. roleInfo.hex .. roleInfo.short .. "|r")
                        local disp = QR.Compat.DisplayName(m.name)
                        row._nameTxt:SetText((isRL and "|cFFFFD100*|r" or "") .. disp)
                        if m.status == "offline" or m.status == "waiting" then
                            row._nameTxt:SetTextColor(0.65, 0.68, 0.74, 1.0)
                        else
                            row._nameTxt:SetTextColor(1.0, 1.0, 1.0, 1.0)
                        end

                        local tag = ""
                        if m.dead then
                            tag = "|cFFFF4444亡|r"
                        elseif m.status == "alt_online" then
                            tag = m.unverifiedAlt and "|cFFF08A38小?|r" or "|cFF5ED0FF小|r"
                        elseif m.readyState == "ready" then
                            tag = "|cFF38D36E就|r"
                        elseif m.status == "noaddon" then
                            tag = "|cFFD0D8E8无|r"
                        elseif m.inInstance then
                            tag = "|cFFFFE066本|r"
                        elseif m.inParty then
                            tag = "|cFF99D0FF队|r"
                        end
                        row._tagTxt:SetText(tag)

                        local sc = QR.Theme.GetStatusColor(m.status)
                        row._dot:SetColorTexture(sc[1], sc[2], sc[3], 1.0)
                        row._dot:Show()
                    else
                        row._barTex:SetVertexColor(0.08, 0.09, 0.12, 0.45)
                        row._shade:SetColorTexture(0, 0, 0, 0.25)
                        row:SetBackdropBorderColor(0.14, 0.16, 0.22, 0.5)
                        row._roleTxt:SetText("")
                        row._nameTxt:SetText("|cFF4A5060空位|r")
                        row._nameTxt:SetTextColor(0.4, 0.44, 0.52, 1.0)
                        row._tagTxt:SetText("")
                        row._dot:Hide()
                    end
                end
                gBox._count:SetText(countInGroup .. "/5")
            else
                gBox:Hide()
            end
        end
    end

    f:Show()
end
