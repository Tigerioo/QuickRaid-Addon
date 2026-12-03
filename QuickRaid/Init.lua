local ADDON_NAME, QR = ...

local eventFrame = CreateFrame("Frame", "QuickRaidEventDriver")

local function runDiagnostics(friendName)
    QR.Compat.Print(string.format("|cFFFFD100=== QuickRaid v%s 环境自检（当前识别：%s）===|r", QR.Version, QR.Compat.GetClientLabel()))
    QR.Compat.Print("版本信息：" .. QR.Compat.GetBuildInfoString())
    QR.Compat.Print(string.format("核心 API：C_ChatInfo=%s | ChatFrameUtil=%s | C_PartyInfo=%s | Menu=%s",
        tostring(C_ChatInfo ~= nil),
        tostring(ChatFrameUtil ~= nil),
        tostring(C_PartyInfo ~= nil),
        tostring(Menu ~= nil and Menu.ModifyMenu ~= nil)))
    local flwTotal, flwOnline = QR.Follows:GetCounts()
    QR.Compat.Print(string.format("身份档案：称呼=%s | 账号角色=%d | 关注=%d(%d在线) | 通信：发%d/收%d/锁丢%d",
        QR.Identity:GetAlias(), #QR.Identity:GetMyCharsList(),
        flwTotal, flwOnline,
        QR.Comm.stats.sent, QR.Comm.stats.received, QR.Comm.stats.droppedLockdown))
    if friendName and friendName ~= "" then
        local norm = QR.Compat.NormalizeName(friendName)
        QR.Comm:SendWhisper(norm, "PING", { tostring(QR.Compat.Now()) }, "HIGH")
        QR.Compat.Print("已向 " .. norm .. " 发送无好友/无公会 WHISPER 通信测试包...")
    else
        QR.Compat.Print("提示：输入 |cFFFFD100/qr diag 好友角色名|r 可实测双方 WHISPER 插件通信延迟。")
    end
end

local function handleSlashCommand(msg)
    local args = {}
    for token in (tostring(msg or "")):gmatch("%S+") do args[#args + 1] = token end
    local cmd = (args[1] or ""):lower()

    if cmd == "" or cmd == "ui" or cmd == "open" then
        QR.UI.Manager:Toggle()
    elseif cmd == "hud" then
        QR.UI.RaidHUD:Toggle()
    elseif cmd == "map" then
        local cur = QR.State.db.settings.showWorldMapPins ~= false
        QR.State.db.settings.showWorldMapPins = not cur
        QR.UI.WorldMapPins:Refresh()
        QR.Compat.Print("世界大地图虚拟队友定位已" .. ((not cur) and "|cFF38D36E开启|r（按 M 查看）" or "|cFF8A92A3关闭|r") .. "。")
    elseif cmd == "follows" or cmd == "follow" or cmd == "flw" then
        if args[2] and args[2] ~= "" then
            local ok, err = QR.Follows:FollowPlayer(args[2])
            if not ok and err then QR.Compat.PrintError(tostring(err)) end
        else
            QR.UI.Manager:Show("follows")
        end
    elseif cmd == "party" or cmd == "p" then
        local title = args[2] or "虚拟小队"
        QR.State:CreateParty(title)
        QR.UI.RaidHUD:ShowOnScreen()
    elseif cmd == "team" then
        QR.UI.Manager:Show("team")
    elseif cmd == "code" then
        local code, err = QR.State:ExportActivityCode()
        if code then
            QR.UI.Dialogs:ShowCopyCode("复制当前活动码 (QRA1)", "发给队友在 /qr 粘贴即可一键加入：", code)
        else
            QR.Compat.PrintError(err or "当前没有作为队长/团长开启的虚拟队伍")
        end
    elseif cmd == "join" then
        local codeStr = args[2]
        local ok, err = QR.State:JoinRaidByCode(codeStr)
        if ok then
            QR.UI.RaidHUD:ShowOnScreen()
        elseif err then
            QR.Compat.PrintError(tostring(err))
        end
    elseif cmd == "import" or cmd == "export" then
        QR.UI.Manager:Show("import")
    elseif cmd == "scan" then
        local n = QR.Scanner:ScanNow()
        QR.Compat.Print(string.format("已手动执行一轮巡检，探测 %d 个待上线角色/小号。", n))
    elseif cmd == "create" then
        local size = tonumber(args[2]) or QR.Compat.GetDefaultRaidSize()
        local title = args[3] or nil
        local startTime = args[4] or (size == 5 and "随时" or "20:00")
        QR.State:CreateRaid(title, size, startTime)
        QR.UI.RaidHUD:ShowOnScreen()
    elseif cmd == "invite" or cmd == "inv" then
        local target = args[2]
        local grp = tonumber(args[3])
        if not QR.State.raid then QR.State:CreateParty("虚拟小队") end
        local ok, err = QR.State:SendVirtualInvite(target, grp)
        if not ok and err then QR.Compat.PrintError(err) end
    elseif cmd == "launch" or cmd == "go" then
        if QR.State:IsPartyMode() then
            QR.State:InviteOnlinePartyToRealGroup()
        else
            QR.UI.Launch:Show()
        end
    elseif cmd == "disband" then
        QR.State:DisbandRaid()
    elseif cmd == "leave" then
        QR.State:LeaveRaid()
    elseif cmd == "demo" then
        local sub = (args[2] or ""):lower()
        local demoTitle = QR.Compat.GetDefaultDemoTitle()
        local demoSize = QR.Compat.GetDefaultDemoSize()
        if sub == "party" or sub == "5" then
            QR.State:LoadDemoParty()
            if QR.UI.Manager.frame then QR.UI.Manager.frame:Hide() end
            QR.UI.RaidHUD:ShowOnScreen()
        elseif sub == "popup" then
            QR.UI.Dialogs:ShowInvite({
                leader = "陌上猛虎", raidId = "DEMO", title = demoTitle, size = demoSize,
                startTime = "20:00", subgroup = 3, memberCount = math.max(8, demoSize - 3), onlineCount = math.max(6, demoSize - 5),
                leaderClass = "ROGUE", teamName = "猛虎固定团", scheduledChar = "铁血老陈",
            })
        elseif sub == "call" then
            QR.UI.Dialogs:ShowCall({
                leader = "陌上猛虎", raidTitle = demoTitle, raidSize = demoSize, inParty = true, myGroup = 3,
            })
        elseif sub == "alt" or sub == "switch" then
            QR.UI.Dialogs:ShowSwitchMain({
                leader = "陌上猛虎", raidTitle = demoTitle, scheduledChar = "铁血老陈",
                note = "20:00 准时开组，请尽快从采药小号切回排班大号！",
            })
        else
            QR.State:LoadDemoRaid(tonumber(sub) or demoSize)
            if QR.UI.Manager.frame then QR.UI.Manager.frame:Hide() end
            QR.UI.RaidHUD:ShowOnScreen()
        end
    elseif cmd == "diag" or cmd == "test" then
        runDiagnostics(args[2])
    else
        local sizeHint = "5|" .. table.concat(QR.Compat.GetClientSizes(), "|")
        QR.Compat.Print(string.format("|cFFFFD100QuickRaid v%s [%s] 命令帮助（支持 /qr · /q）：|r", QR.Version, QR.Compat.GetClientLabel()))
        QR.Compat.Print("  /qr — 打开主界面（粘码入队 / 建 5 人虚拟小队 / 选本开团 / 关注列表）")
        QR.Compat.Print("  /q <消息> — 虚拟队伍/团本聊天（/q pos 一键发坐标）")
        QR.Compat.Print("  /qr party — 一键创建 5 人虚拟小队（随时可升级为团本）")
        QR.Compat.Print("  /qr follows [角色名] — 打开关注列表或快速关注某位玩家")
        QR.Compat.Print("  /qr hud / /qr map — 切换左上角框体 / 世界大地图点位")
        QR.Compat.Print("  /qr demo [" .. sizeHint .. "|popup|call|alt] — 单人演示模式")
        QR.Compat.Print("  /qr diag [好友名] — 当前版本 API 与通信自检")
    end
end

function QR:Bootstrap()
    QR.State:Init()
    QR.Comm:Init()
    QR.Identity:Init()
    QR.Follows:Init()
    QR.Scanner:Init()
    QR.Bridge:Init()

    QR.UI.RaidHUD:Init()
    QR.UI.WorldMapPins:Init()
    QR.UI.Manager:Init()
    QR.UI.Dialogs:Init()
    QR.UI.ContextMenu:Init()
    QR.UI.Minimap:Init()

    SLASH_QUICKRAID1 = "/qr"
    SLASH_QUICKRAID2 = "/quickraid"
    SLASH_QUICKRAID3 = "/trg"
    SlashCmdList["QUICKRAID"] = handleSlashCommand

    -- Unified /q & /qs Virtual Group Chat (works in BOTH 5-man party AND 10-40 man raid!)
    SLASH_QUICKRAIDCHAT1 = "/q"
    SLASH_QUICKRAIDCHAT2 = "/qs"
    SlashCmdList["QUICKRAIDCHAT"] = function(chatMsg)
        local trimmed = QR.Compat.Trim(chatMsg or "")
        if trimmed == "" then
            if QR.State.raid then
                QR.UI.RaidHUD:ShowOnScreen(true)
            else
                QR.UI.Manager:Show("raid")
            end
        else
            QR.State:SendGroupChat(trimmed)
        end
    end

    if QR.State.raid then
        QR.UI.RaidHUD:Refresh()
    end

    -- 1.5s after login on ANY character (main or alt!): auto-report to bound teams, active group, AND followed contacts!
    QR.Compat.After(1.5, function()
        QR.Identity:AutoHelloOnLogin()
        if QR.State.raid and not QR.State:IsLeader() then
            QR.State:SendActivityHelloOnLogin()
        end
        if QR.Follows then
            QR.Follows:ProbeAllFollows(true)
        end
    end)

    QR.Compat.Print(string.format("v%s 已加载（当前识别：%s）。输入 |cFFFFD100/qr|r 打开面板，|cFFFFD100/q|r 虚拟队聊，|cFFFFD100/qr demo 5|r 体验 5 人虚拟小队。",
        QR.Version, QR.Compat.GetClientLabel()))
end

eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PARTY_INVITE_REQUEST")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("PLAYER_DEAD")
eventFrame:RegisterEvent("PLAYER_ALIVE")
eventFrame:RegisterEvent("PLAYER_UNGHOST")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

local addonLoaded = false
local loggedIn = false

local function tryBoot()
    if addonLoaded and loggedIn and not QR._booted then
        QR._booted = true
        QR:Bootstrap()
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            addonLoaded = true
            tryBoot()
        end
    elseif event == "PLAYER_LOGIN" then
        loggedIn = true
        tryBoot()
    elseif event == "CHAT_MSG_ADDON" then
        if QR._booted then QR.Comm:OnAddonMessage(arg1, arg2, arg3, arg4) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if QR._booted then
            if QR.State.raid and not QR.State.isDemoMode then
                QR.Compat.After(2.0, function()
                    QR.State:SendHeartbeat()
                    if not QR.State:IsLeader() then
                        QR.State:SendActivityHelloOnLogin()
                    end
                end)
            end
            QR.UI.RaidHUD:Refresh()
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        if QR._booted then
            QR.Bridge:OnRealRosterUpdate()
            QR.UI.RaidHUD:Refresh()
            QR.UI.WorldMapPins:Refresh()
            if QR.State.raid and not QR.State.isDemoMode then
                QR.State:SendHeartbeat()
            end
        end
    elseif event == "PARTY_INVITE_REQUEST" then
        if QR._booted then
            QR.Bridge:OnRealPartyInviteRequest(arg1)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if QR._booted then
            if QR.State.raid and not QR.State.isDemoMode then
                QR.State:SendHeartbeat()
                QR.State:ReportLocationIfChanged(true)
            end
            QR.UI.WorldMapPins:Refresh()
        end
    elseif event == "PLAYER_LEVEL_UP" then
        if QR._booted and QR.State.raid then
            QR.State:OnPlayerLevelUp(arg1)
        end
    elseif event == "PLAYER_DEAD" then
        if QR._booted and QR.State.raid then
            QR.State:OnPlayerDead()
        end
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST"
        or event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        if QR._booted and QR.State.raid then
            QR.State:OnPlayerAliveOrCombatChanged()
        end
    elseif event == "PLAYER_LOGOUT" then
        if QR._booted then
            QR.State:OnPlayerLogout()
            QR.Follows:OnPlayerLogout()
        end
    end
end)
