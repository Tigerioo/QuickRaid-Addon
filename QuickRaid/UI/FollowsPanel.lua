local _, QR = ...

-- Embedded "关注 (Follows)" Directory Panel inside ManagerFrame._pageFollows
-- Cross-alt online awareness, 1-click invite into virtual party/raid, QRF1 contact card exchange.
QR.UI.FollowsPanel = {
    container = nil,
    rows = {},
}

function QR.UI.FollowsPanel:BuildEmbedded(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints(parent)
    self.container = root

    -- ==================== LEFT COLUMN: FOLLOWS LIST ====================
    local listCol = CreateFrame("Frame", nil, root, "BackdropTemplate")
    listCol:SetPoint("TOPLEFT", 0, 0)
    listCol:SetPoint("BOTTOMLEFT", 0, 0)
    listCol:SetWidth(452)
    QR.Theme.ApplyCardStyle(listCol, QR.Theme.COLORS.cardBg, { 0.24, 0.56, 0.78, 0.95 })
    root._listCol = listCol

    local hdrTxt = listCol:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTxt:SetPoint("TOPLEFT", 12, -11)
    hdrTxt:SetText("|cFF52D1FF我的关注列表|r")
    root._hdrTxt = hdrTxt

    local btnProbe = QR.Theme.CreateButton(listCol, 90, 22, "刷新在线", "cyan")
    btnProbe:SetPoint("TOPRIGHT", -10, -8)
    btnProbe:SetScript("OnClick", function()
        local n = QR.Follows:ProbeAllFollows(true)
        QR.Compat.Print(string.format("已静默探测 %d 个已关注角色（含小号）的在线状态。", n))
    end)

    -- Inbound Follower Banner ("XXX 关注了你" -> 1-click follow back!)
    local inboundBar = CreateFrame("Frame", nil, listCol, "BackdropTemplate")
    inboundBar:SetPoint("TOPLEFT", 10, -36)
    inboundBar:SetSize(432, 32)
    QR.Theme.ApplyCardStyle(inboundBar, { 0.08, 0.16, 0.24, 0.96 }, { 0.28, 0.78, 1.0, 1.0 })
    inboundBar:Hide()
    root._inboundBar = inboundBar

    local inbTxt = inboundBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    inbTxt:SetPoint("LEFT", 8, 0)
    inbTxt:SetPoint("RIGHT", -130, 0)
    inbTxt:SetJustifyH("LEFT")
    inbTxt:SetWordWrap(false)
    inboundBar._txt = inbTxt

    local btnFollowBack = QR.Theme.CreateButton(inboundBar, 72, 22, "一键回关", "gold")
    btnFollowBack:SetPoint("RIGHT", -50, 0)
    btnFollowBack:SetScript("OnClick", function()
        local rec = inboundBar._rec
        if rec then
            QR.Follows:FollowPlayer(rec.key, rec.alias, rec.classFile, rec.chars)
        end
    end)

    local btnIgnoreInb = QR.Theme.CreateButton(inboundBar, 40, 22, "忽略", "secondary")
    btnIgnoreInb:SetPoint("RIGHT", -6, 0)
    btnIgnoreInb:SetScript("OnClick", function()
        if inboundBar._rec and QR.Follows.inboundFollowers then
            QR.Follows.inboundFollowers[inboundBar._rec.key] = nil
            self:Refresh()
        end
    end)

    local emptyLbl = listCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyLbl:SetPoint("TOPLEFT", 14, -48)
    emptyLbl:SetWidth(424)
    emptyLbl:SetJustifyH("LEFT")
    emptyLbl:SetText("还没有关注任何人。\n\n在右侧输入好友角色名、粘贴对方的 QRF1 名片码，或在游戏里右键同阵营玩家头像选择「关注该玩家」，对方登任意大小号上线都会在这里亮灯，点一下即可拉进虚拟小队或团本！")
    root._emptyLbl = emptyLbl

    self.rows = {}
    for i = 1, 7 do
        local row = CreateFrame("Frame", nil, listCol, "BackdropTemplate")
        row:SetSize(432, 46)
        row:SetPoint("TOPLEFT", 10, -(38 + (i - 1) * 50))
        QR.Theme.ApplyCardStyle(row, { 0.08, 0.10, 0.15, 0.94 }, { 0.20, 0.24, 0.32, 0.90 })

        local dot = row:CreateTexture(nil, "OVERLAY")
        dot:SetSize(8, 8)
        dot:SetPoint("TOPLEFT", 8, -10)
        row._dot = dot

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("TOPLEFT", 20, -7)
        nameTxt:SetPoint("RIGHT", -186, 0)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row._nameTxt = nameTxt

        local subTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        subTxt:SetPoint("BOTTOMLEFT", 20, 7)
        subTxt:SetPoint("RIGHT", -186, 0)
        subTxt:SetJustifyH("LEFT")
        subTxt:SetWordWrap(false)
        row._subTxt = subTxt

        local btnInv = QR.Theme.CreateButton(row, 82, 24, "拉进虚拟队", "cyan")
        btnInv:SetPoint("RIGHT", -94, 0)
        btnInv:SetScript("OnClick", function()
            if not row._followKey then return end
            local ok, err = QR.Follows:InviteFollowedToVirtualGroup(row._followKey)
            if ok then
                if QR.UI.Manager then QR.UI.Manager:SelectTab("raid") end
            elseif err then
                QR.Compat.PrintError(tostring(err))
            end
        end)
        row._btnInv = btnInv

        local btnWhisp = QR.Theme.CreateButton(row, 38, 24, "密语", "secondary")
        btnWhisp:SetPoint("RIGHT", -52, 0)
        btnWhisp:SetScript("OnClick", function()
            if row._targetChar then QR.Compat.OpenWhisperInput(row._targetChar) end
        end)
        row._btnWhisp = btnWhisp

        local btnUnf = QR.Theme.CreateButton(row, 42, 24, "取关", "secondary")
        btnUnf:SetPoint("RIGHT", -6, 0)
        btnUnf:SetScript("OnClick", function()
            if row._followKey then QR.Follows:UnfollowPlayer(row._followKey) end
        end)

        row:Hide()
        self.rows[i] = row
    end

    local footTip = listCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footTip:SetPoint("BOTTOMLEFT", 12, 10)
    footTip:SetWidth(428)
    footTip:SetJustifyH("LEFT")
    footTip:SetText("互相关注后会自动交换账号小号列表；未互关为单向关注（保护隐私）。")

    -- ==================== RIGHT COLUMN: ADD, MY CARD & SETTINGS ====================
    local sideCol = CreateFrame("Frame", nil, root, "BackdropTemplate")
    sideCol:SetPoint("TOPLEFT", listCol, "TOPRIGHT", 10, 0)
    sideCol:SetPoint("BOTTOMRIGHT", 0, 0)
    QR.Theme.ApplyCardStyle(sideCol, QR.Theme.COLORS.cardBg, QR.Theme.COLORS.dimBorder)
    root._sideCol = sideCol

    -- Section 1: Add follow by name or QRF1 card
    local addHead = sideCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    addHead:SetPoint("TOPLEFT", 12, -12)
    addHead:SetText("|cFFFFD100一、关注玩家 / 粘贴名片码|r")

    local addIn = QR.Theme.CreateInput(sideCol, 200, 26, "角色名 或 QRF1:名片码...")
    addIn:SetPoint("TOPLEFT", 12, -32)
    root._addIn = addIn

    local btnAdd = QR.Theme.CreateButton(sideCol, 56, 26, "关注", "gold")
    btnAdd:SetPoint("LEFT", addIn, "RIGHT", 6, 0)
    local function doAddFollow()
        local raw = QR.Compat.Trim(addIn:GetText())
        if raw == "" then return end
        local ok, err
        if raw:sub(1, 5) == "QRF1:" then
            ok, err = QR.Follows:FollowByCard(raw)
        else
            ok, err = QR.Follows:FollowPlayer(raw)
        end
        if ok then
            addIn:SetText("")
            addIn:ClearFocus()
        elseif err then
            QR.Compat.PrintError(tostring(err))
        end
    end
    btnAdd:SetScript("OnClick", doAddFollow)
    addIn:SetScript("OnEnterPressed", doAddFollow)

    local btnAddTarget = QR.Theme.CreateButton(sideCol, 262, 26, "关注当前选中目标", "secondary")
    btnAddTarget:SetPoint("TOPLEFT", 12, -64)
    btnAddTarget:SetScript("OnClick", function()
        if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
            if not QR.Compat.IsSameFactionUnit("target") then
                QR.Compat.PrintError("无法关注对立阵营玩家（跨阵营无法互通插件通信）。")
                return
            end
            local tName, tRealm = UnitName("target")
            local _, tCls = UnitClass("target")
            local full = (tRealm and tRealm ~= "") and (tName .. "-" .. tRealm) or tName
            local ok, err = QR.Follows:FollowPlayer(full, nil, tCls)
            if not ok and err then QR.Compat.PrintError(tostring(err)) end
        else
            QR.Compat.PrintError("请先选中一名同阵营玩家作为目标。")
        end
    end)

    -- Section 2: My Follow Card (QRF1)
    local cardHead = sideCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cardHead:SetPoint("TOPLEFT", 12, -106)
    cardHead:SetText("|cFFFFD100二、我的关注名片码 (QRF1)|r")

    local cardTip = sideCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    cardTip:SetPoint("TOPLEFT", 12, -124)
    cardTip:SetWidth(262)
    cardTip:SetJustifyH("LEFT")
    cardTip:SetText("包含你本账号已记录的大小号，发给好友粘贴即可直接互关：")

    local cardIn = QR.Theme.CreateInput(sideCol, 262, 26, "QRF1:...")
    cardIn:SetPoint("TOPLEFT", 12, -156)
    cardIn:SetScript("OnEditFocusGained", function(sb)
        sb:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
        sb:HighlightText()
    end)
    root._cardIn = cardIn

    local btnCopyCard = QR.Theme.CreateButton(sideCol, 262, 28, "全选复制我的关注名片 (Ctrl+C)", "gold")
    btnCopyCard:SetPoint("TOPLEFT", 12, -188)
    btnCopyCard:SetScript("OnClick", function()
        local code = QR.Follows:ExportMyCard()
        cardIn:SetText(code)
        cardIn:SetFocus()
        cardIn:HighlightText()
        QR.Compat.Print("我的关注名片码已全选，按 |cFFFFD100Ctrl+C|r 发给好友即可！")
    end)

    -- Section 3: Mutual-Follow Collaboration Toggles
    local optHead = sideCol:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    optHead:SetPoint("TOPLEFT", 12, -234)
    optHead:SetText("|cFFFFD100三、互关协作选项|r")

    local cbAutoVirtual = QR.Theme.CreateCheckbox(sideCol, "互关好友邀进虚拟队时自动加入", QR.State.db.settings.autoJoinMutualFollow, function(v)
        QR.State.db.settings.autoJoinMutualFollow = v
    end)
    cbAutoVirtual:SetPoint("TOPLEFT", 10, -254)
    root._cbAutoVirtual = cbAutoVirtual

    local cbAutoReal = QR.Theme.CreateCheckbox(sideCol, "互关好友拉真 5 人队时自动接受", QR.State.db.settings.autoAcceptFromMutualFollow, function(v)
        QR.State.db.settings.autoAcceptFromMutualFollow = v
    end)
    cbAutoReal:SetPoint("TOPLEFT", 10, -280)
    root._cbAutoReal = cbAutoReal

    local cbAnnEvents = QR.Theme.CreateCheckbox(sideCol, "/q 播报虚拟队友升级与阵亡求救", QR.State.db.settings.announceGroupEvents ~= false, function(v)
        QR.State.db.settings.announceGroupEvents = v
    end)
    cbAnnEvents:SetPoint("TOPLEFT", 10, -306)
    root._cbAnnEvents = cbAnnEvents

    local optHint = sideCol:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    optHint:SetPoint("BOTTOMLEFT", 12, 12)
    optHint:SetWidth(262)
    optHint:SetJustifyH("LEFT")
    optHint:SetText("默认仅在列表亮灯不打扰，想一起做任务/打本时再点「拉进虚拟队」即可。")

    QR.Events:On("FOLLOWS_CHANGED", function() self:Refresh() end)
    QR.Events:On("IDENTITY_CHANGED", function() self:Refresh() end)
end

function QR.UI.FollowsPanel:Refresh()
    local root = self.container
    if not root or not QR.Follows then return end

    local total, online = QR.Follows:GetCounts()
    root._hdrTxt:SetText(string.format("|cFF52D1FF我的关注列表|r  |cFF38D36E%d 在线|r |cFF8A92A3/ 共 %d 人|r", online, total))

    -- Check first inbound follower waiting for follow-back
    local firstInb = nil
    for _, irec in pairs(QR.Follows.inboundFollowers or {}) do
        firstInb = irec
        break
    end
    local yStart = 38
    if firstInb then
        root._inboundBar._rec = firstInb
        root._inboundBar._txt:SetText(string.format("|cFF52D1FF%s|r 关注了你，回关即可跨大小号互看！",
            firstInb.alias or QR.Compat.DisplayName(firstInb.key)))
        root._inboundBar:Show()
        yStart = 76
    else
        root._inboundBar._rec = nil
        root._inboundBar:Hide()
    end

    local list = QR.Follows:GetSortedList()
    root._emptyLbl:SetShown(#list == 0)
    if #list == 0 then
        root._emptyLbl:ClearAllPoints()
        root._emptyLbl:SetPoint("TOPLEFT", 14, -(yStart + 10))
    end

    local maxVisible = firstInb and 6 or 7
    for i = 1, 7 do
        local row = self.rows[i]
        local rec = (i <= maxVisible) and list[i] or nil
        if rec then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 10, -(yStart + (i - 1) * 50))
            row._followKey = rec.key
            row._targetChar = (rec.online and rec.activeChar) or rec.key

            local cls = rec.online and (rec.activeClass or rec.classFile) or rec.classFile
            local disp = QR.Compat.DisplayName(rec.activeChar or rec.key)
            local mainDisp = QR.Compat.DisplayName(rec.key)
            local nameColored
            if rec.alias and rec.alias ~= "" and rec.alias ~= disp then
                nameColored = QR.Compat.ColorizeName(rec.alias, cls) .. " |cFF9EA6B8(" .. disp .. ")|r"
            else
                nameColored = QR.Compat.ColorizeName(disp, cls)
            end
            if rec.online and rec.activeChar and not QR.Compat.SamePlayer(rec.activeChar, rec.key) then
                nameColored = nameColored .. " |cFF38B6FF[小号]|r"
            end
            local mutTag = rec.mutual and " |cFF38D36E[互关]|r" or " |cFF7A8291[单向]|r"

            row._nameTxt:SetText(nameColored .. mutTag)
            if rec.online then
                row._dot:SetColorTexture(0.22, 0.83, 0.43, 1.0)
                local lvStr = (rec.level and rec.level > 0) and ("Lv." .. rec.level .. " · ") or ""
                row._subTxt:SetText(lvStr .. (rec.zone or "在线"))
                row:SetBackdropColor(0.08, 0.13, 0.19, 0.96)
                row:SetBackdropBorderColor(0.24, 0.56, 0.78, 0.95)
            else
                row._dot:SetColorTexture(0.45, 0.48, 0.54, 1.0)
                local charCnt = #(rec.chars or {})
                row._subTxt:SetText(string.format("离线 · 主角:%s · 已知 %d 个角色", mainDisp, math.max(1, charCnt)))
                row:SetBackdropColor(0.07, 0.09, 0.12, 0.85)
                row:SetBackdropBorderColor(0.18, 0.20, 0.27, 0.85)
            end
            row:Show()
        else
            row._followKey = nil
            row._targetChar = nil
            row:Hide()
        end
    end

    local card = QR.Follows:ExportMyCard()
    if root._cardIn and root._cardIn:GetText() ~= card then
        root._cardIn:SetText(card)
    end
    root._cbAutoVirtual:SetChecked(QR.State.db.settings.autoJoinMutualFollow and true or false)
    root._cbAutoReal:SetChecked(QR.State.db.settings.autoAcceptFromMutualFollow and true or false)
    root._cbAnnEvents:SetChecked(QR.State.db.settings.announceGroupEvents ~= false)
end
