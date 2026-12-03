local _, QR = ...

-- QuickRaid v2.0 Unified Single-Window Controller (Role-Separated & Overlap-Free):
--   1. No active group      -> Compact 2-Choice Home (620x468): "我是团员" | "发起组队 / 开团"
--   2. Active 5-man Party   -> Sleek Party View (786x490): 5 live cards + /q chat + inline Raid Upgrade Drawer
--   3. Active Raid (Member) -> Clean Member View (796x456): Read-only roster + personal switches + /q chat
--   4. Active Raid (Leader) -> Ordered 3-Tab RL Workspace (884x526): 排班与邀人 | 一键开组 | 团队与导入
--   5. Follows Directory    -> Embedded FollowsPanel (768x476): Cross-alt online list + QRF1 card + 1-click invite
--   Strict Single-Window Rule: Opening Manager auto-hides top-left HUD; closing Manager restores HUD.
QR.UI.Manager = {
    frame = nil,
    activeTab = "raid",       -- "raid" | "launch" | "follows" | "advanced"
    homeRole = "member",      -- "member" | "leader"
    advancedSub = "team",     -- "team" | "import"
    showUpgradeDrawer = false,
    showUpcomingPresets = false,
    showUpgradeUpcoming = false,
    groups = {},
    partyCards = {},
    pendingRows = {},
    runBtns = {},
    joinedTeamRows = {},
    anchorRows = {},
    dragGhost = nil,
    draggingKey = nil,
    createSize = 25,
    selectedRaidName = "",
    upgradeSize = 25,
    upgradeRaidName = "",
    upgradeTime = "20:00",
    joinRole = "DPS",
    preferredGroup = nil,
}

function QR.UI.Manager:IsShown()
    return self.frame and self.frame:IsShown() or false
end

function QR.UI.Manager:Init()
    local f = CreateFrame("Frame", "QuickRaidManagerFrame", UIParent, "BackdropTemplate")
    f:SetSize(620, 468)
    f:SetPoint("CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    QR.Theme.ApplyPanelStyle(f, false)

    f:SetScript("OnDragStart", function(selfFrame) selfFrame:StartMoving() end)
    f:SetScript("OnDragStop", function(selfFrame) selfFrame:StopMovingOrSizing() end)
    -- Strict single-window guarantee: keep top-left HUD mutually exclusive with Manager window
    f:SetScript("OnShow", function()
        if QR.UI.RaidHUD then QR.UI.RaidHUD:Refresh() end
    end)
    f:SetScript("OnHide", function()
        if QR.UI.RaidHUD then QR.UI.RaidHUD:Refresh() end
    end)
    if UISpecialFrames then table.insert(UISpecialFrames, "QuickRaidManagerFrame") end

    -- Titlebar
    local tb = CreateFrame("Frame", nil, f, "BackdropTemplate")
    tb:SetPoint("TOPLEFT", 5, -5)
    tb:SetPoint("TOPRIGHT", -5, -5)
    tb:SetHeight(34)
    QR.Theme.ApplyCardStyle(tb, QR.Theme.COLORS.headerBg, QR.Theme.COLORS.goldBorder)
    f._titleBar = tb

    local title = tb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", 12, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText("|cFFFFD100QuickRaid|r")
    f._title = title

    local btnClose = QR.Theme.CreateButton(tb, 24, 22, "×", "primary")
    btnClose:SetPoint("RIGHT", -6, 0)
    btnClose:SetScript("OnClick", function() f:Hide() end)
    f._btnClose = btnClose

    -- RL 3-step top tabs (ONLY shown when RL is in an active raid size >= 10!)
    local tabAdv = QR.Theme.CreateButton(tb, 96, 24, "3. 团队与导入", "secondary")
    tabAdv:SetPoint("RIGHT", btnClose, "LEFT", -8, 0)
    local tabLaunch = QR.Theme.CreateButton(tb, 84, 24, "2. 一键开组", "secondary")
    tabLaunch:SetPoint("RIGHT", tabAdv, "LEFT", -4, 0)
    local tabRaid = QR.Theme.CreateButton(tb, 98, 24, "1. 排班与邀人", "secondary")
    tabRaid:SetPoint("RIGHT", tabLaunch, "LEFT", -4, 0)

    tabRaid:SetScript("OnClick", function() self:SelectTab("raid") end)
    tabLaunch:SetScript("OnClick", function() self:SelectTab("launch") end)
    tabAdv:SetScript("OnClick", function() self:SelectTab("advanced") end)
    f._rlTabs = { raid = tabRaid, launch = tabLaunch, advanced = tabAdv }

    -- Top secondary action button (used in Home / Party / Member / Follows / Advanced)
    local btnTopAux = QR.Theme.CreateButton(tb, 98, 22, "高级 / 永久码", "secondary")
    btnTopAux:SetPoint("RIGHT", btnClose, "LEFT", -8, 0)
    btnTopAux:SetScript("OnClick", function()
        if self.activeTab == "advanced" or self.activeTab == "follows" then
            self:SelectTab("raid")
        elseif QR.State.raid then
            f:Hide()
            QR.UI.RaidHUD:ShowOnScreen()
        else
            self:SelectTab("advanced")
        end
    end)
    f._btnTopAux = btnTopAux

    -- Universal top-bar Follows shortcut button ("关注")
    local btnTopFollows = QR.Theme.CreateButton(tb, 76, 22, "关注", "cyan")
    btnTopFollows:SetPoint("RIGHT", btnTopAux, "LEFT", -5, 0)
    btnTopFollows:SetScript("OnClick", function()
        self:SelectTab("follows")
    end)
    f._btnTopFollows = btnTopFollows

    -- 4 Main Content Containers (All inside ONE single window!)
    local pageRaid = CreateFrame("Frame", nil, f)
    pageRaid:SetPoint("TOPLEFT", 8, -44)
    pageRaid:SetPoint("BOTTOMRIGHT", -8, 8)
    f._pageRaid = pageRaid

    local pageLaunch = CreateFrame("Frame", nil, f)
    pageLaunch:SetPoint("TOPLEFT", 8, -44)
    pageLaunch:SetPoint("BOTTOMRIGHT", -8, 8)
    pageLaunch:Hide()
    f._pageLaunch = pageLaunch

    local pageFollows = CreateFrame("Frame", nil, f)
    pageFollows:SetPoint("TOPLEFT", 8, -44)
    pageFollows:SetPoint("BOTTOMRIGHT", -8, 8)
    pageFollows:Hide()
    f._pageFollows = pageFollows

    local pageAdv = CreateFrame("Frame", nil, f)
    pageAdv:SetPoint("TOPLEFT", 8, -44)
    pageAdv:SetPoint("BOTTOMRIGHT", -8, 8)
    pageAdv:Hide()
    f._pageAdv = pageAdv

    self:BuildHomeView(f, pageRaid)
    self:BuildPartyView(f, pageRaid)
    self:BuildActiveRaidView(f, pageRaid)
    QR.UI.Launch:BuildEmbedded(pageLaunch)
    QR.UI.FollowsPanel:BuildEmbedded(pageFollows)
    self:BuildAdvancedTab(f, pageAdv)

    self.frame = f
    f:Hide()

    QR.Events:On("STATE_CHANGED", function()
        if not QR.State:IsPartyMode() then self.showUpgradeDrawer = false end
        self:Refresh()
    end)
    QR.Events:On("GROUP_CHAT", function()
        if self.frame and self.frame:IsShown() and QR.State:IsPartyMode() then
            self:RefreshPartyChatLog()
        end
    end)
    QR.Events:On("FOLLOWS_CHANGED", function()
        self:RefreshFollowsBadge()
        if self.frame and self.frame:IsShown() then
            if self.activeTab == "follows" then QR.UI.FollowsPanel:Refresh()
            elseif QR.State:IsPartyMode() then self:RefreshPartyView() end
        end
    end)
    QR.Events:On("JOIN_CODE_CONFIRMED", function()
        if self.frame then self.frame:Hide() end
        QR.UI.RaidHUD:ShowOnScreen()
    end)
    QR.Events:On("PENDING_CHANGED", function()
        self:RefreshPending()
        if self.frame and self.frame:IsShown() and QR.State:IsPartyMode() then
            self:RefreshPartyView()
        end
    end)
    QR.Events:On("TEAM_CHANGED", function() self:RefreshAdvancedTab() end)
    QR.Events:On("IDENTITY_CHANGED", function() self:RefreshAdvancedTab() end)
end

-- ==================== 1. COMPACT 2-CHOICE HOME VIEW (620x468) ====================
function QR.UI.Manager:BuildHomeView(f, page)
    local home = CreateFrame("Frame", nil, page)
    home:SetAllPoints(page)
    f._homeView = home

    -- Clean 2-Choice Role Switcher: Join by Code | Create Group / Raid
    local segMember = QR.Theme.CreateButton(home, 294, 34, "我是团员 · 粘码入队/入团", "secondary")
    segMember:SetPoint("TOPLEFT", 4, -2)

    local segLeader = QR.Theme.CreateButton(home, 294, 34, "发起组队 / 开团", "secondary")
    segLeader:SetPoint("LEFT", segMember, "RIGHT", 8, 0)

    f._segMember = segMember
    f._segLeader = segLeader

    -- Sub-panel A: Member Paste Code Flow
    local mCard = CreateFrame("Frame", nil, home, "BackdropTemplate")
    mCard:SetPoint("TOPLEFT", 4, -44)
    mCard:SetPoint("BOTTOMRIGHT", -4, 4)
    QR.Theme.ApplyCardStyle(mCard, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBorder)
    f._homeMemberCard = mCard

    local mLblCode = mCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mLblCode:SetPoint("TOPLEFT", 18, -16)
    mLblCode:SetText("1. 粘贴活动码（支持 QRA1: 虚拟队伍/团本 · QRT1: 永久团码 · QRF1: 关注名片）：")

    local codeBg = CreateFrame("Frame", nil, mCard, "BackdropTemplate")
    codeBg:SetPoint("TOPLEFT", 18, -36)
    codeBg:SetSize(560, 54)
    QR.Theme.ApplyCardStyle(codeBg, { 0.04, 0.05, 0.08, 0.98 }, { 0.34, 0.38, 0.48, 1.0 })

    local joinCodeIn = CreateFrame("EditBox", nil, codeBg)
    joinCodeIn:SetMultiLine(true)
    joinCodeIn:SetAutoFocus(false)
    joinCodeIn:SetFontObject("ChatFontNormal")
    joinCodeIn:SetPoint("TOPLEFT", 8, -8)
    joinCodeIn:SetPoint("BOTTOMRIGHT", -8, 8)
    joinCodeIn:SetScript("OnEscapePressed", function(sb) sb:ClearFocus() end)
    f._homeJoinCodeInput = joinCodeIn

    local codePh = codeBg:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    codePh:SetPoint("TOPLEFT", 9, -9)
    codePh:SetText("在此按 Ctrl+V / Cmd+V 粘贴活动码或关注名片码...")
    joinCodeIn:SetScript("OnTextChanged", function(sb)
        codePh:SetShown((sb:GetText() or "") == "")
    end)

    local mLblRole = mCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mLblRole:SetPoint("TOPLEFT", 18, -104)
    mLblRole:SetText("2. 选择本次出战职责（已按当前职业预设）：")

    local defaultRole = QR.Compat.GuessDefaultRole(QR.Compat.GetPlayerClass())
    self.joinRole = defaultRole
    local roleBtns = {}
    local roleList = {
        { key = "TANK", label = "坦克 (T)" },
        { key = "HEALER", label = "治疗 (N)" },
        { key = "DPS", label = "输出 (D)" },
    }
    for idx, rInfo in ipairs(roleList) do
        local rb = QR.Theme.CreateButton(mCard, 180, 30, rInfo.label, "secondary")
        rb:SetPoint("TOPLEFT", 18 + (idx - 1) * 190, -124)
        rb:SetScript("OnClick", function()
            self.joinRole = rInfo.key
            for k, btn in pairs(roleBtns) do btn:SetActiveStyle(k == rInfo.key) end
        end)
        roleBtns[rInfo.key] = rb
    end
    roleBtns[defaultRole]:SetActiveStyle(true)

    local mLblMain = mCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mLblMain:SetPoint("TOPLEFT", 18, -170)
    mLblMain:SetText("3. 正在玩小号？填今晚打本大号名（玩大号留空）：")

    local mainIn = QR.Theme.CreateInput(mCard, 344, 28, "留空 = 用当前角色出战")
    mainIn:SetPoint("TOPLEFT", 18, -190)
    f._homeJoinMainInput = mainIn

    local mLblAlias = mCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mLblAlias:SetPoint("TOPLEFT", 374, -170)
    mLblAlias:SetText("我的称呼 / YY名（可选）：")

    local aliasInHome = QR.Theme.CreateInput(mCard, 204, 28, "如：老王 / 阿木")
    aliasInHome:SetPoint("TOPLEFT", 374, -190)
    aliasInHome:SetText(QR.Identity:GetAlias())
    f._homeJoinAliasInput = aliasInHome

    local btnJoinNow = QR.Theme.CreateButton(mCard, 560, 40, "一键加入虚拟队伍（不进真队，继续做任务）", "primary")
    btnJoinNow:SetPoint("TOPLEFT", 18, -236)
    btnJoinNow:SetScript("OnClick", function()
        local trimmed = QR.Compat.Trim(joinCodeIn:GetText())
        if trimmed:sub(1, 5) == "QRF1:" then
            local ok, res = QR.Follows:FollowByCard(trimmed)
            if ok then
                joinCodeIn:SetText("")
                self:SelectTab("follows")
            else
                QR.Compat.PrintError(tostring(res))
            end
            return
        end
        if trimmed:sub(1, 5) == "QRT1:" then
            local ok, res = QR.Identity:JoinTeamByCode(trimmed, aliasInHome:GetText())
            if ok then
                joinCodeIn:SetText("")
                self.advancedSub = "team"
                self:SelectTab("advanced")
            else
                QR.Compat.PrintError(tostring(res))
            end
            return
        end
        local ok, err = QR.State:JoinRaidByCode(trimmed, self.joinRole, mainIn:GetText(), aliasInHome:GetText())
        if ok then
            joinCodeIn:SetText("")
            mainIn:SetText("")
            QR.UI.RaidHUD:ShowOnScreen()
        elseif err then
            QR.Compat.PrintError(tostring(err))
        end
    end)

    local mTip = mCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mTip:SetPoint("BOTTOMLEFT", 18, 18)
    mTip:SetWidth(560)
    mTip:SetJustifyH("LEFT")
    mTip:SetText("|cFF38D36E加入后自动切为左上角轻量框体，支持 /q 队聊、按 M 看大地图队友位置；右键玩家也可随时建 5 人虚拟小队！|r")

    -- Sub-panel B: Authoritative Raid Preset Picker + 1-Click 5-Man Virtual Party
    local lCard = CreateFrame("Frame", nil, home, "BackdropTemplate")
    lCard:SetPoint("TOPLEFT", 4, -44)
    lCard:SetPoint("BOTTOMRIGHT", -4, 4)
    QR.Theme.ApplyCardStyle(lCard, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBorder)
    lCard:Hide()
    f._homeLeaderCard = lCard

    self.showUpcomingPresets = false
    local initPresets, initDefaultIdx = QR.Compat.GetRaidPresets(false)
    local initSel = initPresets[initDefaultIdx] or initPresets[1] or { name = "虚拟团队", size = QR.Compat.GetDefaultRaidSize() }
    self.createSize = initSel.size
    self.selectedRaidName = initSel.name

    local lblRaidPick = lCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lblRaidPick:SetPoint("TOPLEFT", 18, -13)
    lblRaidPick:SetText("1. 选择团本（点击即自动匹配官方人数，无需手动输入）：")
    f._lblRaidPick = lblRaidPick

    -- Titan-only toggle for P6-P11 upcoming raids
    local btnUpcoming = QR.Theme.CreateButton(lCard, 128, 20, "后续阶段 P6-P11", "secondary")
    btnUpcoming:SetPoint("TOPRIGHT", -18, -10)
    btnUpcoming:SetShown(QR.Compat.HasUpcomingPresets())
    f._btnUpcomingPresets = btnUpcoming

    local btnCreate = QR.Theme.CreateButton(lCard, 560, 40, "", "gold")
    btnCreate:SetPoint("TOPLEFT", 18, -230)

    local function updateCreateBtnText()
        local note = f._createNoteInput and QR.Compat.Trim(f._createNoteInput:GetText()) or ""
        local finalName = (note ~= "") and (self.selectedRaidName .. "·" .. note) or self.selectedRaidName
        btnCreate:SetLabel(string.format("开启【%s · %d人】并生成活动码", finalName, self.createSize))
    end

    local presetBtns = {}
    local activePresets = initPresets
    for idx = 1, 16 do
        local col = (idx - 1) % 4
        local row = math.floor((idx - 1) / 4)
        local b = QR.Theme.CreateButton(lCard, 134, 26, "", "secondary")
        b:SetPoint("TOPLEFT", 18 + col * 142, -(36 + row * 30))
        b:SetScript("OnClick", function()
            local p = activePresets[idx]
            if not p then return end
            self.selectedRaidName = p.name
            self.createSize = p.size
            for i2 = 1, #presetBtns do presetBtns[i2]:SetActiveStyle(i2 == idx) end
            updateCreateBtnText()
        end)
        b:Hide()
        presetBtns[idx] = b
    end
    f._raidPresetBtns = presetBtns

    local function refreshPresetGrid(selectDefault)
        local list, defIdx = QR.Compat.GetRaidPresets(self.showUpcomingPresets)
        activePresets = list
        if selectDefault and list[defIdx or 1] then
            local p = list[defIdx or 1]
            self.selectedRaidName = p.name
            self.createSize = p.size
        end
        for idx = 1, 16 do
            local b = presetBtns[idx]
            local p = list[idx]
            if p then
                local tag = p.tag or (tostring(p.size) .. "人")
                b:SetLabel(string.format("%s (%s)", p.short or p.name, tag))
                b:SetActiveStyle(p.name == self.selectedRaidName and p.size == self.createSize)
                b:Show()
            else
                b:Hide()
            end
        end
        if QR.Compat.HasUpcomingPresets() then
            btnUpcoming:SetLabel(self.showUpcomingPresets and "返回当前 P1-P5" or "后续阶段 P6-P11")
            btnUpcoming:SetActiveStyle(self.showUpcomingPresets)
        end
        updateCreateBtnText()
    end

    btnUpcoming:SetScript("OnClick", function()
        self.showUpcomingPresets = not self.showUpcomingPresets
        refreshPresetGrid(true)
    end)

    local lblTime = lCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lblTime:SetPoint("TOPLEFT", 18, -166)
    lblTime:SetText("2. 预定开组时间（快捷点选或手改）：")

    local timeIn = QR.Theme.CreateInput(lCard, 78, 26, "20:00")
    timeIn:SetText("20:00")
    f._createTimeInput = timeIn

    local quickTimes = { "19:30", "20:00", "21:00", "22:00" }
    local timeBtns = {}
    for idx, tStr in ipairs(quickTimes) do
        local tbBtn = QR.Theme.CreateButton(lCard, 62, 26, tStr, "secondary")
        tbBtn:SetPoint("TOPLEFT", 18 + (idx - 1) * 66, -186)
        tbBtn:SetScript("OnClick", function()
            timeIn:SetText(tStr)
            for k, btn in pairs(timeBtns) do btn:SetActiveStyle(k == tStr) end
        end)
        timeBtns[tStr] = tbBtn
    end
    timeBtns["20:00"]:SetActiveStyle(true)
    timeIn:SetPoint("TOPLEFT", 18 + 4 * 66 + 4, -186)

    local lblNote = lCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lblNote:SetPoint("TOPLEFT", 374, -166)
    lblNote:SetText("3. 车次备注（可选，留空即可）：")

    local noteIn = QR.Theme.CreateInput(lCard, 204, 26, "如：周五1车 / 全通团")
    noteIn:SetPoint("TOPLEFT", 374, -186)
    noteIn:SetScript("OnTextChanged", function(sb)
        if sb._placeholder then sb._placeholder:SetShown((sb:GetText() or "") == "") end
        updateCreateBtnText()
    end)
    f._createNoteInput = noteIn

    refreshPresetGrid(true)

    btnCreate:SetScript("OnClick", function()
        local note = QR.Compat.Trim(noteIn:GetText())
        local finalTitle = (note ~= "") and (self.selectedRaidName .. "·" .. note) or self.selectedRaidName
        QR.State:CreateRaid(finalTitle, self.createSize, timeIn:GetText())
        noteIn:SetText("")
        self.activeTab = "raid"
        self:Refresh()
        if f._inlineCodeBox then
            f._inlineCodeBox:SetFocus()
            f._inlineCodeBox:HighlightText()
        end
        QR.Compat.Print(string.format("|cFFFFD100已开启【%s (%d人)】！|r右上角活动码已自动全选，直接按 Ctrl+C 发群即可。", finalTitle, self.createSize))
    end)

    local lHint = lCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lHint:SetPoint("TOPLEFT", 18, -280)
    lHint:SetWidth(560)
    lHint:SetJustifyH("LEFT")
    lHint:SetText("不想直接开大团？点下方「建 5 人虚拟小队」或游戏内右键玩家即可先组小队，随时可一键「升级为团本」！")

    -- Clean bottom 4-button row (4 * 134 + 3 * 8 = 560px, exact alignment!)
    local btnQuickParty = QR.Theme.CreateButton(lCard, 134, 28, "建 5 人虚拟小队", "cyan")
    btnQuickParty:SetPoint("BOTTOMLEFT", 18, 14)
    btnQuickParty:SetScript("OnClick", function()
        QR.State:CreateParty("虚拟小队")
        self.activeTab = "raid"
        self:Refresh()
    end)

    local btnGoImport = QR.Theme.CreateButton(lCard, 134, 28, "排班小程序导入", "secondary")
    btnGoImport:SetPoint("LEFT", btnQuickParty, "RIGHT", 8, 0)
    btnGoImport:SetScript("OnClick", function()
        self.advancedSub = "import"
        self:SelectTab("advanced")
    end)

    local btnGoTeam = QR.Theme.CreateButton(lCard, 134, 28, "固定团永久码", "secondary")
    btnGoTeam:SetPoint("LEFT", btnGoImport, "RIGHT", 8, 0)
    btnGoTeam:SetScript("OnClick", function()
        self.advancedSub = "team"
        self:SelectTab("advanced")
    end)

    local demoDefSize = QR.Compat.GetDefaultDemoSize()
    local btnDemo = QR.Theme.CreateButton(lCard, 134, 28, "演示 " .. demoDefSize .. " 人团", "secondary")
    btnDemo:SetPoint("LEFT", btnGoTeam, "RIGHT", 8, 0)
    btnDemo:SetScript("OnClick", function()
        QR.State:LoadDemoRaid(demoDefSize)
        f:Hide()
        QR.UI.RaidHUD:ShowOnScreen()
    end)

    local function updateHomeRole(role)
        self.homeRole = role
        segMember:SetActiveStyle(role == "member")
        segLeader:SetActiveStyle(role == "leader")
        mCard:SetShown(role == "member")
        lCard:SetShown(role == "leader")
    end
    segMember:SetScript("OnClick", function() updateHomeRole("member") end)
    segLeader:SetScript("OnClick", function() updateHomeRole("leader") end)
    updateHomeRole(self.homeRole)
end

-- ==================== 1B. 5-MAN VIRTUAL PARTY VIEW (786x490) ====================
function QR.UI.Manager:BuildPartyView(f, page)
    local pv = CreateFrame("Frame", nil, page)
    pv:SetAllPoints(page)
    pv:Hide()
    f._partyView = pv

    -- Left Top: 5-Man Member List Card (486 x 246)
    local memCard = CreateFrame("Frame", nil, pv, "BackdropTemplate")
    memCard:SetPoint("TOPLEFT", 0, 0)
    memCard:SetSize(486, 246)
    QR.Theme.ApplyCardStyle(memCard, QR.Theme.COLORS.cardBg, { 0.24, 0.56, 0.78, 0.95 })
    pv._memCard = memCard

    local mHead = memCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mHead:SetPoint("TOPLEFT", 10, -7)
    mHead:SetText("|cFF52D1FF虚拟小队成员|r")
    pv._memHead = mHead

    local mHint = memCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    mHint:SetPoint("TOPRIGHT", -10, -7)
    mHint:SetText("不进真队不卡任务经验 · 按 M 看大地图定位")

    local STATUS_TEX = "Interface\\TargetingFrame\\UI-StatusBar"
    self.partyCards = {}
    for i = 1, 5 do
        local row = CreateFrame("Frame", nil, memCard, "BackdropTemplate")
        row:SetSize(470, 40)
        row:SetPoint("TOPLEFT", 8, -(24 + (i - 1) * 43))
        QR.Theme.ApplyCardStyle(row, { 0.08, 0.10, 0.14, 0.94 }, { 0.18, 0.22, 0.30, 0.90 })

        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetPoint("TOPLEFT", 1, -1)
        stripe:SetPoint("BOTTOMLEFT", 1, 1)
        stripe:SetWidth(3)
        row._stripe = stripe

        local hpBar = row:CreateTexture(nil, "ARTWORK")
        hpBar:SetPoint("TOPLEFT", 4, -1)
        hpBar:SetPoint("BOTTOMLEFT", 4, 3)
        hpBar:SetWidth(320)
        hpBar:SetTexture(STATUS_TEX)
        row._hpBar = hpBar

        local shade = row:CreateTexture(nil, "ARTWORK", nil, 1)
        shade:SetPoint("TOPLEFT", 4, -1)
        shade:SetPoint("BOTTOMRIGHT", -1, 3)
        shade:SetColorTexture(0, 0, 0, 0.45)

        local xpBar = row:CreateTexture(nil, "OVERLAY")
        xpBar:SetPoint("BOTTOMLEFT", 4, 1)
        xpBar:SetHeight(2)
        xpBar:SetWidth(1)
        xpBar:SetColorTexture(0.68, 0.36, 0.98, 0.95)
        xpBar:Hide()
        row._xpBar = xpBar

        local lvTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lvTxt:SetPoint("TOPLEFT", 10, -4)
        lvTxt:SetWidth(36)
        lvTxt:SetJustifyH("LEFT")
        row._lvTxt = lvTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", lvTxt, "RIGHT", 2, 0)
        nameTxt:SetPoint("RIGHT", -166, 0)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row._nameTxt = nameTxt

        local zoneTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        zoneTxt:SetPoint("BOTTOMLEFT", 10, 5)
        zoneTxt:SetPoint("RIGHT", -166, 0)
        zoneTxt:SetJustifyH("LEFT")
        zoneTxt:SetWordWrap(false)
        row._zoneTxt = zoneTxt

        local btnKick = QR.Theme.CreateButton(row, 20, 22, "×", "danger")
        btnKick:SetPoint("RIGHT", -6, 0)
        btnKick:SetScript("OnClick", function()
            if row._member then QR.State:KickMember(row._member.key) end
        end)
        row._btnKick = btnKick

        local btnReal = QR.Theme.CreateButton(row, 48, 22, "拉真队", "secondary")
        btnReal:SetPoint("RIGHT", btnKick, "LEFT", -4, 0)
        btnReal:SetScript("OnClick", function()
            local m = row._member
            if not m then return end
            local target = (m.status == "alt_online" and m.activeChar) or m.key
            QR.Compat.InviteUnit(target)
            QR.Compat.Print("已向 " .. QR.Compat.DisplayName(target) .. " 发送真实小队邀请。")
        end)
        row._btnReal = btnReal

        local btnFollow = QR.Theme.CreateButton(row, 48, 22, "关注", "cyan")
        btnFollow:SetPoint("RIGHT", btnReal, "LEFT", -4, 0)
        btnFollow:SetScript("OnClick", function()
            local m = row._member
            if not m or not QR.Follows then return end
            if QR.Follows:IsFollowing(m.key) then
                QR.Follows:UnfollowPlayer(m.key)
            else
                QR.Follows:FollowPlayer(m.key, m.alias, m.classFile, m.knownAlts)
            end
        end)
        row._btnFollow = btnFollow

        local stateTag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        stateTag:SetPoint("RIGHT", btnFollow, "LEFT", -6, 0)
        stateTag:SetJustifyH("RIGHT")
        row._stateTag = stateTag

        self.partyCards[i] = row
    end

    -- Left Bottom: Live /q Virtual Group Chat Box (486 x 184)
    local chatCard = CreateFrame("Frame", nil, pv, "BackdropTemplate")
    chatCard:SetPoint("TOPLEFT", 0, -254)
    chatCard:SetPoint("BOTTOMLEFT", 0, 0)
    chatCard:SetWidth(486)
    QR.Theme.ApplyCardStyle(chatCard, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.dimBorder)

    local cHead = chatCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cHead:SetPoint("TOPLEFT", 10, -7)
    cHead:SetText("|cFF52D1FF虚拟小队聊天 (/q)|r")

    local cTip = chatCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    cTip:SetPoint("TOPRIGHT", -10, -7)
    cTip:SetText("聊天框输入 /q 消息 或 /q pos 发坐标")

    local logBox = CreateFrame("Frame", nil, chatCard, "BackdropTemplate")
    logBox:SetPoint("TOPLEFT", 8, -24)
    logBox:SetPoint("BOTTOMRIGHT", -8, 38)
    QR.Theme.ApplyCardStyle(logBox, { 0.04, 0.05, 0.08, 0.96 }, { 0.18, 0.20, 0.27, 0.90 })

    local logTxt = logBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    logTxt:SetPoint("TOPLEFT", 8, -6)
    logTxt:SetPoint("BOTTOMRIGHT", -8, 6)
    logTxt:SetJustifyH("LEFT")
    logTxt:SetJustifyV("BOTTOM")
    pv._chatLogTxt = logTxt

    local btnChatPos = QR.Theme.CreateButton(chatCard, 48, 24, "发坐标", "secondary")
    btnChatPos:SetPoint("BOTTOMLEFT", 8, 8)
    btnChatPos:SetScript("OnClick", function() QR.State:SendGroupChat("pos") end)

    local btnChatSend = QR.Theme.CreateButton(chatCard, 54, 24, "发送", "cyan")
    btnChatSend:SetPoint("BOTTOMRIGHT", -8, 8)

    local partyChatIn = QR.Theme.CreateInput(chatCard, 356, 24, "输入队聊内容，回车发送...")
    partyChatIn:ClearAllPoints()
    partyChatIn:SetPoint("LEFT", btnChatPos, "RIGHT", 6, 0)
    partyChatIn:SetPoint("RIGHT", btnChatSend, "LEFT", -6, 0)
    local function doPartySend()
        local txt = QR.Compat.Trim(partyChatIn:GetText())
        if txt ~= "" then
            QR.State:SendGroupChat(txt)
            partyChatIn:SetText("")
        end
        partyChatIn:ClearFocus()
    end
    btnChatSend:SetScript("OnClick", doPartySend)
    partyChatIn:SetScript("OnEnterPressed", doPartySend)
    pv._chatInput = partyChatIn

    -- ==================== RIGHT SIDEBAR (274px): NORMAL ACTIONS vs INLINE UPGRADE DRAWER ====================
    local rightNormal = CreateFrame("Frame", nil, pv)
    rightNormal:SetPoint("TOPLEFT", 496, 0)
    rightNormal:SetPoint("BOTTOMRIGHT", 0, 0)
    pv._rightNormal = rightNormal

    -- Right Top Card: Invite & Code (176px tall)
    local invCard = CreateFrame("Frame", nil, rightNormal, "BackdropTemplate")
    invCard:SetPoint("TOPLEFT", 0, 0)
    invCard:SetPoint("TOPRIGHT", 0, 0)
    invCard:SetHeight(176)
    QR.Theme.ApplyCardStyle(invCard, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.dimBorder)
    pv._invCard = invCard

    local piTitle = invCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    piTitle:SetPoint("TOPLEFT", 12, -10)
    piTitle:SetText("|cFFF3D27A邀请加入虚拟小队 (上限 5 人)|r")

    local pInvIn = QR.Theme.CreateInput(invCard, 190, 24, "输入同阵营角色名...")
    pInvIn:SetPoint("TOPLEFT", 12, -30)
    pv._pInvIn = pInvIn

    local btnPInv = QR.Theme.CreateButton(invCard, 54, 24, "邀请", "gold")
    btnPInv:SetPoint("LEFT", pInvIn, "RIGHT", 6, 0)
    local function doPartyInvite()
        local ok, err = QR.State:SendVirtualInvite(pInvIn:GetText(), 1)
        if ok then
            pInvIn:SetText("")
            pInvIn:ClearFocus()
        elseif err then
            QR.Compat.PrintError(err)
        end
    end
    btnPInv:SetScript("OnClick", doPartyInvite)
    pInvIn:SetScript("OnEnterPressed", doPartyInvite)

    local btnPTarget = QR.Theme.CreateButton(invCard, 122, 24, "邀请当前目标", "secondary")
    btnPTarget:SetPoint("TOPLEFT", 12, -60)
    btnPTarget:SetScript("OnClick", function()
        if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
            if not QR.Compat.IsSameFactionUnit("target") then
                QR.Compat.PrintError("无法邀请对立阵营玩家。")
                return
            end
            local tName, tRealm = UnitName("target")
            local _, tCls = UnitClass("target")
            local full = (tRealm and tRealm ~= "") and (tName .. "-" .. tRealm) or tName
            local ok, err = QR.State:SendVirtualInvite(full, 1, "DPS", tCls)
            if not ok and err then QR.Compat.PrintError(err) end
        else
            QR.Compat.PrintError("请先选中一名同阵营玩家作为目标。")
        end
    end)

    local btnFromFollows = QR.Theme.CreateButton(invCard, 122, 24, "从关注列表拉人", "cyan")
    btnFromFollows:SetPoint("LEFT", btnPTarget, "RIGHT", 6, 0)
    btnFromFollows:SetScript("OnClick", function() self:SelectTab("follows") end)

    local pCodeLbl = invCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pCodeLbl:SetPoint("TOPLEFT", 12, -92)
    pCodeLbl:SetText("发群小队码 (QRA1 · 好友粘贴即入队)：")

    local pCodeIn = QR.Theme.CreateInput(invCard, 178, 22, "QRA1:...")
    pCodeIn:SetPoint("TOPLEFT", 12, -110)
    pCodeIn:SetScript("OnEditFocusGained", function(sb) sb:HighlightText() end)
    pv._pCodeIn = pCodeIn

    local btnPCopy = QR.Theme.CreateButton(invCard, 66, 22, "全选复制", "gold")
    btnPCopy:SetPoint("LEFT", pCodeIn, "RIGHT", 6, 0)
    btnPCopy:SetScript("OnClick", function()
        local code = QR.State:ExportActivityCode()
        if code then
            pCodeIn:SetText(code)
            pCodeIn:SetFocus()
            pCodeIn:HighlightText()
            QR.Compat.Print("虚拟小队码已全选，直接按 |cFFFFD100Ctrl+C|r 发给好友即可！")
        end
    end)

    local pPendLbl = invCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pPendLbl:SetPoint("BOTTOMLEFT", 12, 10)
    pPendLbl:SetWidth(250)
    pPendLbl:SetJustifyH("LEFT")
    pv._pPendLbl = pPendLbl

    -- Right Bottom Card: Real 5-man Party & Upgrade to Raid
    local actCard = CreateFrame("Frame", nil, rightNormal, "BackdropTemplate")
    actCard:SetPoint("TOPLEFT", 0, -184)
    actCard:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(actCard, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBorder)

    local paTitle = actCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    paTitle:SetPoint("TOPLEFT", 12, -10)
    paTitle:SetText("|cFFFFD100进本 / 扩招操作|r")

    local btnRealAll = QR.Theme.CreateButton(actCard, 250, 34, "一键拉进真实 5 人小队", "primary")
    btnRealAll:SetPoint("TOPLEFT", 12, -32)
    btnRealAll:SetScript("OnClick", function()
        QR.State:InviteOnlinePartyToRealGroup()
    end)
    pv._btnRealAll = btnRealAll

    local btnUpgradeOpen = QR.Theme.CreateButton(actCard, 250, 34, "升级为团本 (保留当前成员) →", "gold")
    btnUpgradeOpen:SetPoint("TOPLEFT", 12, -74)
    btnUpgradeOpen:SetScript("OnClick", function()
        self.showUpgradeDrawer = true
        self:RefreshPartyView()
    end)
    pv._btnUpgradeOpen = btnUpgradeOpen

    local cbPMap = QR.Theme.CreateCheckbox(actCard, "世界地图显示虚拟队友", QR.State.db.settings.showWorldMapPins ~= false, function(v)
        QR.State.db.settings.showWorldMapPins = v
        QR.UI.WorldMapPins:Refresh()
    end)
    cbPMap:SetPoint("TOPLEFT", 10, -118)
    pv._cbPMap = cbPMap

    local cbPShare = QR.Theme.CreateCheckbox(actCard, "共享我的大地图坐标", QR.State.db.settings.shareMapPosition ~= false, function(v)
        QR.State.db.settings.shareMapPosition = v
        QR.State:ReportLocationIfChanged(true)
    end)
    cbPShare:SetPoint("TOPLEFT", 10, -142)
    pv._cbPShare = cbPShare

    local cbPEvt = QR.Theme.CreateCheckbox(actCard, "/q 播报升级与阵亡求救", QR.State.db.settings.announceGroupEvents ~= false, function(v)
        QR.State.db.settings.announceGroupEvents = v
    end)
    cbPEvt:SetPoint("TOPLEFT", 10, -166)
    pv._cbPEvt = cbPEvt

    local btnPHud = QR.Theme.CreateButton(actCard, 134, 26, "收起看悬浮框", "secondary")
    btnPHud:SetPoint("BOTTOMLEFT", 12, 12)
    btnPHud:SetScript("OnClick", function()
        f:Hide()
        QR.UI.RaidHUD:ShowOnScreen()
    end)

    local btnPDisband = QR.Theme.CreateButton(actCard, 110, 26, "解散小队", "danger")
    btnPDisband:SetPoint("BOTTOMRIGHT", -12, 12)
    btnPDisband:SetScript("OnClick", function()
        if QR.State:IsLeader() then QR.State:DisbandRaid() else QR.State:LeaveRaid() end
    end)
    pv._btnPDisband = btnPDisband

    -- ==================== RIGHT SIDEBAR (ALT): INLINE UPGRADE-TO-RAID DRAWER ====================
    local rightUpgrade = CreateFrame("Frame", nil, pv, "BackdropTemplate")
    rightUpgrade:SetPoint("TOPLEFT", 496, 0)
    rightUpgrade:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(rightUpgrade, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBright)
    rightUpgrade:Hide()
    pv._rightUpgrade = rightUpgrade

    local upHead = rightUpgrade:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    upHead:SetPoint("TOPLEFT", 12, -12)
    upHead:SetText("|cFFFFD100选择团本 · 升级扩招|r")

    local btnUpBack = QR.Theme.CreateButton(rightUpgrade, 48, 20, "返回", "secondary")
    btnUpBack:SetPoint("TOPRIGHT", -10, -8)
    btnUpBack:SetScript("OnClick", function()
        self.showUpgradeDrawer = false
        self:RefreshPartyView()
    end)

    local btnUpUpcoming = QR.Theme.CreateButton(rightUpgrade, 126, 20, "后续阶段 P6-P11", "secondary")
    btnUpUpcoming:SetPoint("TOPLEFT", 12, -34)
    btnUpUpcoming:SetShown(QR.Compat.HasUpcomingPresets())
    pv._btnUpUpcoming = btnUpUpcoming

    local btnConfirmUp = QR.Theme.CreateButton(rightUpgrade, 250, 34, "确认升级为团本", "gold")
    btnConfirmUp:SetPoint("BOTTOMLEFT", 12, 42)

    local upPresets, upDefIdx = QR.Compat.GetRaidPresets(false)
    local upDef = upPresets[upDefIdx] or upPresets[1] or { name = "海加尔峰", size = QR.Compat.GetDefaultRaidSize() }
    self.upgradeRaidName = upDef.name
    self.upgradeSize = upDef.size
    self.upgradeTime = "20:00"

    local function syncUpgradeBtn()
        btnConfirmUp:SetLabel(string.format("升级为【%s · %d人】", self.upgradeRaidName, self.upgradeSize))
    end

    local upBtns = {}
    local activeUpList = upPresets
    local upGridTop = QR.Compat.HasUpcomingPresets() and 60 or 38
    for idx = 1, 14 do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local b = QR.Theme.CreateButton(rightUpgrade, 122, 22, "", "secondary")
        b:SetPoint("TOPLEFT", 12 + col * 128, -(upGridTop + row * 25))
        b:SetScript("OnClick", function()
            local p = activeUpList[idx]
            if not p then return end
            self.upgradeRaidName = p.name
            self.upgradeSize = p.size
            for i2 = 1, #upBtns do upBtns[i2]:SetActiveStyle(i2 == idx) end
            syncUpgradeBtn()
        end)
        b:Hide()
        upBtns[idx] = b
    end

    local function refreshUpPresets(selectDefault)
        local list, defIdx = QR.Compat.GetRaidPresets(self.showUpgradeUpcoming)
        activeUpList = list
        if selectDefault and list[defIdx or 1] then
            local p = list[defIdx or 1]
            self.upgradeRaidName = p.name
            self.upgradeSize = p.size
        end
        for idx = 1, 14 do
            local b = upBtns[idx]
            local p = list[idx]
            if p then
                local tag = p.tag or (tostring(p.size) .. "人")
                b:SetLabel(string.format("%s(%s)", p.short or p.name, tag))
                b:SetActiveStyle(p.name == self.upgradeRaidName and p.size == self.upgradeSize)
                b:Show()
            else
                b:Hide()
            end
        end
        if QR.Compat.HasUpcomingPresets() then
            btnUpUpcoming:SetLabel(self.showUpgradeUpcoming and "返回当前 P1-P5" or "后续阶段 P6-P11")
            btnUpUpcoming:SetActiveStyle(self.showUpgradeUpcoming)
        end
        syncUpgradeBtn()
    end

    btnUpUpcoming:SetScript("OnClick", function()
        self.showUpgradeUpcoming = not self.showUpgradeUpcoming
        refreshUpPresets(true)
    end)

    local upTimeLbl = rightUpgrade:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    upTimeLbl:SetPoint("BOTTOMLEFT", 12, 114)
    upTimeLbl:SetText("预定开组时间：")

    local upTimes = { "19:30", "20:00", "21:00", "22:00" }
    local upTimeBtns = {}
    for idx, tStr in ipairs(upTimes) do
        local tbBtn = QR.Theme.CreateButton(rightUpgrade, 58, 22, tStr, "secondary")
        tbBtn:SetPoint("BOTTOMLEFT", 12 + (idx - 1) * 64, 86)
        tbBtn:SetScript("OnClick", function()
            self.upgradeTime = tStr
            for k, btn in pairs(upTimeBtns) do btn:SetActiveStyle(k == tStr) end
        end)
        upTimeBtns[tStr] = tbBtn
    end
    upTimeBtns["20:00"]:SetActiveStyle(true)
    refreshUpPresets(true)

    btnConfirmUp:SetScript("OnClick", function()
        local ok, err = QR.State:UpgradePartyToRaid(self.upgradeRaidName, self.upgradeSize, self.upgradeTime)
        if ok then
            self.showUpgradeDrawer = false
            self:Refresh()
        elseif err then
            QR.Compat.PrintError(tostring(err))
        end
    end)

    local upFoot = rightUpgrade:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    upFoot:SetPoint("BOTTOMLEFT", 12, 12)
    upFoot:SetWidth(250)
    upFoot:SetJustifyH("LEFT")
    upFoot:SetText("现有小队成员全员保留在第 1 队，自动同步至所有人。")
end

function QR.UI.Manager:RefreshPartyChatLog()
    local f = self.frame
    if not f or not f._partyView or not f._partyView._chatLogTxt then return end
    local logs = QR.State.chatLog or {}
    if #logs == 0 then
        f._partyView._chatLogTxt:SetText("|cFF6D7688暂无聊天记录。在下方输入消息，或在游戏聊天框输入 /q 你好 即可开始队聊！|r")
        return
    end
    local lines = {}
    local startIdx = math.max(1, #logs - 7)
    for i = startIdx, #logs do
        local item = logs[i]
        if item.isEvent then
            lines[#lines + 1] = item.text
        else
            local disp = QR.Compat.DisplayName(item.sender or "")
            local label = (item.alias and item.alias ~= "" and item.alias ~= disp) and (item.alias .. "(" .. disp .. ")") or disp
            lines[#lines + 1] = QR.Compat.ColorizeName(label, item.classFile) .. ": " .. (item.text or "")
        end
    end
    f._partyView._chatLogTxt:SetText(table.concat(lines, "\n"))
end

function QR.UI.Manager:RefreshPartyView()
    local f = self.frame
    local raid = QR.State.raid
    if not f or not f._partyView or not raid then return end

    local pv = f._partyView
    local isLeader = QR.State:IsLeader()
    local total, online, altOnline, busy = QR.State:GetMemberCount()
    local myM = QR.State:GetMyMember()
    local myMKey = myM and myM.key or nil

    pv._memHead:SetText(string.format("|cFF52D1FF%s (%d/5)|r  |cFF38D36E%d在线|r%s",
        raid.title, total, online + busy, altOnline > 0 and string.format(" |cFF38B6FF+%d小号|r", altOnline) or ""))

    local ordered = {}
    for _, m in pairs(raid.members) do ordered[#ordered + 1] = m end
    table.sort(ordered, function(a, b)
        local aRL = QR.Compat.SamePlayer(a.key, raid.leader)
        local bRL = QR.Compat.SamePlayer(b.key, raid.leader)
        if aRL ~= bRL then return aRL end
        return (a.slot or 9) < (b.slot or 9)
    end)

    for i = 1, 5 do
        local row = self.partyCards[i]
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
            local aliasStr = (m.alias and m.alias ~= "" and m.alias ~= disp) and (" |cFF9EA6B8(" .. m.alias .. ")|r") or ""
            row._nameTxt:SetText((isRL and "|cFFFFD100*|r" or "") .. QR.Compat.ColorizeName(disp, dispCls) .. aliasStr .. (isMe and " |cFFFFD100[我]|r" or ""))

            local zoneStr = m.zone or ""
            if m.mapX and m.mapY then
                zoneStr = string.format("%s (%.0f, %.0f)", zoneStr, m.mapX * 100, m.mapY * 100)
            end
            row._zoneTxt:SetText(zoneStr)

            -- HP & XP bars
            local maxBarW = 300
            local hpRatio = (m.hpPct ~= nil and m.hpPct >= 0) and math.max(0.03, math.min(1.0, m.hpPct / 100)) or (isOff and 0.01 or 1.0)
            row._hpBar:SetWidth(math.max(2, math.floor(maxBarW * hpRatio)))
            if m.dead then
                row._hpBar:SetVertexColor(0.65, 0.12, 0.12, 0.85)
                row:SetBackdropBorderColor(0.98, 0.20, 0.20, 1.0)
                row._stateTag:SetText("|cFFFF4444阵亡|r")
            elseif isOff then
                row._hpBar:SetVertexColor(0.20, 0.22, 0.26, 0.50)
                row:SetBackdropBorderColor(0.16, 0.18, 0.24, 0.80)
                row._stateTag:SetText("|cFF7A8291离线|r")
            else
                row._hpBar:SetVertexColor(cc.r * 0.68, cc.g * 0.68, cc.b * 0.68, 0.82)
                row:SetBackdropBorderColor(isMe and 1.0 or (m.inCombat and 0.94 or 0.18), isMe and 0.82 or (m.inCombat and 0.54 or 0.22), isMe and 0.0 or (m.inCombat and 0.22 or 0.30), 0.95)
                if m.inCombat then row._stateTag:SetText("|cFFF08A38战斗|r")
                elseif m.status == "alt_online" then row._stateTag:SetText("|cFF5ED0FF小号|r")
                elseif m.hpPct and m.hpPct >= 0 then row._stateTag:SetText("|cFF8ED8A4" .. m.hpPct .. "%|r")
                else row._stateTag:SetText("") end
            end

            if not isOff and m.xpPct and m.xpPct > 0 then
                row._xpBar:SetWidth(math.max(2, math.floor(460 * math.min(1.0, m.xpPct / 100))))
                row._xpBar:Show()
            else
                row._xpBar:Hide()
            end

            row._btnFollow:SetShown(not isMe)
            if not isMe and QR.Follows then
                local flw = QR.Follows:IsFollowing(m.key)
                row._btnFollow:SetLabel(flw and "已关注" or "关注")
                row._btnFollow:SetActiveStyle(flw)
            end
            row._btnReal:SetShown(not isMe)
            row._btnKick:SetShown(isLeader and not isMe)
        else
            row._stripe:SetColorTexture(0.16, 0.18, 0.24, 0.35)
            row._hpBar:SetWidth(1)
            row._hpBar:SetVertexColor(0.1, 0.1, 0.1, 0.1)
            row._xpBar:Hide()
            row._lvTxt:SetText("")
            row._nameTxt:SetText("|cFF4A5264+ 空位（右侧邀人或右键玩家头像）|r")
            row._zoneTxt:SetText("")
            row._stateTag:SetText("")
            row._btnFollow:Hide()
            row._btnReal:Hide()
            row._btnKick:Hide()
            row:SetBackdropBorderColor(0.14, 0.16, 0.22, 0.65)
        end
    end

    self:RefreshPartyChatLog()

    local showUp = isLeader and self.showUpgradeDrawer
    pv._rightNormal:SetShown(not showUp)
    pv._rightUpgrade:SetShown(showUp)

    if not showUp then
        pv._invCard:SetShown(isLeader)
        pv._btnUpgradeOpen:SetShown(isLeader)
        pv._btnPDisband:SetLabel(isLeader and "解散小队" or "退出小队")
        if isLeader then
            local code = QR.State:ExportActivityCode()
            if code and pv._pCodeIn:GetText() ~= code then pv._pCodeIn:SetText(code) end
            local pendCount = 0
            for _ in pairs(QR.State.pendingInvites) do pendCount = pendCount + 1 end
            pv._pPendLbl:SetText(pendCount > 0 and string.format("|cFFF2BE35等待 %d 人接受邀请中...|r", pendCount) or "右键游戏内玩家头像也能直接拉进此小队。")
        end
        pv._cbPMap:SetChecked(QR.State.db.settings.showWorldMapPins ~= false)
        pv._cbPShare:SetChecked(QR.State.db.settings.shareMapPosition ~= false)
        pv._cbPEvt:SetChecked(QR.State.db.settings.announceGroupEvents ~= false)
    end
end

-- ==================== 2. ACTIVE RAID VIEW (PURE RL vs PURE MEMBER, SIZE >= 10) ====================
function QR.UI.Manager:BuildActiveRaidView(f, page)
    local active = CreateFrame("Frame", nil, page)
    active:SetAllPoints(page)
    f._activeView = active

    local metaBar = CreateFrame("Frame", nil, active, "BackdropTemplate")
    metaBar:SetPoint("TOPLEFT", 0, 0)
    metaBar:SetPoint("TOPRIGHT", 0, 0)
    metaBar:SetHeight(34)
    QR.Theme.ApplyCardStyle(metaBar, { 0.06, 0.08, 0.11, 0.96 }, QR.Theme.COLORS.dimBorder)
    f._metaBar = metaBar

    local metaStats = metaBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    metaStats:SetPoint("LEFT", 10, 0)
    metaStats:SetJustifyH("LEFT")
    metaStats:SetWordWrap(false)
    f._metaStats = metaStats

    local codeStrip = CreateFrame("Frame", nil, metaBar)
    codeStrip:SetPoint("RIGHT", -6, 0)
    codeStrip:SetSize(376, 24)
    f._rlCodeStrip = codeStrip

    local codeLbl = codeStrip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    codeLbl:SetPoint("LEFT", 0, 0)
    codeLbl:SetText("|cFFF3D27A活动码:|r")

    local codeIn = QR.Theme.CreateInput(codeStrip, 184, 22, "QRA1:...")
    codeIn:SetPoint("LEFT", codeLbl, "RIGHT", 4, 0)
    codeIn:SetScript("OnEditFocusGained", function(sb)
        sb:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
        sb:HighlightText()
    end)
    f._inlineCodeBox = codeIn

    local btnCopyInline = QR.Theme.CreateButton(codeStrip, 74, 22, "全选复制", "gold")
    btnCopyInline:SetPoint("LEFT", codeIn, "RIGHT", 5, 0)
    btnCopyInline:SetScript("OnClick", function()
        local code = QR.State:ExportActivityCode()
        if code then
            codeIn:SetText(code)
            codeIn:SetFocus()
            codeIn:HighlightText()
            QR.Compat.Print("活动码已全选，直接按 |cFFFFD100Ctrl+C|r 发群即可！")
        end
    end)

    local btnMiniHud = QR.Theme.CreateButton(codeStrip, 56, 22, "悬浮框", "secondary")
    btnMiniHud:SetPoint("LEFT", btnCopyInline, "RIGHT", 5, 0)
    btnMiniHud:SetScript("OnClick", function()
        f:Hide()
        QR.UI.RaidHUD:ShowOnScreen()
    end)

    local memConnLbl = metaBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    memConnLbl:SetPoint("RIGHT", -10, 0)
    f._memConnLbl = memConnLbl

    local runBar = CreateFrame("Frame", nil, active)
    runBar:SetPoint("TOPLEFT", 0, -38)
    runBar:SetSize(642, 22)
    f._runBar = runBar
    for i = 1, 6 do
        local rb = QR.Theme.CreateButton(runBar, 102, 20, "第" .. i .. "车", "secondary")
        rb:SetPoint("LEFT", (i - 1) * 106, 0)
        rb:SetScript("OnClick", function() QR.State:ActivateImportedRun(i) end)
        rb:Hide()
        self.runBtns[i] = rb
    end

    local gridArea = CreateFrame("Frame", nil, active)
    gridArea:SetPoint("TOPLEFT", 0, -40)
    gridArea:SetSize(642, 428)
    f._gridArea = gridArea

    local dragHint = gridArea:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dragHint:SetPoint("TOPLEFT", 2, 0)
    dragHint:SetText("拖动换队 · 右键切职责/催切大号 · Ctrl+左键密语 · Shift+右键移出 · /q 虚拟团聊 · 按 M 看大地图")
    f._dragHint = dragHint

    local ghost = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    ghost:SetSize(136, 26)
    ghost:SetFrameStrata("TOOLTIP")
    QR.Theme.ApplyCardStyle(ghost, { 0.22, 0.18, 0.10, 0.95 }, QR.Theme.COLORS.goldBright)
    local gTxt = ghost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gTxt:SetPoint("CENTER", 0, 0)
    ghost._text = gTxt
    ghost:Hide()
    self.dragGhost = ghost

    for g = 1, 8 do
        local gBox = CreateFrame("Frame", nil, gridArea, "BackdropTemplate")
        gBox:SetSize(156, 178)
        QR.Theme.ApplyCardStyle(gBox, { 0.06, 0.08, 0.11, 0.94 }, QR.Theme.COLORS.dimBorder)
        gBox._groupIndex = g

        local gHead = gBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        gHead:SetPoint("TOPLEFT", 6, -4)
        gBox._head = gHead

        local gCount = gBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        gCount:SetPoint("TOPRIGHT", -6, -4)
        gBox._count = gCount

        gBox._slots = {}
        for s = 1, 5 do
            local slot = CreateFrame("Button", nil, gBox, "BackdropTemplate")
            slot:SetSize(148, 28)
            slot:SetPoint("TOPLEFT", 4, -(20 + (s - 1) * 31))
            QR.Theme.ApplyCardStyle(slot, QR.Theme.COLORS.slotBg, { 0.18, 0.20, 0.27, 0.9 })
            slot._groupIndex = g
            slot._slotIndex = s
            slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            slot:RegisterForDrag("LeftButton")

            local bar = slot:CreateTexture(nil, "BACKGROUND")
            bar:SetPoint("TOPLEFT", 1, -1)
            bar:SetPoint("BOTTOMLEFT", 1, 1)
            bar:SetWidth(3)
            slot._classBar = bar

            local roleTxt = slot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            roleTxt:SetPoint("LEFT", 6, 0)
            roleTxt:SetWidth(12)
            roleTxt:SetJustifyH("CENTER")
            slot._roleTxt = roleTxt

            local dot = slot:CreateTexture(nil, "OVERLAY")
            dot:SetSize(6, 6)
            dot:SetPoint("RIGHT", -5, 0)
            slot._dot = dot

            local badge = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            badge:SetPoint("RIGHT", dot, "LEFT", -3, 0)
            badge:SetJustifyH("RIGHT")
            badge:SetWordWrap(false)
            slot._badge = badge

            local nameTxt = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameTxt:SetPoint("LEFT", roleTxt, "RIGHT", 2, 0)
            nameTxt:SetPoint("RIGHT", badge, "LEFT", -3, 0)
            nameTxt:SetJustifyH("LEFT")
            nameTxt:SetWordWrap(false)
            slot._nameTxt = nameTxt

            local zoneTxt = slot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            zoneTxt:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 7, 2)
            zoneTxt:SetPoint("RIGHT", badge, "LEFT", -4, 0)
            zoneTxt:SetJustifyH("LEFT")
            zoneTxt:SetWordWrap(false)
            slot._zoneTxt = zoneTxt

            slot:SetScript("OnEnter", function(selfBtn)
                if selfBtn._member then QR.Theme.ShowMemberTooltip(selfBtn, selfBtn._member, QR.State.raid) end
            end)
            slot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

            slot:SetScript("OnDragStart", function(selfBtn)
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

            slot:SetScript("OnDragStop", function()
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
                                QR.State:MoveOrSwapMember(dragged, tg, ts); return
                            end
                        end
                        if tbBox.IsMouseOver and tbBox:IsMouseOver() then
                            QR.State:MoveOrSwapMember(dragged, tg, nil); return
                        end
                    end
                end
            end)

            slot:SetScript("OnClick", function(selfBtn, mouseBtn)
                local m = selfBtn._member
                if mouseBtn == "LeftButton" and m then
                    if IsControlKeyDown and IsControlKeyDown() then
                        QR.State:WhisperMemberSmart(m.key)
                    elseif m.unverifiedAlt and QR.State:IsLeader() then
                        QR.State:ConfirmUnverifiedAlt(m.key)
                    end
                    return
                end
                if not QR.State:IsLeader() then return end
                if mouseBtn == "RightButton" and m then
                    if IsShiftKeyDown and IsShiftKeyDown() then
                        QR.State:KickMember(m.key)
                    elseif m.status == "alt_online" then
                        QR.State:PromptSwitchToMain(m.key)
                    else
                        local order = { TANK = "HEALER", HEALER = "DPS", DPS = "TANK" }
                        QR.State:SetMemberRole(m.key, order[m.role] or "DPS")
                    end
                elseif mouseBtn == "LeftButton" and not m then
                    self.preferredGroup = selfBtn._groupIndex
                    if f._prefGroupLabel then f._prefGroupLabel:SetText("目标: 第" .. selfBtn._groupIndex .. "队") end
                    if f._inviteInput then f._inviteInput:SetFocus() end
                end
            end)

            gBox._slots[s] = slot
        end
        self.groups[g] = gBox
    end

    -- ==================== RL CLEAN SIDEBAR (218px wide) ====================
    local rlSide = CreateFrame("Frame", nil, active, "BackdropTemplate")
    rlSide:SetPoint("TOPRIGHT", 0, -40)
    rlSide:SetPoint("BOTTOMRIGHT", 0, 0)
    rlSide:SetWidth(218)
    QR.Theme.ApplyCardStyle(rlSide, { 0.06, 0.08, 0.11, 0.96 }, QR.Theme.COLORS.dimBorder)
    f._rlSide = rlSide

    local invTitle = rlSide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    invTitle:SetPoint("TOPLEFT", 10, -10)
    invTitle:SetText("|cFFF3D27A邀请入团|r")

    local prefLabel = rlSide:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    prefLabel:SetPoint("TOPRIGHT", -10, -10)
    prefLabel:SetText("目标: 自动")
    f._prefGroupLabel = prefLabel

    local invInput = QR.Theme.CreateInput(rlSide, 138, 24, "输入角色名...")
    invInput:SetPoint("TOPLEFT", 10, -28)
    f._inviteInput = invInput

    local btnInv = QR.Theme.CreateButton(rlSide, 54, 24, "邀请", "gold")
    btnInv:SetPoint("LEFT", invInput, "RIGHT", 6, 0)
    local function doSendInvite()
        local ok, err = QR.State:SendVirtualInvite(invInput:GetText(), self.preferredGroup)
        if ok then
            invInput:SetText("")
            invInput:ClearFocus()
            self.preferredGroup = nil
            prefLabel:SetText("目标: 自动")
        elseif err then
            QR.Compat.PrintError(err)
        end
    end
    btnInv:SetScript("OnClick", doSendInvite)
    invInput:SetScript("OnEnterPressed", doSendInvite)

    local btnTarget = QR.Theme.CreateButton(rlSide, 198, 24, "邀请当前选中目标", "secondary")
    btnTarget:SetPoint("TOPLEFT", 10, -58)
    btnTarget:SetScript("OnClick", function()
        if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
            if not QR.Compat.IsSameFactionUnit("target") then
                QR.Compat.PrintError("无法邀请对立阵营玩家（联盟与部落不支持跨阵营虚拟组队与真实进团）。")
                return
            end
            local tName, tRealm = UnitName("target")
            local _, tCls = UnitClass("target")
            local full = (tRealm and tRealm ~= "") and (tName .. "-" .. tRealm) or tName
            local ok, err = QR.State:SendVirtualInvite(full, self.preferredGroup, "DPS", tCls)
            if not ok and err then QR.Compat.PrintError(err) end
        else
            QR.Compat.PrintError("请先选中一名同阵营玩家作为目标。")
        end
    end)

    local pendTitle = rlSide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pendTitle:SetPoint("TOPLEFT", 10, -90)
    pendTitle:SetText("|cFFF3D27A等待回应 (0)|r")
    f._pendTitle = pendTitle

    local pendEmpty = rlSide:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pendEmpty:SetPoint("TOPLEFT", 10, -108)
    pendEmpty:SetWidth(198)
    pendEmpty:SetJustifyH("LEFT")
    pendEmpty:SetText("也可右键玩家头像邀请；5 秒无回执可一键转无插件占位。")
    f._pendEmpty = pendEmpty

    for i = 1, 2 do
        local row = CreateFrame("Frame", nil, rlSide, "BackdropTemplate")
        row:SetSize(198, 44)
        row:SetPoint("TOPLEFT", 10, -(108 + (i - 1) * 48))
        QR.Theme.ApplyCardStyle(row, { 0.10, 0.12, 0.17, 0.94 }, { 0.24, 0.27, 0.36, 0.9 })

        local rName = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rName:SetPoint("TOPLEFT", 6, -4)
        rName:SetPoint("RIGHT", -22, 0)
        rName:SetJustifyH("LEFT")
        rName:SetWordWrap(false)
        row._name = rName

        local bDel = QR.Theme.CreateButton(row, 16, 16, "×", "secondary")
        bDel:SetPoint("TOPRIGHT", -4, -4)
        bDel:SetScript("OnClick", function() if row._key then QR.State:CancelPendingInvite(row._key) end end)

        local rSub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rSub:SetPoint("BOTTOMLEFT", 6, 4)
        rSub:SetPoint("RIGHT", -68, 0)
        rSub:SetJustifyH("LEFT")
        rSub:SetWordWrap(false)
        row._sub = rSub

        local bConv = QR.Theme.CreateButton(row, 62, 18, "转占位", "gold")
        bConv:SetPoint("BOTTOMRIGHT", -4, 4)
        bConv:SetScript("OnClick", function()
            if row._key then QR.State:ConvertPendingToPlaceholder(row._key, QR.State.db.settings.whisperOnPlaceholder) end
        end)
        row._btnConv = bConv
        row:Hide()
        self.pendingRows[i] = row
    end

    local btnRC = QR.Theme.CreateButton(rlSide, 96, 24, "点名确认", "secondary")
    btnRC:SetPoint("TOPLEFT", 10, -210)
    btnRC:SetScript("OnClick", function()
        QR.UI.Dialogs:ShowPrompt("发起虚拟就位确认", "附带留言（大号与在线小号都会收到）：", "10分钟后开组，请备好药水！", function(txt)
            QR.State:StartReadyCheck(txt)
        end)
    end)

    local btnAnn = QR.Theme.CreateButton(rlSide, 96, 24, "发团公告", "secondary")
    btnAnn:SetPoint("LEFT", btnRC, "RIGHT", 6, 0)
    btnAnn:SetScript("OnClick", function()
        QR.UI.Dialogs:ShowPrompt("广播虚拟团队公告", "全团在线大号和小号顶部都会弹出提醒：", "20:00 门口集合，准备开组！", function(txt)
            QR.State:BroadcastAnnouncement(txt)
        end)
    end)

    local btnAlts = QR.Theme.CreateButton(rlSide, 126, 24, "催小号切大号", "cyan")
    btnAlts:SetPoint("TOPLEFT", 10, -240)
    btnAlts:SetScript("OnClick", function() QR.Bridge:PromptAllAltsToSwitch() end)
    f._btnAlts = btnAlts

    local btnRLChat = QR.Theme.CreateButton(rlSide, 66, 24, "团聊 /q", "secondary")
    btnRLChat:SetPoint("LEFT", btnAlts, "RIGHT", 6, 0)
    btnRLChat:SetScript("OnClick", function()
        QR.UI.RaidHUD:ShowOnScreen(true)
    end)

    local cbMapPinsRL = QR.Theme.CreateCheckbox(rlSide, "世界地图显示全团位置", QR.State.db.settings.showWorldMapPins ~= false, function(v)
        QR.State.db.settings.showWorldMapPins = v
        QR.UI.WorldMapPins:Refresh()
    end)
    cbMapPinsRL:SetPoint("TOPLEFT", 8, -274)
    f._cbMapPinsRL = cbMapPinsRL

    local cbSharePosRL = QR.Theme.CreateCheckbox(rlSide, "向全团共享我的位置", QR.State.db.settings.shareMapPosition ~= false, function(v)
        QR.State.db.settings.shareMapPosition = v
        QR.State:ReportLocationIfChanged(true)
    end)
    cbSharePosRL:SetPoint("TOPLEFT", 8, -298)
    f._cbSharePosRL = cbSharePosRL

    local btnGoLaunch = QR.Theme.CreateButton(rlSide, 198, 38, "下一步：去一键开组 →", "primary")
    btnGoLaunch:SetPoint("BOTTOMLEFT", 10, 42)
    btnGoLaunch:SetScript("OnClick", function() QR.UI.Launch:Show() end)

    local btnCollapseHud = QR.Theme.CreateButton(rlSide, 110, 24, "收起看悬浮框", "secondary")
    btnCollapseHud:SetPoint("BOTTOMLEFT", 10, 10)
    btnCollapseHud:SetScript("OnClick", function()
        f:Hide()
        QR.UI.RaidHUD:ShowOnScreen()
    end)

    local btnDisband = QR.Theme.CreateButton(rlSide, 82, 24, "结束活动", "danger")
    btnDisband:SetPoint("LEFT", btnCollapseHud, "RIGHT", 6, 0)
    btnDisband:SetScript("OnClick", function() QR.State:DisbandRaid() end)

    -- ==================== MEMBER CLEAN SIDEBAR (216px wide) ====================
    local memSide = CreateFrame("Frame", nil, active, "BackdropTemplate")
    memSide:SetPoint("TOPRIGHT", 0, -40)
    memSide:SetPoint("BOTTOMRIGHT", 0, 0)
    memSide:SetWidth(216)
    QR.Theme.ApplyCardStyle(memSide, { 0.06, 0.08, 0.11, 0.96 }, QR.Theme.COLORS.dimBorder)
    f._memberSide = memSide

    local msTitle = memSide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    msTitle:SetPoint("TOPLEFT", 10, -10)
    msTitle:SetText("|cFFF3D27A我的当前状态|r")

    local statusChoices = { "做任务中", "玩小号中", "主城待命", "副本门口" }
    local statusBtns = {}
    for idx, tag in ipairs(statusChoices) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        local b = QR.Theme.CreateButton(memSide, 95, 24, tag, "secondary")
        b:SetPoint("TOPLEFT", 10 + col * 101, -(30 + row * 28))
        b:SetScript("OnClick", function()
            QR.State:SendHeartbeat(tag)
            for k, sb in pairs(statusBtns) do sb:SetActiveStyle(k == tag) end
            QR.Compat.Print("已上报当前状态：" .. tag)
        end)
        statusBtns[tag] = b
    end
    statusBtns["做任务中"]:SetActiveStyle(true)

    local prefTitle = memSide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    prefTitle:SetPoint("TOPLEFT", 10, -96)
    prefTitle:SetText("|cFFF3D27A个人开关|r")

    local cbAutoAcc = QR.Theme.CreateCheckbox(memSide, "自动接受团长真邀请", QR.State.db.settings.autoAcceptFromLeader, function(v)
        QR.State.db.settings.autoAcceptFromLeader = v
    end)
    cbAutoAcc:SetPoint("TOPLEFT", 8, -114)
    f._cbAutoAcc = cbAutoAcc

    local cbMemShare = QR.Theme.CreateCheckbox(memSide, "世界地图共享我的位置", QR.State.db.settings.shareMapPosition ~= false, function(v)
        QR.State.db.settings.shareMapPosition = v
        QR.State:ReportLocationIfChanged(true)
    end)
    cbMemShare:SetPoint("TOPLEFT", 8, -140)
    f._cbMemShare = cbMemShare

    local cbMemMapShow = QR.Theme.CreateCheckbox(memSide, "大地图显示虚拟队友", QR.State.db.settings.showWorldMapPins ~= false, function(v)
        QR.State.db.settings.showWorldMapPins = v
        QR.UI.WorldMapPins:Refresh()
    end)
    cbMemMapShow:SetPoint("TOPLEFT", 8, -166)
    f._cbMemMapShow = cbMemMapShow

    local cbAutoHide = QR.Theme.CreateCheckbox(memSide, "进真团自动隐藏框体", QR.State.db.settings.autoHideInRealRaid, function(v)
        QR.State.db.settings.autoHideInRealRaid = v
        QR.UI.RaidHUD:Refresh()
        QR.UI.WorldMapPins:Refresh()
    end)
    cbAutoHide:SetPoint("TOPLEFT", 8, -192)
    f._cbAutoHide = cbAutoHide

    local btnMemChat = QR.Theme.CreateButton(memSide, 95, 24, "团聊 /q", "cyan")
    btnMemChat:SetPoint("BOTTOMLEFT", 10, 72)
    btnMemChat:SetScript("OnClick", function()
        QR.UI.RaidHUD:ShowOnScreen(true)
    end)

    local btnResync = QR.Theme.CreateButton(memSide, 95, 24, "重新同步", "secondary")
    btnResync:SetPoint("LEFT", btnMemChat, "RIGHT", 6, 0)
    btnResync:SetScript("OnClick", function()
        QR.State:RequestSnapshotFromLeader()
        QR.Compat.Print("已向团长发送报到同步请求。")
    end)

    local btnMemTeam = QR.Theme.CreateButton(memSide, 196, 24, "称呼与永久团队设置", "secondary")
    btnMemTeam:SetPoint("BOTTOMLEFT", 10, 42)
    btnMemTeam:SetScript("OnClick", function()
        self.advancedSub = "team"
        self:SelectTab("advanced")
    end)

    local btnLeave = QR.Theme.CreateButton(memSide, 196, 24, "退出本次虚拟活动", "danger")
    btnLeave:SetPoint("BOTTOMLEFT", 10, 12)
    btnLeave:SetScript("OnClick", function() QR.State:LeaveRaid() end)
end

-- ==================== 3. ADVANCED TAB (TEAM CODES + IMPORT/EXPORT + SETTINGS) ====================
function QR.UI.Manager:BuildAdvancedTab(f, page)
    local subTeamBtn = QR.Theme.CreateButton(page, 178, 26, "固定团永久码 & 个人称呼", "secondary")
    subTeamBtn:SetPoint("TOPLEFT", 0, 0)

    local subImportBtn = QR.Theme.CreateButton(page, 198, 26, "小程序导入导出 & 活动设置", "secondary")
    subImportBtn:SetPoint("LEFT", subTeamBtn, "RIGHT", 8, 0)

    f._subTeamBtn = subTeamBtn
    f._subImportBtn = subImportBtn

    local teamSub = CreateFrame("Frame", nil, page)
    teamSub:SetPoint("TOPLEFT", 0, -34)
    teamSub:SetPoint("BOTTOMRIGHT", 0, 0)
    f._advTeamSub = teamSub

    local importSub = CreateFrame("Frame", nil, page)
    importSub:SetPoint("TOPLEFT", 0, -34)
    importSub:SetPoint("BOTTOMRIGHT", 0, 0)
    importSub:Hide()
    f._advImportSub = importSub

    subTeamBtn:SetScript("OnClick", function() self:SelectAdvancedSub("team") end)
    subImportBtn:SetScript("OnClick", function() self:SelectAdvancedSub("import") end)

    -- -------- Sub-view 3A: Identity & Permanent Team Codes (QRT1) --------
    local leftCol = CreateFrame("Frame", nil, teamSub, "BackdropTemplate")
    leftCol:SetPoint("TOPLEFT", 0, 0)
    leftCol:SetPoint("BOTTOMLEFT", 0, 0)
    leftCol:SetWidth(428)
    QR.Theme.ApplyCardStyle(leftCol, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.dimBorder)

    local pHead = leftCol:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pHead:SetPoint("TOPLEFT", 14, -12)
    pHead:SetText("|cFFFFD100一、我的账号称呼（大小号通用认人）|r")

    local aliasLbl = leftCol:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    aliasLbl:SetPoint("TOPLEFT", 14, -38)
    aliasLbl:SetText("称呼/YY名：")

    local aliasIn = QR.Theme.CreateInput(leftCol, 198, 24, "如：老王 / 猛虎")
    aliasIn:SetPoint("LEFT", aliasLbl, "RIGHT", 6, 0)
    f._aliasInput = aliasIn

    local btnSaveAlias = QR.Theme.CreateButton(leftCol, 76, 24, "保存", "gold")
    btnSaveAlias:SetPoint("LEFT", aliasIn, "RIGHT", 8, 0)
    btnSaveAlias:SetScript("OnClick", function()
        QR.Identity:SetAlias(aliasIn:GetText())
        aliasIn:ClearFocus()
        QR.Compat.Print("已更新我的称呼为：" .. QR.Identity:GetAlias())
    end)

    local charsLbl = leftCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    charsLbl:SetPoint("TOPLEFT", 14, -70)
    charsLbl:SetWidth(400)
    charsLbl:SetJustifyH("LEFT")
    f._myCharsText = charsLbl

    local jHead = leftCol:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    jHead:SetPoint("TOPLEFT", 14, -124)
    jHead:SetText("|cFFFFD100二、绑定固定团永久码（QRT1:...）|r")

    local joinCodeIn = QR.Theme.CreateInput(leftCol, 304, 26, "粘贴团长群公告里的 QRT1:... 永久码")
    joinCodeIn:SetPoint("TOPLEFT", 14, -148)

    local btnJoinTeam = QR.Theme.CreateButton(leftCol, 88, 26, "永久绑定", "cyan")
    btnJoinTeam:SetPoint("LEFT", joinCodeIn, "RIGHT", 8, 0)
    btnJoinTeam:SetScript("OnClick", function()
        local ok, res = QR.Identity:JoinTeamByCode(joinCodeIn:GetText())
        if ok then
            joinCodeIn:SetText("")
            joinCodeIn:ClearFocus()
        else
            QR.Compat.PrintError(tostring(res))
        end
    end)

    local cbAutoJoin = QR.Theme.CreateCheckbox(leftCol, "已绑定团队开活动时自动加入虚拟团", QR.State.db.settings.autoJoinBoundTeam, function(v)
        QR.State.db.settings.autoJoinBoundTeam = v
    end)
    cbAutoJoin:SetPoint("TOPLEFT", 12, -180)
    f._cbAutoJoin = cbAutoJoin

    for i = 1, 4 do
        local row = CreateFrame("Frame", nil, leftCol, "BackdropTemplate")
        row:SetSize(400, 44)
        row:SetPoint("TOPLEFT", 14, -(212 + (i - 1) * 48))
        QR.Theme.ApplyCardStyle(row, { 0.08, 0.10, 0.14, 0.95 }, { 0.22, 0.30, 0.42, 0.9 })

        local rn = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rn:SetPoint("TOPLEFT", 8, -6)
        row._name = rn

        local rs = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rs:SetPoint("BOTTOMLEFT", 8, 6)
        rs:SetWidth(260)
        rs:SetJustifyH("LEFT")
        rs:SetWordWrap(false)
        row._sub = rs

        local bPing = QR.Theme.CreateButton(row, 58, 20, "报到", "secondary")
        bPing:SetPoint("RIGHT", -54, 0)
        bPing:SetScript("OnClick", function()
            if row._teamId then
                QR.Identity:ProbeJoinedTeam(row._teamId)
                QR.Compat.Print("正在向团队联络锚点发送上线报到...")
            end
        end)

        local bLeave = QR.Theme.CreateButton(row, 44, 20, "解绑", "danger")
        bLeave:SetPoint("RIGHT", -6, 0)
        bLeave:SetScript("OnClick", function()
            if row._teamId then QR.Identity:LeaveJoinedTeam(row._teamId) end
        end)

        row:Hide()
        self.joinedTeamRows[i] = row
    end

    local rightCol = CreateFrame("Frame", nil, teamSub, "BackdropTemplate")
    rightCol:SetPoint("TOPLEFT", leftCol, "TOPRIGHT", 10, 0)
    rightCol:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(rightCol, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBorder)

    local oHead = rightCol:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    oHead:SetPoint("TOPLEFT", 14, -12)
    oHead:SetText("|cFFFFD100三、团长专属 · 固定团永久唯一码|r")

    local teamNameIn = QR.Theme.CreateInput(rightCol, 266, 26, "输入团队名，如：猛虎固定团")
    teamNameIn:SetPoint("TOPLEFT", 14, -40)

    local btnNewTeam = QR.Theme.CreateButton(rightCol, 124, 26, "创建永久团队", "primary")
    btnNewTeam:SetPoint("LEFT", teamNameIn, "RIGHT", 8, 0)
    btnNewTeam:SetScript("OnClick", function()
        QR.Identity:CreateOwnedTeam(teamNameIn:GetText())
        teamNameIn:SetText("")
        teamNameIn:ClearFocus()
    end)

    local ownedSummary = rightCol:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ownedSummary:SetPoint("TOPLEFT", 14, -76)
    ownedSummary:SetWidth(400)
    ownedSummary:SetJustifyH("LEFT")
    f._ownedSummary = ownedSummary

    local btnCopyTeamCode = QR.Theme.CreateButton(rightCol, 398, 30, "生成并复制团队永久唯一码 (QRT1:...)", "gold")
    btnCopyTeamCode:SetPoint("TOPLEFT", 14, -110)
    btnCopyTeamCode:SetScript("OnClick", function()
        local team = QR.Identity:GetActiveOwnedTeam()
        if not team then QR.Compat.PrintError("请先在上方创建一个永久团队。"); return end
        local code = QR.Identity:ExportTeamCode(team.teamId)
        if code then
            QR.UI.Dialogs:ShowCopyCode("团队永久唯一码 · " .. team.teamName, "置顶在微信群公告，团员只需输入一次，大小号永久连通：", code)
        end
    end)

    local ancTitle = rightCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ancTitle:SetPoint("TOPLEFT", 14, -152)
    ancTitle:SetText("|cFFF3D27A常驻联络锚点角色（最多 5 个：团长大小号 + 副团长）：|r")

    local ancIn = QR.Theme.CreateInput(rightCol, 272, 24, "添加副团长/小号角色名...")
    ancIn:SetPoint("TOPLEFT", 14, -172)

    local btnAddAnc = QR.Theme.CreateButton(rightCol, 118, 24, "添加联络角色", "secondary")
    btnAddAnc:SetPoint("LEFT", ancIn, "RIGHT", 8, 0)
    btnAddAnc:SetScript("OnClick", function()
        local team = QR.Identity:GetActiveOwnedTeam()
        if not team then QR.Compat.PrintError("请先创建团队"); return end
        if QR.Identity:AddAnchor(team.teamId, ancIn:GetText()) then
            ancIn:SetText("")
            ancIn:ClearFocus()
        end
    end)

    for i = 1, 5 do
        local row = CreateFrame("Frame", nil, rightCol, "BackdropTemplate")
        row:SetSize(398, 28)
        row:SetPoint("TOPLEFT", 14, -(204 + (i - 1) * 32))
        QR.Theme.ApplyCardStyle(row, { 0.08, 0.10, 0.14, 0.95 }, { 0.22, 0.25, 0.34, 0.9 })

        local rn = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rn:SetPoint("LEFT", 10, 0)
        row._name = rn

        local bRem = QR.Theme.CreateButton(row, 48, 20, "移除", "secondary")
        bRem:SetPoint("RIGHT", -6, 0)
        bRem:SetScript("OnClick", function()
            local team = QR.Identity:GetActiveOwnedTeam()
            if team and row._anchorKey then QR.Identity:RemoveAnchor(team.teamId, row._anchorKey) end
        end)
        row._btnRem = bRem
        row:Hide()
        self.anchorRows[i] = row
    end

    local dirSummary = rightCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dirSummary:SetPoint("BOTTOMLEFT", 14, 12)
    dirSummary:SetWidth(398)
    dirSummary:SetJustifyH("LEFT")
    f._dirSummary = dirSummary

    -- -------- Sub-view 3B: Smart Import/Export (QRVP2) + Clean Raid Settings --------
    local impBox = CreateFrame("Frame", nil, importSub, "BackdropTemplate")
    impBox:SetPoint("TOPLEFT", 0, 0)
    impBox:SetPoint("BOTTOMLEFT", 0, 0)
    impBox:SetWidth(548)
    QR.Theme.ApplyCardStyle(impBox, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.goldBorder)

    local iHead = impBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    iHead:SetPoint("TOPLEFT", 14, -12)
    iHead:SetText("|cFFFFD100智能导入 / 导出（QRVP2 / TRG_DATA_V1 / QRA1 / QRT1 / QRF1 / 纯文本）|r")

    local iTip = impBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    iTip:SetPoint("TOPLEFT", 14, -34)
    iTip:SetWidth(520)
    iTip:SetJustifyH("LEFT")
    iTip:SetText("粘贴 QuickRaid 排班小程序导出的排班串，或每行「小队号 角色名 职责 昵称」纯文本名单：")

    local ebBg = CreateFrame("Frame", nil, impBox, "BackdropTemplate")
    ebBg:SetPoint("TOPLEFT", 14, -56)
    ebBg:SetPoint("BOTTOMRIGHT", -14, 54)
    QR.Theme.ApplyCardStyle(ebBg, { 0.04, 0.05, 0.08, 0.98 }, QR.Theme.COLORS.dimBorder)

    local eb = CreateFrame("EditBox", nil, ebBg)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject("ChatFontNormal")
    eb:SetPoint("TOPLEFT", 8, -8)
    eb:SetPoint("BOTTOMRIGHT", -8, 8)
    eb:SetScript("OnEscapePressed", function(sb) sb:ClearFocus() end)
    f._importBox = eb

    local btnImport = QR.Theme.CreateButton(impBox, 166, 30, "智能识别并导入", "primary")
    btnImport:SetPoint("BOTTOMLEFT", 14, 14)
    btnImport:SetScript("OnClick", function()
        local parsed, err = QR.ImportExport.ParseAny(eb:GetText())
        if not parsed then QR.Compat.PrintError("导入失败：" .. tostring(err)); return end
        if parsed.kind == "ACTIVITY_CODE" then
            local ok, info = QR.State:JoinRaidByCode(parsed.raw)
            if ok then eb:SetText(""); self:SelectTab("raid"); QR.UI.RaidHUD:ShowOnScreen()
            else QR.Compat.PrintError(tostring(info)) end
        elseif parsed.kind == "FOLLOW_CARD" then
            local ok, info = QR.Follows:FollowByCard(parsed.raw)
            if ok then eb:SetText(""); self:SelectTab("follows")
            else QR.Compat.PrintError(tostring(info)) end
        elseif parsed.kind == "TEAM_CODE" then
            local ok, info = QR.Identity:JoinTeamByCode(parsed.raw)
            if ok then eb:SetText(""); self:SelectAdvancedSub("team")
            else QR.Compat.PrintError(tostring(info)) end
        elseif parsed.kind == "ACTIVITY" then
            local ok, aErr = QR.State:LoadImportedActivity(parsed, 1)
            if ok then eb:SetText(""); self:SelectTab("raid")
            else QR.Compat.PrintError(tostring(aErr)) end
        elseif parsed.kind == "PLAIN_TEXT" then
            if not QR.State.raid then QR.State:CreateRaid("自定义排班团", self.createSize, "20:00") end
            local n = QR.State:ImportTextList(parsed.raw, false)
            QR.Compat.Print(string.format("已从纯文本批量发送 %d 份虚拟邀请。", n))
            eb:SetText(""); self:SelectTab("raid")
        end
    end)

    local btnImportPh = QR.Theme.CreateButton(impBox, 166, 30, "纯文本按占位导入", "secondary")
    btnImportPh:SetPoint("LEFT", btnImport, "RIGHT", 8, 0)
    btnImportPh:SetScript("OnClick", function()
        if not QR.State.raid then QR.State:CreateRaid("自定义排班团", self.createSize, "20:00") end
        local n = QR.State:ImportTextList(eb:GetText(), true)
        QR.Compat.Print(string.format("已导入 %d 名无插件占位成员。", n))
        eb:SetText(""); self:SelectTab("raid")
    end)

    local btnExportQRVP = QR.Theme.CreateButton(impBox, 172, 30, "导出当前排班 (QRVP2)", "gold")
    btnExportQRVP:SetPoint("BOTTOMRIGHT", -14, 14)
    btnExportQRVP:SetScript("OnClick", function()
        local s, err = QR.ImportExport.ExportCurrentRaidQRVP2()
        if s then
            eb:SetText(s); eb:SetFocus(); eb:HighlightText()
            QR.Compat.Print("已生成 QRVP2 排班串，直接按 Ctrl+C 复制！")
        else QR.Compat.PrintError(tostring(err)) end
    end)

    local setBox = CreateFrame("Frame", nil, importSub, "BackdropTemplate")
    setBox:SetPoint("TOPLEFT", impBox, "TOPRIGHT", 10, 0)
    setBox:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(setBox, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.dimBorder)

    local sHead = setBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sHead:SetPoint("TOPLEFT", 14, -12)
    sHead:SetText("|cFFFFD100活动规模与挂机巡检设置|r")

    local szLbl = setBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    szLbl:SetPoint("TOPLEFT", 14, -40)
    szLbl:SetText("切换当前活动人数规模：")

    local clientSizes = QR.Compat.GetClientSizes()
    local szGap = 6
    local szBtnW = math.floor((274 - (#clientSizes - 1) * szGap) / #clientSizes)
    local swMap = {}
    for idx, sz in ipairs(clientSizes) do
        local b = QR.Theme.CreateButton(setBox, szBtnW, 26, sz .. "人", "secondary")
        b:SetPoint("TOPLEFT", 14 + (idx - 1) * (szBtnW + szGap), -60)
        b:SetScript("OnClick", function()
            local ok, err = QR.State:UpdateMeta(nil, sz, nil)
            if not ok and err then QR.Compat.PrintError(err) end
        end)
        swMap[sz] = b
    end
    f._sizeSwitchBtns = swMap

    local scanHead = setBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    scanHead:SetPoint("TOPLEFT", 14, -102)
    scanHead:SetText("|cFFF3D27A挂机自动巡检（低频静默寻址大号/小号）|r")

    local cbScan = QR.Theme.CreateCheckbox(setBox, "每 75 秒低频探测待上线成员", QR.State.db.settings.autoScanEnabled, function(v)
        QR.Scanner:SetEnabled(v)
    end)
    cbScan:SetPoint("TOPLEFT", 12, -122)
    f._cbScan = cbScan

    local btnScanNow = QR.Theme.CreateButton(setBox, 274, 26, "立即执行一轮巡检", "cyan")
    btnScanNow:SetPoint("TOPLEFT", 14, -150)
    btnScanNow:SetScript("OnClick", function()
        local n = QR.Scanner:ScanNow()
        QR.Compat.Print(string.format("已完成一轮巡检，探测 %d 个待上线大号/小号。", n))
    end)

    local cbWhisp = QR.Theme.CreateCheckbox(setBox, "无插件转占位时密语通知对方", QR.State.db.settings.whisperOnPlaceholder, function(v)
        QR.State.db.settings.whisperOnPlaceholder = v
    end)
    cbWhisp:SetPoint("TOPLEFT", 12, -186)
    f._cbWhisp = cbWhisp

    local cbHideReal = QR.Theme.CreateCheckbox(setBox, "进真实团队后自动隐藏悬浮框与地图点", QR.State.db.settings.autoHideInRealRaid, function(v)
        QR.State.db.settings.autoHideInRealRaid = v
        QR.UI.RaidHUD:Refresh()
        QR.UI.WorldMapPins:Refresh()
    end)
    cbHideReal:SetPoint("TOPLEFT", 12, -212)
    f._cbHideReal = cbHideReal

    local demoHead = setBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    demoHead:SetPoint("TOPLEFT", 14, -252)
    demoHead:SetText("|cFFF3D27A单人本地演示（不发任何网络包，按 M 看地图）：|r")

    local demoList = { 5 }
    for _, sz in ipairs(clientSizes) do demoList[#demoList + 1] = sz end
    local dBtnW = math.floor((274 - (#demoList - 1) * szGap) / #demoList)
    local demoDefaultSz = QR.Compat.GetDefaultDemoSize()
    for idx, sz in ipairs(demoList) do
        local lbl = (sz == 5) and "5人队" or (sz .. "人")
        local style = (sz == 5) and "cyan" or (sz == demoDefaultSz and "gold" or "secondary")
        local bd = QR.Theme.CreateButton(setBox, dBtnW, 26, lbl, style)
        bd:SetPoint("TOPLEFT", 14 + (idx - 1) * (dBtnW + szGap), -274)
        bd:SetScript("OnClick", function()
            QR.State:LoadDemoRaid(sz)
            f:Hide()
            QR.UI.RaidHUD:ShowOnScreen()
        end)
    end

    local syncLbl = setBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    syncLbl:SetPoint("BOTTOMLEFT", 14, 14)
    syncLbl:SetWidth(274)
    syncLbl:SetJustifyH("LEFT")
    f._syncLbl = syncLbl
end

-- ==================== TAB SWITCHING & REFRESH ====================

function QR.UI.Manager:RefreshFollowsBadge()
    local f = self.frame
    if not f or not f._btnTopFollows or not QR.Follows then return end
    local total, online = QR.Follows:GetCounts()
    local hasInb = false
    for _ in pairs(QR.Follows.inboundFollowers or {}) do hasInb = true; break end
    if hasInb then
        f._btnTopFollows:SetLabel("关注·新!")
    elseif online > 0 then
        f._btnTopFollows:SetLabel("关注(" .. online .. ")")
    elseif total > 0 then
        f._btnTopFollows:SetLabel("关注")
    else
        f._btnTopFollows:SetLabel("关注")
    end
end

function QR.UI.Manager:SelectAdvancedSub(subName)
    self.advancedSub = (subName == "import") and "import" or "team"
    local f = self.frame
    if not f then return end
    f._advTeamSub:SetShown(self.advancedSub == "team")
    f._advImportSub:SetShown(self.advancedSub == "import")
    f._subTeamBtn:SetActiveStyle(self.advancedSub == "team")
    f._subImportBtn:SetActiveStyle(self.advancedSub == "import")
    self:RefreshAdvancedTab()
end

function QR.UI.Manager:SelectTab(tabName)
    if tabName == "team" then
        self.advancedSub = "team"
        tabName = "advanced"
    elseif tabName == "import" then
        self.advancedSub = "import"
        tabName = "advanced"
    end
    if tabName == "launch" and (not QR.State.raid or QR.State:IsPartyMode() or not QR.State:IsLeader()) then
        tabName = "raid"
    end
    self.activeTab = tabName or "raid"
    self:Refresh()
end

function QR.UI.Manager:Show(tabName)
    if not self.frame then return end
    if tabName then
        self:SelectTab(tabName)
    else
        self:Refresh()
    end
    self.frame:Show()
end

function QR.UI.Manager:Toggle()
    if not self.frame then return end
    if self.frame:IsShown() then self.frame:Hide() else self:Show() end
end

function QR.UI.Manager:RefreshAdvancedTab()
    local f = self.frame
    if not f then return end

    f._aliasInput:SetText(QR.Identity:GetAlias())
    local chars = QR.Identity:GetMyCharsList()
    local names = {}
    for i = 1, math.min(8, #chars) do
        names[#names + 1] = QR.Compat.ColorizeName(chars[i].name, chars[i].classFile)
    end
    f._myCharsText:SetText("账号自动收录角色：" .. (#names > 0 and table.concat(names, " · ") or "暂无"))

    local jList = {}
    for _, jt in pairs(QR.State.db.joinedTeams) do jList[#jList + 1] = jt end
    table.sort(jList, function(a, b) return (a.joinedAt or 0) > (b.joinedAt or 0) end)
    for i = 1, 4 do
        local row = self.joinedTeamRows[i]
        local jt = jList[i]
        if jt then
            row._teamId = jt.teamId
            row._name:SetText(string.format("|cFFFFD100%s|r |cFF8A92A3(%s)|r", jt.teamName, jt.teamId))
            local anchorDisp = {}
            for k = 1, math.min(3, #(jt.anchors or {})) do
                anchorDisp[#anchorDisp + 1] = QR.Compat.DisplayName(jt.anchors[k])
            end
            local ack = QR.Identity.teamHelloAcked[jt.teamId]
            row._sub:SetText(ack and ("|cFF38D36E已连通团长:" .. QR.Compat.DisplayName(ack.anchor) .. "|r") or ("联络人: " .. table.concat(anchorDisp, ", ")))
            row:Show()
        else
            row._teamId = nil
            row:Hide()
        end
    end

    local owned = QR.Identity:GetActiveOwnedTeam()
    if owned then
        local dirCount = 0
        for _ in pairs(owned.directory or {}) do dirCount = dirCount + 1 end
        f._ownedSummary:SetText(string.format("主团队：|cFFFFD100%s|r  ID: |cFF38B6FF%s|r  口令: |cFF38D36E%s|r",
            owned.teamName, owned.teamId, owned.joinKey))
        f._dirSummary:SetText(string.format("已记忆 %d 位团员的大号/小号与称呼映射（自动更新）。", dirCount))
        for i = 1, 5 do
            local row = self.anchorRows[i]
            local anc = owned.anchors[i]
            if anc then
                row._anchorKey = anc
                row._name:SetText(string.format("%d. %s", i, anc))
                row._btnRem:SetShown(#owned.anchors > 1)
                row:Show()
            else
                row._anchorKey = nil
                row:Hide()
            end
        end
    else
        f._ownedSummary:SetText("|cFF8A92A3尚未创建永久团队。在上方输入团队名创建后即可生成 QRT1 永久码。|r")
        f._dirSummary:SetText("")
        for i = 1, 5 do self.anchorRows[i]:Hide() end
    end

    local raid = QR.State.raid
    local isLeader = raid and QR.State:IsLeader() or false
    for sz, btn in pairs(f._sizeSwitchBtns) do
        btn:SetActiveStyle(raid ~= nil and sz == raid.size)
    end
    f._cbScan:SetChecked(QR.Scanner.enabled)
    f._cbWhisp:SetChecked(QR.State.db.settings.whisperOnPlaceholder)
    f._cbHideReal:SetChecked(QR.State.db.settings.autoHideInRealRaid)
    f._cbAutoJoin:SetChecked(QR.State.db.settings.autoJoinBoundTeam)
    if raid then
        local lockTag = QR.Comm.isLockedDown and "|cFFF2BE35[副本锁]|r" or "|cFF38D36E[正常]|r"
        f._syncLbl:SetText(string.format("通信: %s · Rev#%d · 队列%d%s",
            lockTag, raid.rev or 1, QR.Comm:GetQueueDepth(), QR.State.isDemoMode and " (演示)" or ""))
    else
        f._syncLbl:SetText(isLeader and "" or "当前未开启活动，导入排班串将自动建团。")
    end
end

function QR.UI.Manager:RefreshPending()
    local f = self.frame
    if not f or not QR.State.raid then return end
    local list = {}
    for _, entry in pairs(QR.State.pendingInvites) do list[#list + 1] = entry end
    table.sort(list, function(a, b) return (a.sentAt or 0) > (b.sentAt or 0) end)

    f._pendTitle:SetText(string.format("|cFFF3D27A等待回应 (%d)|r", #list))
    f._pendEmpty:SetShown(#list == 0)
    for i = 1, 2 do
        local row = self.pendingRows[i]
        local entry = list[i]
        if entry then
            row._key = entry.key
            row._name:SetText(QR.Compat.ColorizeName(QR.Compat.DisplayName(entry.name), entry.classFile) .. string.format(" |cFF9EA6B8(%d队)|r", entry.group or 1))
            if entry.offline then
                row._sub:SetText("|cFFFF6666玩家不在线|r")
                row._btnConv:Show()
                row:SetBackdropBorderColor(0.85, 0.42, 0.22, 0.95)
            elseif entry.noAddon then
                row._sub:SetText("|cFFF08A38未装插件/无回执|r")
                row._btnConv:Show()
                row:SetBackdropBorderColor(0.92, 0.54, 0.22, 0.95)
            elseif entry.acked then
                row._sub:SetText("|cFF38D36E已收到，待确认|r")
                row._btnConv:Hide()
                row:SetBackdropBorderColor(0.22, 0.65, 0.35, 0.9)
            else
                row._sub:SetText("|cFFF2BE35等待回执 (5秒)...|r")
                row._btnConv:Hide()
                row:SetBackdropBorderColor(0.24, 0.27, 0.36, 0.9)
            end
            row:Show()
        else
            row._key = nil
            row:Hide()
        end
    end
end

function QR.UI.Manager:Refresh()
    local f = self.frame
    if not f then return end

    local raid = QR.State.raid
    local isParty = QR.State:IsPartyMode()
    local isLeader = raid and QR.State:IsLeader() or false
    local tab = self.activeTab

    if tab == "launch" and (not isLeader or isParty) then
        tab = "raid"
        self.activeTab = "raid"
    end

    -- Dynamic Window Size
    if tab == "advanced" then
        f:SetSize(884, 526)
    elseif tab == "follows" then
        f:SetSize(768, 476)
    elseif not raid then
        f:SetSize(620, 468)
    elseif isParty then
        f:SetSize(786, 490)
    elseif isLeader then
        f:SetSize(884, 526)
    else
        f:SetSize(796, 456)
    end

    self:RefreshFollowsBadge()

    -- RL 3-step tabs ONLY when RL is in a raid (size >= 10) and not viewing Follows!
    local showRLTabs = isLeader and not isParty and tab ~= "follows"
    for k, btn in pairs(f._rlTabs) do
        btn:SetShown(showRLTabs)
        btn:SetActiveStyle(k == tab)
    end

    if showRLTabs then
        f._btnTopAux:Hide()
        f._btnTopFollows:Show()
        f._btnTopFollows:ClearAllPoints()
        f._btnTopFollows:SetPoint("RIGHT", f._rlTabs.raid, "LEFT", -6, 0)
        f._title:ClearAllPoints()
        f._title:SetPoint("LEFT", f._titleBar, "LEFT", 12, 0)
        f._title:SetPoint("RIGHT", f._btnTopFollows, "LEFT", -8, 0)
    else
        f._btnTopAux:Show()
        if tab == "follows" then
            f._btnTopAux:SetLabel(raid and (isParty and "返回虚拟小队" or "返回团本活动") or "返回首页")
            f._btnTopFollows:Hide()
            f._title:ClearAllPoints()
            f._title:SetPoint("LEFT", f._titleBar, "LEFT", 12, 0)
            f._title:SetPoint("RIGHT", f._btnTopAux, "LEFT", -8, 0)
        else
            if tab == "advanced" then
                f._btnTopAux:SetLabel(raid and "返回活动" or "返回首页")
            elseif raid then
                f._btnTopAux:SetLabel("收起看悬浮框")
            else
                f._btnTopAux:SetLabel("高级 / 永久码")
            end
            f._btnTopFollows:Show()
            f._btnTopFollows:ClearAllPoints()
            f._btnTopFollows:SetPoint("RIGHT", f._btnTopAux, "LEFT", -5, 0)
            f._title:ClearAllPoints()
            f._title:SetPoint("LEFT", f._titleBar, "LEFT", 12, 0)
            f._title:SetPoint("RIGHT", f._btnTopFollows, "LEFT", -8, 0)
        end
    end

    f._pageRaid:SetShown(tab == "raid")
    f._pageLaunch:SetShown(tab == "launch" and isLeader and not isParty)
    f._pageFollows:SetShown(tab == "follows")
    f._pageAdv:SetShown(tab == "advanced")

    if tab == "follows" then
        local total, online = QR.Follows:GetCounts()
        f._title:SetText(string.format("|cFF52D1FFQuickRaid · 关注列表|r (%d 在线 / %d 人 · 跨大小号实时感知)", online, total))
        QR.UI.FollowsPanel:Refresh()
        return
    end

    if tab == "advanced" then
        f._title:SetText(isLeader and "|cFFFFD100QuickRaid [团长]|r · 团队永久码与排班导入" or "|cFFFFD100QuickRaid|r · 身份、永久团队与导入")
        self:SelectAdvancedSub(self.advancedSub)
        return
    end

    if tab == "launch" and isLeader and not isParty then
        f._title:SetText(string.format("|cFFFFD100QuickRaid [团长]|r · %s (%d人) · 一键开组", raid.title, raid.size))
        QR.Bridge:BuildQueue()
        QR.UI.Launch:Refresh()
        return
    end

    -- Tab == "raid": Empty Home vs 5-Man Virtual Party vs 10-40 Man Active Raid
    if not raid then
        f._homeView:Show()
        f._partyView:Hide()
        f._activeView:Hide()
        f._title:SetText(string.format("|cFFFFD100QuickRaid [%s]|r · 魔兽世界虚拟组队", QR.Compat.GetClientLabel()))
        return
    end

    if isParty then
        f._homeView:Hide()
        f._partyView:Show()
        f._activeView:Hide()
        local total = QR.State:GetMemberCount()
        f._title:SetText(string.format("|cFF52D1FFQuickRaid [虚拟小队]|r · %s (%d/5)", raid.title, total))
        self:RefreshPartyView()
        return
    end

    f._homeView:Hide()
    f._partyView:Hide()
    f._activeView:Show()

    local maxG = QR.State:GetMaxGroups()
    local total, online, altOnline, busy, offline, noaddon = QR.State:GetMemberCount()
    local tanks, healers, dps = QR.State:GetRoleCounts()
    local myM = QR.State:GetMyMember()
    local myMKey = myM and myM.key or nil

    f._title:SetText(string.format("|cFFFFD100QuickRaid [%s]|r · %s (%d人 · %s开组)",
        isLeader and "团长" or "团员", raid.title, raid.size, raid.startTime))

    f._rlCodeStrip:SetShown(isLeader)
    f._memConnLbl:SetShown(not isLeader)
    f._rlSide:SetShown(isLeader)
    f._memberSide:SetShown(not isLeader)
    f._dragHint:SetShown(isLeader)

    if isLeader then
        f._metaStats:ClearAllPoints()
        f._metaStats:SetPoint("LEFT", f._metaBar, "LEFT", 10, 0)
        f._metaStats:SetPoint("RIGHT", f._rlCodeStrip, "LEFT", -8, 0)
        f._metaStats:SetText(string.format(
            "|cFFFFD100%d/%d|r  |cFF38D36E大号%d|r  |cFF38B6FF小号%d|r  |cFFF2BE35忙%d|r  |cFF7A8291待%d|r  |  |cFF6EB5FF坦%d|r |cFF5CE085治%d|r |cFFFF7B72输%d|r",
            total, raid.size, online, altOnline, busy, offline + noaddon, tanks, healers, dps))
        local code = QR.State:ExportActivityCode()
        if code and f._inlineCodeBox and f._inlineCodeBox:GetText() ~= code then
            f._inlineCodeBox:SetText(code)
        end
        f._btnAlts:SetLabel(altOnline > 0 and string.format("催%d名小号切大号", altOnline) or "催小号切大号")
        f._cbMapPinsRL:SetChecked(QR.State.db.settings.showWorldMapPins ~= false)
        f._cbSharePosRL:SetChecked(QR.State.db.settings.shareMapPosition ~= false)
    else
        f._metaStats:ClearAllPoints()
        f._metaStats:SetPoint("LEFT", f._metaBar, "LEFT", 10, 0)
        f._metaStats:SetPoint("RIGHT", f._memConnLbl, "LEFT", -8, 0)
        local myRoleLabel = myM and ((QR.ROLES[myM.role] and QR.ROLES[myM.role].label) or "输出") or ""
        local myPosStr = myM and string.format("|cFFFFD100你在 第%d队 (%s)|r", myM.group or 1, myRoleLabel) or "|cFFFFD100虚拟团员|r"
        f._metaStats:SetText(string.format("%s  ·  |cFF38D36E大号%d|r |cFF38B6FF小号%d|r / %d人  ·  团长: %s",
            myPosStr, online + busy, altOnline, total, QR.Compat.DisplayName(raid.leader)))
        if raid.pendingJoin then
            f._memConnLbl:SetText("|cFFF2BE35连接团长中...|r")
        else
            f._memConnLbl:SetText("|cFF38D36E已连接 · /q团聊 · M看地图|r")
        end
        f._cbAutoAcc:SetChecked(QR.State.db.settings.autoAcceptFromLeader)
        f._cbMemShare:SetChecked(QR.State.db.settings.shareMapPosition ~= false)
        f._cbMemMapShow:SetChecked(QR.State.db.settings.showWorldMapPins ~= false)
        f._cbAutoHide:SetChecked(QR.State.db.settings.autoHideInRealRaid)
    end

    local act = QR.State.importedActivity
    local hasMultiRuns = isLeader and act and act.runs and #act.runs > 1
    f._runBar:SetShown(hasMultiRuns)
    if hasMultiRuns then
        for i = 1, 6 do
            local rb = self.runBtns[i]
            local run = act.runs[i]
            if run then
                rb:SetLabel("第" .. i .. "车 (" .. run.size .. "人)")
                rb:SetActiveStyle(i == QR.State.activeRunIndex)
                rb:Show()
            else
                rb:Hide()
            end
        end
    end

    local gridW = isLeader and 642 or 556
    local gridTop = hasMultiRuns and -64 or -40
    f._gridArea:ClearAllPoints()
    f._gridArea:SetPoint("TOPLEFT", 0, gridTop)
    f._gridArea:SetSize(gridW, isLeader and (hasMultiRuns and 404 or 428) or 364)

    local cols = (maxG <= 2) and 2 or (maxG == 5 and 5 or 4)
    local gapX = (cols == 5) and 5 or 6
    local gW = (cols == 2) and math.floor(math.min(220, (gridW - gapX) / 2))
        or math.floor((gridW - (cols - 1) * gapX) / cols)
    local compactSingleLine = (cols == 5) or (not isLeader)
    local slotH = compactSingleLine and 26 or (maxG == 8 and 27 or 29)
    local slotGap = 3
    local gHeadH = 20
    local gH = gHeadH + 5 * (slotH + slotGap) + 4
    local topYOffset = isLeader and 18 or 2

    local matrix = QR.State:GetGroupMatrix()

    for g = 1, 8 do
        local gBox = self.groups[g]
        if g <= maxG then
            local colIdx = (g - 1) % cols
            local rowIdx = math.floor((g - 1) / cols)
            gBox:SetSize(gW, gH)
            gBox:ClearAllPoints()
            gBox:SetPoint("TOPLEFT", f._gridArea, "TOPLEFT", colIdx * (gW + gapX), -(topYOffset + rowIdx * (gH + 8)))
            gBox:Show()

            local cnt = 0
            local hasMe = false
            for s = 1, 5 do
                local slot = gBox._slots[s]
                slot:SetSize(gW - 8, slotH)
                slot:ClearAllPoints()
                slot:SetPoint("TOPLEFT", 4, -(gHeadH + (s - 1) * (slotH + slotGap)))

                local m = matrix[g] and matrix[g][s] or nil
                slot._member = m
                if m then
                    cnt = cnt + 1
                    local cc = QR.Compat.GetClassColor(m.classFile)
                    local roleInfo = QR.ROLES[m.role] or QR.ROLES.DPS
                    local isMe = myMKey and QR.Compat.SamePlayer(m.key, myMKey)
                    local isRL = QR.Compat.SamePlayer(m.key, raid.leader)
                    if isMe then hasMe = true end

                    slot._classBar:SetColorTexture(cc.r, cc.g, cc.b, 1.0)
                    slot._roleTxt:SetText("|c" .. roleInfo.hex .. roleInfo.short .. "|r")

                    local disp = QR.Compat.DisplayName(m.name)
                    local nameStr = (isRL and "|cFFFFD100*|r" or "") .. disp
                    if not compactSingleLine and m.alias and m.alias ~= "" and m.alias ~= disp then
                        nameStr = nameStr .. "|cFFAEB6C8(" .. m.alias .. ")|r"
                    end
                    slot._nameTxt:SetText(nameStr)
                    slot._nameTxt:SetTextColor(cc.r, cc.g, cc.b, (m.status == "offline" or m.status == "waiting") and 0.55 or 1.0)

                    local sc = QR.Theme.GetStatusColor(m.status)
                    slot._dot:SetColorTexture(sc[1], sc[2], sc[3], 1.0)
                    slot._dot:Show()

                    local badgeText = ""
                    if m.dead then
                        badgeText = "|cFFFF4444亡|r"
                    elseif m.status == "alt_online" then
                        badgeText = m.unverifiedAlt and "|cFFF08A38核实|r" or (compactSingleLine and "|cFF38B6FF小|r" or "|cFF38B6FF小号|r")
                    elseif m.readyState == "ready" then
                        badgeText = compactSingleLine and "|cFF38D36E就|r" or "|cFF38D36E就绪|r"
                    elseif m.status == "noaddon" then
                        badgeText = compactSingleLine and "|cFFA8B3C6无|r" or "|cFFA8B3C6占位|r"
                    elseif m.inInstance then
                        badgeText = compactSingleLine and "|cFFF2BE35本|r" or "|cFFF2BE35副本|r"
                    elseif m.inParty then
                        badgeText = compactSingleLine and "|cFF58A6FF队|r" or "|cFF58A6FF小队|r"
                    end
                    slot._badge:SetText(badgeText)

                    slot._roleTxt:ClearAllPoints()
                    slot._nameTxt:ClearAllPoints()
                    slot._dot:ClearAllPoints()
                    slot._badge:ClearAllPoints()
                    if compactSingleLine then
                        slot._roleTxt:SetPoint("LEFT", slot, "LEFT", 6, 0)
                        slot._dot:SetPoint("RIGHT", slot, "RIGHT", -5, 0)
                        slot._badge:SetPoint("RIGHT", slot._dot, "LEFT", -3, 0)
                        slot._nameTxt:SetPoint("LEFT", slot._roleTxt, "RIGHT", 2, 0)
                        if badgeText ~= "" then
                            slot._nameTxt:SetPoint("RIGHT", slot._badge, "LEFT", -3, 0)
                        else
                            slot._nameTxt:SetPoint("RIGHT", slot._dot, "LEFT", -4, 0)
                        end
                        slot._zoneTxt:Hide()
                    else
                        slot._roleTxt:SetPoint("TOPLEFT", slot, "TOPLEFT", 6, -3)
                        slot._dot:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -5, -5)
                        slot._nameTxt:SetPoint("LEFT", slot._roleTxt, "RIGHT", 2, 0)
                        slot._nameTxt:SetPoint("RIGHT", slot._dot, "LEFT", -4, 0)

                        slot._badge:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -4, 2)
                        local subLine = m.zone or ""
                        if m.status == "alt_online" and m.activeChar then
                            subLine = "|cFF5ED0FF小号:" .. QR.Compat.DisplayName(m.activeChar) .. "|r"
                        end
                        slot._zoneTxt:SetText(subLine)
                        slot._zoneTxt:ClearAllPoints()
                        slot._zoneTxt:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 7, 2)
                        if badgeText ~= "" then
                            slot._zoneTxt:SetPoint("RIGHT", slot._badge, "LEFT", -5, 0)
                        else
                            slot._zoneTxt:SetPoint("RIGHT", slot, "RIGHT", -6, 0)
                        end
                        slot._zoneTxt:Show()
                    end

                    if m.dead then
                        slot:SetBackdropColor(0.28, 0.08, 0.08, 0.96)
                        slot:SetBackdropBorderColor(0.98, 0.20, 0.20, 1.0)
                    elseif isMe then
                        slot:SetBackdropColor(0.24, 0.20, 0.10, 0.96)
                        slot:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
                    elseif m.status == "alt_online" then
                        slot:SetBackdropColor(0.08, 0.14, 0.21, 0.95)
                        slot:SetBackdropBorderColor(0.22, 0.72, 1.0, 0.95)
                    else
                        slot:SetBackdropColor(0.11, 0.13, 0.18, (m.status == "offline" or m.status == "waiting") and 0.65 or 0.94)
                        slot:SetBackdropBorderColor(0.18, 0.21, 0.28, 0.9)
                    end
                else
                    slot._classBar:SetColorTexture(0.16, 0.18, 0.24, 0.35)
                    slot._roleTxt:SetText("")
                    slot._nameTxt:ClearAllPoints()
                    slot._nameTxt:SetPoint("LEFT", slot, "LEFT", 8, 0)
                    slot._nameTxt:SetPoint("RIGHT", slot, "RIGHT", -6, 0)
                    slot._nameTxt:SetText(isLeader and "|cFF4A5264+ 拖入或点击|r" or "|cFF3A4050空位|r")
                    slot._nameTxt:SetTextColor(0.35, 0.40, 0.48, 1.0)
                    slot._zoneTxt:SetText("")
                    slot._zoneTxt:Hide()
                    slot._dot:Hide()
                    slot._badge:SetText("")
                    slot:SetBackdropColor(0.07, 0.09, 0.12, 0.72)
                    slot:SetBackdropBorderColor(0.14, 0.16, 0.22, 0.65)
                end
            end

            gBox._head:SetText(hasMe and ("|cFFFFD100第" .. g .. "队 ★|r") or ("|cFFF3D27A第" .. g .. "队|r"))
            gBox._count:SetText(cnt .. "/5")
            gBox:SetBackdropBorderColor(hasMe and 0.92 or 0.22, hasMe and 0.76 or 0.26, hasMe and 0.25 or 0.34, 1.0)
        else
            gBox:Hide()
        end
    end

    if isLeader then self:RefreshPending() end
end
