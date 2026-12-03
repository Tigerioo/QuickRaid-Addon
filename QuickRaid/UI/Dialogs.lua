local _, QR = ...

QR.UI.Dialogs = {
    inviteDialog = nil,
    rcDialog = nil,
    callDialog = nil,
    switchMainDialog = nil,
    copyDialog = nil,
    banner = nil,
    promptDialog = nil,
}

local function makeDialogShell(name, w, h, titleText, urgent)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    QR.Theme.ApplyPanelStyle(f, false)
    if urgent then f:SetBackdropBorderColor(0.95, 0.56, 0.22, 1.0) end
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local head = CreateFrame("Frame", nil, f, "BackdropTemplate")
    head:SetPoint("TOPLEFT", 5, -5)
    head:SetPoint("TOPRIGHT", -5, -5)
    head:SetHeight(30)
    QR.Theme.ApplyCardStyle(head, urgent and { 0.36, 0.11, 0.08, 0.98 } or QR.Theme.COLORS.headerBg, QR.Theme.COLORS.goldBorder)

    local ht = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ht:SetPoint("CENTER", 0, 0)
    ht:SetText("|cFFFFD100" .. titleText .. "|r")
    f._title = ht

    f:Hide()
    return f
end

function QR.UI.Dialogs:Init()
    self:BuildInviteDialog()
    self:BuildReadyCheckDialog()
    self:BuildCallDialog()
    self:BuildSwitchMainDialog()
    self:BuildCopyCodeDialog()
    self:BuildBanner()
    self:BuildPromptDialog()

    QR.Events:On("INVITE_RECEIVED", function(inv) self:ShowInvite(inv) end)
    QR.Events:On("READYCHECK_RECEIVED", function(rc) self:ShowReadyCheck(rc) end)
    QR.Events:On("CALL_RECEIVED", function(info) self:ShowCall(info) end)
    QR.Events:On("SWITCH_MAIN_RECEIVED", function(info) self:ShowSwitchMain(info) end)
    QR.Events:On("ANNOUNCE_RECEIVED", function(sender, text) self:ShowBanner(sender, text) end)
end

-- Strict modal mutex: never stack two QuickRaid modal dialogs simultaneously!
function QR.UI.Dialogs:HideAllModals(exceptFrame)
    local modals = {
        self.inviteDialog,
        self.rcDialog,
        self.callDialog,
        self.switchMainDialog,
        self.copyDialog,
        self.promptDialog,
    }
    for i = 1, #modals do
        local dlg = modals[i]
        if dlg and dlg ~= exceptFrame and dlg:IsShown() then
            dlg:Hide()
        end
    end
end

-- ==================== 1. INCOMING VIRTUAL INVITE (5-MAN PARTY OR RAID) ====================
function QR.UI.Dialogs:BuildInviteDialog()
    local f = makeDialogShell("QuickRaidInviteDialog", 392, 286, "收到虚拟组队邀请", false)

    local mainTxt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mainTxt:SetPoint("TOP", 0, -46)
    mainTxt:SetWidth(352)
    f._mainTxt = mainTxt

    local infoCard = CreateFrame("Frame", nil, f, "BackdropTemplate")
    infoCard:SetPoint("TOP", mainTxt, "BOTTOM", 0, -10)
    infoCard:SetSize(356, 86)
    QR.Theme.ApplyCardStyle(infoCard, { 0.05, 0.07, 0.10, 0.95 }, QR.Theme.COLORS.dimBorder)

    local infoTxt = infoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    infoTxt:SetPoint("TOPLEFT", 10, -8)
    infoTxt:SetPoint("BOTTOMRIGHT", -10, 8)
    infoTxt:SetJustifyH("LEFT")
    infoTxt:SetJustifyV("TOP")
    f._infoTxt = infoTxt

    local tip = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tip:SetPoint("TOP", infoCard, "BOTTOM", 0, -8)
    tip:SetWidth(352)
    tip:SetText("|cFF38D36E提示：确认后不进真实队伍，可安心继续做任务或玩小号！|r")
    f._tip = tip

    local cbAuto = QR.Theme.CreateCheckbox(f, "开组时自动接受对方的真实队伍/团队邀请", true, function(val)
        QR.State.db.settings.autoAcceptFromLeader = val
    end)
    cbAuto:SetPoint("TOPLEFT", 18, -200)
    f._cbAuto = cbAuto

    local btnAccept = QR.Theme.CreateButton(f, 170, 30, "接受虚拟邀请", "primary")
    btnAccept:SetPoint("BOTTOMLEFT", 18, 28)
    btnAccept:SetScript("OnClick", function()
        f:Hide()
        QR.State:RespondToIncomingInvite(true, false)
    end)
    f._btnAccept = btnAccept

    local btnDecline = QR.Theme.CreateButton(f, 170, 30, "拒绝", "secondary")
    btnDecline:SetPoint("BOTTOMRIGHT", -18, 28)
    btnDecline:SetScript("OnClick", function()
        f:Hide()
        QR.State:RespondToIncomingInvite(false, false)
    end)

    local btnBlock = CreateFrame("Button", nil, f)
    btnBlock:SetSize(130, 18)
    btnBlock:SetPoint("BOTTOMRIGHT", -18, 6)
    local bt = btnBlock:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    bt:SetPoint("RIGHT", 0, 0)
    bt:SetText("拒绝并屏蔽此人")
    btnBlock:SetScript("OnClick", function()
        f:Hide()
        QR.State:RespondToIncomingInvite(false, true)
    end)

    self.inviteDialog = f
end

function QR.UI.Dialogs:ShowInvite(inv)
    local f = self.inviteDialog
    if not f or not inv then return end
    local isParty = (inv.size == 5)
    local senderDisp = QR.Compat.ColorizeName(QR.Compat.DisplayName(inv.leader), inv.leaderClass)
    local mutualTag = inv.isMutualFollow and " |cFF38D36E[互关好友]|r" or ""

    if isParty then
        f._title:SetText("|cFF52D1FF收到虚拟小队邀请|r")
        f._mainTxt:SetText(string.format("%s%s 邀请你加入 5 人虚拟小队", senderDisp, mutualTag))
        f._infoTxt:SetText(string.format(
            "小队名称：|cFF52D1FF%s (5人虚拟小队)|r\n当前在线：%d/%d 人\n|cFF8AC6E8支持 /q 专属队聊、大地图实时定位与等级/血条追踪，随时可升级为团本！|r",
            inv.title or "虚拟小队", inv.onlineCount or 1, inv.memberCount or 1))
        f._tip:SetText("|cFF38D36E提示：不进真小队不卡任务经验，想打本时一键拉真 5 人队！|r")
        f._btnAccept:SetLabel("加入虚拟小队")
    else
        local teamLine = (inv.teamName and inv.teamName ~= "") and ("所属团队：|cFF38B6FF" .. inv.teamName .. "|r\n") or ""
        local schedLine = ""
        if inv.scheduledChar and inv.scheduledChar ~= "" and not QR.Compat.SamePlayer(inv.scheduledChar, QR.Compat.GetPlayerFullName()) then
            schedLine = "\n排班角色：|cFF38B6FF" .. QR.Compat.DisplayName(inv.scheduledChar) .. "（你正用小号接收）|r"
        end
        f._title:SetText("|cFFFFD100收到虚拟活动邀请|r")
        f._mainTxt:SetText(string.format("团长 %s%s 邀请你加入虚拟活动", senderDisp, mutualTag))
        f._infoTxt:SetText(string.format(
            "%s目标团本：|cFFFFD100%s (%d人)|r\n预定开组：|cFFFFFFFF%s|r   在线：%d/%d   预分：|cFF38D36E第 %d 队|r%s",
            teamLine, inv.title, inv.size, inv.startTime, inv.onlineCount, inv.memberCount, inv.subgroup or 1, schedLine))
        f._tip:SetText("|cFF38D36E提示：确认后不进真实团队，可安心继续做任务或玩小号！|r")
        f._btnAccept:SetLabel("接受虚拟邀请")
    end
    f._cbAuto:SetChecked(QR.State.db.settings.autoAcceptFromLeader)
    self:HideAllModals(f)
    f:Show()
end

-- ==================== 2. VIRTUAL READY CHECK ====================
function QR.UI.Dialogs:BuildReadyCheckDialog()
    local f = makeDialogShell("QuickRaidReadyCheckDialog", 360, 210, "虚拟就位确认 · 开组前点名", false)

    local txt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    txt:SetPoint("TOP", 0, -48)
    txt:SetWidth(320)
    f._txt = txt

    local note = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    note:SetPoint("TOP", txt, "BOTTOM", 0, -10)
    note:SetWidth(320)
    f._note = note

    local barBg = CreateFrame("Frame", nil, f, "BackdropTemplate")
    barBg:SetPoint("TOP", note, "BOTTOM", 0, -14)
    barBg:SetSize(320, 12)
    QR.Theme.ApplyCardStyle(barBg, { 0.05, 0.06, 0.09, 1 }, { 0.30, 0.33, 0.42, 1 })

    local barFill = barBg:CreateTexture(nil, "ARTWORK")
    barFill:SetPoint("TOPLEFT", 1, -1)
    barFill:SetPoint("BOTTOMLEFT", 1, 1)
    barFill:SetWidth(318)
    barFill:SetColorTexture(0.92, 0.74, 0.16, 1.0)
    f._barFill = barFill

    local btnReady = QR.Theme.CreateButton(f, 154, 30, "我已就绪", "gold")
    btnReady:SetPoint("BOTTOMLEFT", 18, 18)
    btnReady:SetScript("OnClick", function()
        f:SetScript("OnUpdate", nil); f:Hide()
        QR.State:RespondReadyCheck("ready")
        QR.Compat.Print("已向团长回报：我已就绪。")
    end)

    local btnLate = QR.Theme.CreateButton(f, 154, 30, "晚 5 分钟到位", "secondary")
    btnLate:SetPoint("BOTTOMRIGHT", -18, 18)
    btnLate:SetScript("OnClick", function()
        f:SetScript("OnUpdate", nil); f:Hide()
        QR.State:RespondReadyCheck("late")
        QR.Compat.Print("已通知团长：预计晚 5 分钟到位。")
    end)

    self.rcDialog = f
end

function QR.UI.Dialogs:ShowReadyCheck(rc)
    local f = self.rcDialog
    if not f or not rc then return end
    f._txt:SetText(string.format("团长 |cFFFFD100[%s]|r 发起了开组前点名确认", QR.Compat.DisplayName(rc.leader)))
    f._note:SetText("留言：" .. (rc.note or ""))
    local duration = rc.duration or 30
    local start = QR.Compat.Now()
    f._barFill:SetWidth(318)
    self:HideAllModals(f)
    f:Show()
    f:SetScript("OnUpdate", function(selfFrame)
        local remain = math.max(0, duration - (QR.Compat.Now() - start))
        selfFrame._barFill:SetWidth(math.max(2, math.floor(318 * (remain / duration))))
        if remain <= 0 then selfFrame:SetScript("OnUpdate", nil); selfFrame:Hide() end
    end)
end

-- ==================== 3. CALL TO ARMS (FOR ONLINE MAIN) ====================
function QR.UI.Dialogs:BuildCallDialog()
    local f = makeDialogShell("QuickRaidCallDialog", 400, 265, "集合号已吹响 · 准备真进组！", true)

    local mainTxt = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mainTxt:SetPoint("TOP", 0, -46)
    mainTxt:SetWidth(360)
    f._mainTxt = mainTxt

    local warnBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
    warnBox:SetPoint("TOP", mainTxt, "BOTTOM", 0, -10)
    warnBox:SetSize(364, 54)
    QR.Theme.ApplyCardStyle(warnBox, { 0.28, 0.14, 0.05, 0.95 }, { 0.94, 0.54, 0.22, 1.0 })
    local warnTxt = warnBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    warnTxt:SetPoint("TOPLEFT", 10, -8)
    warnTxt:SetPoint("BOTTOMRIGHT", -10, 8)
    warnTxt:SetJustifyH("LEFT")
    warnTxt:SetText("|cFFFFC386检测到你正处于普通任务小队中！若不退队，团长发真邀请时会提示「对方已有队伍」。|r")
    f._warnBox = warnBox

    local okTxt = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    okTxt:SetPoint("TOP", mainTxt, "BOTTOM", 0, -24)
    okTxt:SetWidth(360)
    okTxt:SetText("|cFF38D36E你当前空身待命，团长即将发来真实团队邀请！|r")
    f._okTxt = okTxt

    local cbAuto = QR.Theme.CreateCheckbox(f, "自动接受团长的真实团队邀请（秒进不耽误）", true, function(val)
        QR.State.db.settings.autoAcceptFromLeader = val
    end)
    cbAuto:SetPoint("TOPLEFT", 18, -158)
    f._cbAuto = cbAuto

    local btnMain = QR.Theme.CreateButton(f, 364, 34, "我已准备好，等待秒进团队", "primary")
    btnMain:SetPoint("BOTTOM", 0, 48)
    btnMain:SetScript("OnClick", function()
        local raid = QR.State.raid
        if QR.Compat.IsInRealPartyOnly() then
            QR.Compat.LeaveParty()
            QR.Compat.Print("已退出当前任务小队，正等待团长拉入真实团队！")
        end
        if raid and not QR.State:IsLeader() then
            QR.Comm:SendWhisper(raid.leader, "CALL_ACK", { raid.id, "ready" }, "HIGH")
        end
        f:Hide()
    end)
    f._btnMain = btnMain

    local btnDelay = QR.Theme.CreateButton(f, 364, 26, "先交手上任务，1 分钟后再邀我", "secondary")
    btnDelay:SetPoint("BOTTOM", 0, 14)
    btnDelay:SetScript("OnClick", function()
        local raid = QR.State.raid
        if raid and not QR.State:IsLeader() then
            QR.Comm:SendWhisper(raid.leader, "CALL_ACK", { raid.id, "delay1m" }, "HIGH")
        end
        QR.Compat.Print("已通知团长：交完任务 1 分钟后补邀。")
        f:Hide()
    end)

    self.callDialog = f
end

function QR.UI.Dialogs:ShowCall(info)
    local f = self.callDialog
    if not f or not info then return end
    f._mainTxt:SetText(string.format("|cFFFFD100[%s (%d人)]|r 即将开始批量邀请进真实团队（你的位置：第 %d 队）",
        info.raidTitle or "虚拟活动", info.raidSize or 25, info.myGroup or 1))
    f._cbAuto:SetChecked(QR.State.db.settings.autoAcceptFromLeader)
    if info.inParty then
        f._warnBox:Show(); f._okTxt:Hide()
        f._btnMain:SetLabel("退出当前任务小队并准备秒进团队")
    else
        f._warnBox:Hide(); f._okTxt:Show()
        f._btnMain:SetLabel("我已待命，准备接收真实团队邀请")
    end
    self:HideAllModals(f)
    f:Show()
end

-- ==================== 4. SWITCH TO MAIN ALERT (SHOWN DIRECTLY ON ONLINE ALT!) ====================
function QR.UI.Dialogs:BuildSwitchMainDialog()
    local f = makeDialogShell("QuickRaidSwitchMainDialog", 410, 225, "[催切大号] 活动即将开组！", true)

    local mainTxt = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    mainTxt:SetPoint("TOP", 0, -48)
    mainTxt:SetWidth(370)
    f._mainTxt = mainTxt

    local detailCard = CreateFrame("Frame", nil, f, "BackdropTemplate")
    detailCard:SetPoint("TOP", mainTxt, "BOTTOM", 0, -12)
    detailCard:SetSize(372, 66)
    QR.Theme.ApplyCardStyle(detailCard, { 0.06, 0.10, 0.16, 0.96 }, { 0.22, 0.72, 1.0, 0.95 })

    local detailTxt = detailCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailTxt:SetPoint("TOPLEFT", 10, -10)
    detailTxt:SetPoint("BOTTOMRIGHT", -10, 10)
    detailTxt:SetJustifyH("LEFT")
    f._detailTxt = detailTxt

    local btnAck = QR.Theme.CreateButton(f, 226, 32, "收到！我马上小退切大号", "primary")
    btnAck:SetPoint("BOTTOMLEFT", 18, 18)
    btnAck:SetScript("OnClick", function()
        local raid = QR.State.raid
        if raid and not QR.State:IsLeader() then
            QR.Comm:SendWhisper(raid.leader, "CALL_ACK", { raid.id, "switching_main" }, "HIGH")
        end
        QR.Compat.Print("已回复团长：正在切回排班大号，大号一落地会自动向团长报到并接组！")
        f:Hide()
    end)

    local btnLater = QR.Theme.CreateButton(f, 138, 32, "晚 1 分钟再切", "secondary")
    btnLater:SetPoint("BOTTOMRIGHT", -18, 18)
    btnLater:SetScript("OnClick", function()
        local raid = QR.State.raid
        if raid and not QR.State:IsLeader() then
            QR.Comm:SendWhisper(raid.leader, "CALL_ACK", { raid.id, "delay1m" }, "HIGH")
        end
        f:Hide()
    end)

    self.switchMainDialog = f
end

function QR.UI.Dialogs:ShowSwitchMain(info)
    local f = self.switchMainDialog
    if not f or not info then return end
    local targetMain = QR.Compat.DisplayName(info.scheduledChar or "")
    f._mainTxt:SetText(string.format("|cFFFFD100请尽快切回大号：[%s]|r", targetMain ~= "" and targetMain or "你的排班角色"))
    f._detailTxt:SetText(string.format(
        "活动：|cFFFFD100%s|r   团长：%s\n留言：%s\n|cFF38D36E提示：切回大号上线瞬间插件将自动报到并秒接团队邀请！|r",
        info.raidTitle or "虚拟活动", QR.Compat.DisplayName(info.leader or "团长"), info.note or ""))
    self:HideAllModals(f)
    f:Show()
end

-- ==================== 5. COPY CODE MODAL (QRA1 / QRT1 / QRF1 / QRVP2) ====================
function QR.UI.Dialogs:BuildCopyCodeDialog()
    local f = makeDialogShell("QuickRaidCopyCodeDialog", 460, 210, "复制代码", false)

    local desc = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", 16, -42)
    desc:SetWidth(428)
    desc:SetJustifyH("LEFT")
    f._desc = desc

    local bg = CreateFrame("Frame", nil, f, "BackdropTemplate")
    bg:SetPoint("TOPLEFT", 16, -74)
    bg:SetSize(428, 76)
    QR.Theme.ApplyCardStyle(bg, { 0.04, 0.05, 0.08, 0.98 }, QR.Theme.COLORS.goldBorder)

    local eb = CreateFrame("EditBox", nil, bg)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject("ChatFontNormal")
    eb:SetPoint("TOPLEFT", 8, -8)
    eb:SetPoint("BOTTOMRIGHT", -8, 8)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    f._editBox = eb

    local btnSel = QR.Theme.CreateButton(f, 150, 28, "全选文本 (Ctrl+C复制)", "gold")
    btnSel:SetPoint("BOTTOMLEFT", 16, 16)
    btnSel:SetScript("OnClick", function()
        eb:SetFocus()
        eb:HighlightText()
    end)

    local btnClose = QR.Theme.CreateButton(f, 110, 28, "关闭", "secondary")
    btnClose:SetPoint("BOTTOMRIGHT", -16, 16)
    btnClose:SetScript("OnClick", function() f:Hide() end)

    self.copyDialog = f
end

function QR.UI.Dialogs:ShowCopyCode(titleText, descText, codeText)
    local f = self.copyDialog
    if not f then return end
    f._title:SetText("|cFFFFD100" .. (titleText or "复制代码") .. "|r")
    f._desc:SetText(descText or "")
    f._editBox:SetText(codeText or "")
    self:HideAllModals(f)
    f:Show()
    f._editBox:SetFocus()
    f._editBox:HighlightText()
end

-- ==================== 6. RAID WARNING BANNER & TEXT PROMPT ====================
function QR.UI.Dialogs:BuildBanner()
    local b = CreateFrame("Frame", "QuickRaidBanner", UIParent, "BackdropTemplate")
    b:SetSize(560, 48)
    b:SetPoint("TOP", UIParent, "TOP", 0, -140)
    b:SetFrameStrata("HIGH")
    QR.Theme.ApplyCardStyle(b, { 0.28, 0.08, 0.06, 0.94 }, QR.Theme.COLORS.goldBright)

    local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("CENTER", 0, 0)
    t:SetWidth(530)
    b._text = t
    b:Hide()
    self.banner = b
end

function QR.UI.Dialogs:ShowBanner(sender, text)
    local b = self.banner
    if not b then return end
    b._text:SetText(string.format("|cFFFFD100[QuickRaid 公告 · %s]|r %s", tostring(sender or "团长"), tostring(text or "")))
    b:Show()
    local shownAt = QR.Compat.Now()
    b:SetScript("OnUpdate", function(selfFrame)
        if (QR.Compat.Now() - shownAt) >= 7.0 then
            selfFrame:SetScript("OnUpdate", nil); selfFrame:Hide()
        end
    end)
end

function QR.UI.Dialogs:BuildPromptDialog()
    local f = makeDialogShell("QuickRaidPromptDialog", 380, 156, "输入内容", false)
    local desc = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", 18, -44)
    desc:SetWidth(344)
    desc:SetJustifyH("LEFT")
    f._desc = desc

    local input = QR.Theme.CreateInput(f, 344, 26, "")
    input:SetPoint("TOPLEFT", 18, -74)
    f._input = input

    local btnOk = QR.Theme.CreateButton(f, 166, 28, "确认发送", "primary")
    btnOk:SetPoint("BOTTOMLEFT", 18, 16)
    btnOk:SetScript("OnClick", function()
        local cb, val = f._onConfirm, input:GetText()
        f:Hide()
        if cb then cb(val) end
    end)

    local btnCancel = QR.Theme.CreateButton(f, 166, 28, "取消", "secondary")
    btnCancel:SetPoint("BOTTOMRIGHT", -18, 16)
    btnCancel:SetScript("OnClick", function() f:Hide() end)

    input:SetScript("OnEnterPressed", function() btnOk:Click() end)
    self.promptDialog = f
end

function QR.UI.Dialogs:ShowPrompt(title, descText, defaultText, onConfirm)
    local f = self.promptDialog
    if not f then return end
    f._title:SetText("|cFFFFD100" .. (title or "输入") .. "|r")
    f._desc:SetText(descText or "")
    f._input:SetText(defaultText or "")
    f._onConfirm = onConfirm
    self:HideAllModals(f)
    f:Show()
    f._input:SetFocus()
end
