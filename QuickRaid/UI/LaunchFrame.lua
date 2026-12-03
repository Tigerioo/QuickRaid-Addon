local _, QR = ...

-- Embedded Two-Stage Launch & Subgroup Sync Panel (Rendered inside ManagerFrame Tab 2!)
-- Eliminates stacked second window while keeping /qr launch & /click QuickRaidHardwareInviteBtn 100% compatible.
QR.UI.Launch = {
    container = nil,
    rows = {},
    scrollOffset = 0,
}

local VISIBLE_ROWS = 10

function QR.UI.Launch:BuildEmbedded(parent)
    if self.container then return self.container end

    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)

    -- Top 4-Step Workflow Strip
    local stepNames = {
        "1. 催切大号 / 吹集合号",
        "2. 满 2 人自动转团",
        "3. 批量拉进真实团队",
        "4. 脱战一键同步小队",
    }
    f._stepCards = {}
    for i = 1, 4 do
        local sc = CreateFrame("Frame", nil, f, "BackdropTemplate")
        sc:SetSize(208, 44)
        sc:SetPoint("TOPLEFT", (i - 1) * 216, 0)
        QR.Theme.ApplyCardStyle(sc, { 0.09, 0.11, 0.16, 0.95 }, QR.Theme.COLORS.dimBorder)

        local st = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        st:SetPoint("TOPLEFT", 8, -6)
        st:SetText(stepNames[i])
        sc._title = st

        local sd = sc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        sd:SetPoint("BOTTOMLEFT", 8, 6)
        sd:SetText("待执行")
        sc._desc = sd
        f._stepCards[i] = sc
    end

    -- Left Queue Panel (516px wide)
    local qBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    qBox:SetPoint("TOPLEFT", 0, -52)
    qBox:SetSize(522, 412)
    QR.Theme.ApplyCardStyle(qBox, { 0.06, 0.08, 0.11, 0.96 }, QR.Theme.COLORS.dimBorder)
    qBox:EnableMouseWheel(true)
    qBox:SetScript("OnMouseWheel", function(_, delta)
        local maxOff = math.max(0, #QR.Bridge.queue - VISIBLE_ROWS)
        self.scrollOffset = math.max(0, math.min(maxOff, self.scrollOffset - delta))
        self:Refresh()
    end)

    local qHead = qBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    qHead:SetPoint("TOPLEFT", 10, -9)
    qHead:SetText("|cFFF3D27A实时真进组进度（滚轮翻页）|r")

    local qProg = qBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    qProg:SetPoint("TOPRIGHT", -10, -9)
    f._qProg = qProg

    local pbBg = CreateFrame("Frame", nil, qBox, "BackdropTemplate")
    pbBg:SetPoint("TOPLEFT", 10, -28)
    pbBg:SetPoint("TOPRIGHT", -10, -28)
    pbBg:SetHeight(10)
    QR.Theme.ApplyCardStyle(pbBg, { 0.04, 0.05, 0.08, 1 }, { 0.25, 0.28, 0.36, 1 })

    local pbFill = pbBg:CreateTexture(nil, "ARTWORK")
    pbFill:SetPoint("TOPLEFT", 1, -1)
    pbFill:SetPoint("BOTTOMLEFT", 1, 1)
    pbFill:SetWidth(2)
    pbFill:SetColorTexture(0.88, 0.70, 0.18, 1.0)
    f._pbFill = pbFill
    f._pbBg = pbBg

    for i = 1, VISIBLE_ROWS do
        local r = CreateFrame("Frame", nil, qBox, "BackdropTemplate")
        r:SetSize(502, 32)
        r:SetPoint("TOPLEFT", 10, -(46 + (i - 1) * 35))
        QR.Theme.ApplyCardStyle(r, { 0.10, 0.12, 0.17, 0.92 }, { 0.18, 0.20, 0.27, 0.85 })

        local rName = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rName:SetPoint("LEFT", 10, 0)
        rName:SetWidth(134)
        rName:SetJustifyH("LEFT")
        rName:SetWordWrap(false)
        r._name = rName

        local rGrp = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rGrp:SetPoint("LEFT", rName, "RIGHT", 6, 0)
        rGrp:SetWidth(42)
        r._grp = rGrp

        local rState = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rState:SetPoint("LEFT", rGrp, "RIGHT", 6, 0)
        rState:SetWidth(232)
        rState:SetJustifyH("LEFT")
        rState:SetWordWrap(false)
        r._state = rState

        local bOne = QR.Theme.CreateButton(r, 60, 22, "单邀", "secondary")
        bOne:SetPoint("RIGHT", -6, 0)
        bOne:SetScript("OnClick", function()
            if not r._item then return end
            if r._item.state == "alt_switching" then
                QR.State:PromptSwitchToMain(r._item.key)
            else
                QR.Bridge:InviteSingle(r._item, true)
            end
        end)
        r._btn = bOne
        self.rows[i] = r
    end

    -- Right Action Console (324px wide)
    local rBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    rBox:SetPoint("TOPLEFT", qBox, "TOPRIGHT", 10, 0)
    rBox:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(rBox, { 0.06, 0.08, 0.11, 0.96 }, QR.Theme.COLORS.goldBorder)

    local btnCall = QR.Theme.CreateButton(rBox, 300, 34, "1. 吹响集合号 (催小号切号 + 大号待命)", "gold")
    btnCall:SetPoint("TOPLEFT", 12, -14)
    btnCall:SetScript("OnClick", function()
        QR.Bridge:StartCallToArms("活动时间到，请小号速切大号，大号准备秒进团！")
    end)

    local btnOnlyAlts = QR.Theme.CreateButton(rBox, 300, 26, "仅提醒当前在线小号切大号", "cyan")
    btnOnlyAlts:SetPoint("TOPLEFT", 12, -54)
    btnOnlyAlts:SetScript("OnClick", function()
        QR.Bridge:PromptAllAltsToSwitch()
    end)
    f._btnOnlyAlts = btnOnlyAlts

    local modeLbl = rBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    modeLbl:SetPoint("TOPLEFT", 12, -94)
    modeLbl:SetText("拉人执行方式（遇暴雪保护自动切硬件连点）：")

    local btnModeA = QR.Theme.CreateButton(rBox, 146, 26, "模式A: 自动节流", "secondary")
    btnModeA:SetPoint("TOPLEFT", 12, -114)
    btnModeA:SetScript("OnClick", function()
        QR.State.db.settings.launchMode = "auto"
        self:Refresh()
    end)
    f._btnModeA = btnModeA

    local btnModeB = QR.Theme.CreateButton(rBox, 146, 26, "模式B: 硬件连点", "secondary")
    btnModeB:SetPoint("LEFT", btnModeA, "RIGHT", 8, 0)
    btnModeB:SetScript("OnClick", function()
        QR.State.db.settings.launchMode = "hw"
        QR.Bridge:StopAutoTicker()
        self:Refresh()
    end)
    f._btnModeB = btnModeB

    -- Preserve exact global button name for /click QuickRaidHardwareInviteBtn wheel macro!
    local bigBtn = QR.Theme.CreateButton(rBox, 300, 50, "2/3. 一键批量拉人进真团", "primary", "QuickRaidHardwareInviteBtn")
    bigBtn:SetPoint("TOPLEFT", 12, -152)
    bigBtn:SetScript("OnClick", function() QR.Bridge:OnLaunchButtonClick() end)
    f._bigBtn = bigBtn

    local grpRange = QR.Compat.GetMaxGroupRangeLabel()
    local syncBtn = QR.Theme.CreateButton(rBox, 300, 34, "4. 脱战一键还原真实 " .. grpRange, "gold")
    syncBtn:SetPoint("TOPLEFT", 12, -212)
    syncBtn:SetScript("OnClick", function() QR.Bridge:StartSubgroupSync() end)

    local refreshBtn = QR.Theme.CreateButton(rBox, 146, 24, "刷新进团状态", "secondary")
    refreshBtn:SetPoint("TOPLEFT", 12, -256)
    refreshBtn:SetScript("OnClick", function() QR.Bridge:BuildQueue() end)

    local backBtn = QR.Theme.CreateButton(rBox, 146, 24, "返回排班界面", "secondary")
    backBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 8, 0)
    backBtn:SetScript("OnClick", function() QR.UI.Manager:SelectTab("raid") end)

    local helpBox = CreateFrame("Frame", nil, rBox, "BackdropTemplate")
    helpBox:SetPoint("TOPLEFT", 12, -290)
    helpBox:SetPoint("BOTTOMRIGHT", -12, 12)
    QR.Theme.ApplyCardStyle(helpBox, { 0.09, 0.11, 0.15, 0.92 }, { 0.22, 0.25, 0.34, 0.9 })

    local helpTxt = helpBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    helpTxt:SetPoint("TOPLEFT", 10, -10)
    helpTxt:SetPoint("BOTTOMRIGHT", -10, 10)
    helpTxt:SetJustifyH("LEFT")
    helpTxt:SetJustifyV("TOP")
    helpTxt:SetText(string.format("|cFFF3D27A[%s] 合规开组要点：|r\n1. 先点「吹响集合号」，在线小号切回大号落地瞬间自动转绿待拉。\n2. 满 2 人自动转真团；模式 B 可绑宏 /click QuickRaidHardwareInviteBtn 滚轮拉全团。\n3. 全员进团后脱战点「还原真实 %s」即可自动分好小队。", QR.Compat.GetClientLabel(), grpRange))

    self.container = f

    QR.Events:On("LAUNCH_CHANGED", function() self:Refresh() end)
    QR.Events:On("STATE_CHANGED", function()
        if f:IsShown() and QR.State.raid and QR.State:IsLeader() then
            QR.Bridge:BuildQueue()
            self:Refresh()
        end
    end)

    return f
end

function QR.UI.Launch:Init()
    -- Embedded lazily/explicitly by QR.UI.Manager:Init()
end

function QR.UI.Launch:Show()
    if not QR.State.raid or not QR.State:IsLeader() then
        QR.Compat.PrintError("只有当前虚拟活动的团长可以打开一键开组控制台。")
        return
    end
    QR.Bridge:BuildQueue()
    self.scrollOffset = 0
    QR.UI.Manager:Show("launch")
end

function QR.UI.Launch:Refresh()
    local f = self.container
    if not f or not f:IsShown() then return end

    local total, joined, sent, pending, altWait, retry = QR.Bridge:GetProgressCounts()
    local inRaid = QR.Compat.IsInRealRaid()
    local mode = QR.State.db.settings.launchMode or "auto"

    f._btnModeA:SetActiveStyle(mode == "auto")
    f._btnModeB:SetActiveStyle(mode == "hw")
    f._btnOnlyAlts:SetLabel(string.format("仅催当前 %d 名在线小号切大号", altWait))

    local stageOrder = { IDLE = 0, CALLING = 1, SEEDING = 2, INVITING = 3, SYNCING = 4, DONE = 5 }
    local curOrd = stageOrder[QR.Bridge.stage] or 0
    local stepDescs = {
        (curOrd >= 1) and "|cFF38D36E已广播集合与切号|r" or (altWait > 0 and string.format("|cFF38B6FF有 %d 人正玩小号|r", altWait) or "通知全团准备"),
        (inRaid or curOrd >= 3) and "|cFF38D36E已转为团队|r" or (QR.Bridge:NeedsConvertToRaid() and "|cFFFFD100满2人待转团|r" or "满2人自动转团"),
        string.format("进团%d · 待拉%d · 小号%d", joined, pending + retry, altWait),
        (curOrd >= 5) and "|cFF38D36E小队已归位|r" or "脱战后一键分队",
    }
    for i = 1, 4 do
        local sc = f._stepCards[i]
        sc._desc:SetText(stepDescs[i])
        if curOrd > i then sc:SetBackdropBorderColor(0.22, 0.78, 0.42, 0.95)
        elseif curOrd == i then sc:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
        else sc:SetBackdropBorderColor(0.22, 0.26, 0.34, 0.9) end
    end

    local pct = (total > 0) and (joined / total) or 0
    local maxW = math.max(10, (f._pbBg:GetWidth() or 500) - 2)
    f._pbFill:SetWidth(math.max(2, math.floor(maxW * pct)))
    f._qProg:SetText(string.format("|cFF38D36E进团 %d|r/%d · |cFF38B6FF小号 %d|r · 待拉 %d", joined, total, altWait, pending + retry))

    local nextItem = QR.Bridge:GetNextPendingItem()
    if QR.Bridge:NeedsConvertToRaid() then
        f._bigBtn:SetLabel("满 2 人！点击转为真实团队 (ConvertToRaid)")
    elseif not nextItem then
        f._bigBtn:SetLabel(altWait > 0 and string.format("等待 %d 名小号切回大号...", altWait) or "所有就位大号已邀请完毕")
    elseif mode == "auto" then
        f._bigBtn:SetLabel(QR.Bridge.autoTicker and "批量邀请进行中（点击暂停）" or "2/3. 一键批量拉人进真团 (自动节流)")
    else
        f._bigBtn:SetLabel("点击邀请下一位：" .. QR.Compat.DisplayName(nextItem.name))
    end

    local stateLabels = {
        joined = "|cFF38D36E已进真实团队|r",
        sent = "|cFFF2BE35已发真邀请，等待接受...|r",
        pending = "|cFF9EA6B8大号就位，待邀请|r",
        alt_switching = "|cFF38B6FF正玩小号 · 等待切回大号|r",
        retry = "|cFFF08A38在任务小队/重试待拉|r",
    }
    for i = 1, VISIBLE_ROWS do
        local r = self.rows[i]
        local item = QR.Bridge.queue[self.scrollOffset + i]
        if item then
            r._item = item
            local disp = QR.Compat.DisplayName(item.name)
            local alias = (item.alias and item.alias ~= "" and item.alias ~= disp) and ("|cFF8A92A3(" .. item.alias .. ")|r") or ""
            r._name:SetText(QR.Compat.ColorizeName(disp, item.classFile) .. alias)
            r._grp:SetText("第" .. (item.group or 1) .. "队")
            local st = stateLabels[item.state] or item.state
            if item.state == "alt_switching" and item.activeChar then
                st = "|cFF38B6FF小号:" .. QR.Compat.DisplayName(item.activeChar) .. " (待切)|r"
            elseif item.inParty and item.state ~= "joined" then
                st = "|cFFF08A38在任务小队 · 待退队|r"
            elseif item.status == "noaddon" and item.state == "pending" then
                st = "|cFFA8B3C6无插件占位 · 待拉|r"
            end
            r._state:SetText(st)
            if item.state == "joined" then
                r._btn:Hide()
            elseif item.state == "alt_switching" then
                r._btn:SetLabel("催切号")
                r._btn:Show()
            else
                r._btn:SetLabel("单邀")
                r._btn:Show()
            end
            r:Show()
        else
            r._item = nil
            r:Hide()
        end
    end
end
