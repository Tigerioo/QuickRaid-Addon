local _, QR = ...

-- Taint-Free Right-Click Context Menu Integration (WoW Forever 16001 & Titan 38002 Menu.ModifyMenu)
-- v2.0 Unified Model:
--   - Before opening a raid, right-clicking ANY same-faction player auto-creates a 5-man Virtual Party!
--   - Always offers "关注该玩家 (跨小号感知)" / "取消关注" cleanly for cross-alt online visibility.
QR.UI.ContextMenu = {
    registered = false,
}

local MENU_TAGS = {
    "MENU_UNIT_PLAYER",
    "MENU_UNIT_TARGET",
    "MENU_UNIT_OTHER_PLAYER",
    "MENU_UNIT_PARTY",
    "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_FRIEND",
    "MENU_UNIT_BN_FRIEND",
    "MENU_UNIT_COMMUNITIES_GUILD_MEMBER",
    "MENU_UNIT_GUILD",
    "MENU_UNIT_CHAT_ROSTER",
}

local function extractTargetInfo(contextData)
    if type(contextData) ~= "table" then return nil, nil end
    local unit = contextData.unit
    local name = contextData.name
    local server = contextData.server
    local classFile = nil

    if unit and UnitExists and UnitExists(unit) then
        if UnitIsPlayer and not UnitIsPlayer(unit) then return nil, nil end
        if UnitFactionGroup then
            local f1 = UnitFactionGroup("player")
            local f2 = UnitFactionGroup(unit)
            if f1 and f2 and f1 ~= f2 then return nil, nil end
        end
        if UnitFullName then
            local uName, uRealm = UnitFullName(unit)
            if uName and uName ~= "" then
                name = uName
                if uRealm and uRealm ~= "" then server = uRealm end
            end
        end
        if UnitClass then
            local _, cf = UnitClass(unit)
            if cf then classFile = cf end
        end
    end

    if (not name or name == "") and contextData.clubMemberInfo and contextData.clubMemberInfo.name then
        name = contextData.clubMemberInfo.name
    end
    if (not name or name == "") and contextData.accountInfo and contextData.accountInfo.gameAccountInfo then
        local ga = contextData.accountInfo.gameAccountInfo
        -- Block opposite-faction Battle.net friends (cannot whisper/invite cross-faction on Forever/Titan)
        if ga.factionName and ga.factionName ~= "" and UnitFactionGroup then
            local myFaction = UnitFactionGroup("player")
            if myFaction and myFaction ~= "" and ga.factionName ~= myFaction then
                return nil, nil
            end
        end
        if ga.characterName and ga.characterName ~= "" then
            name = ga.characterName
            if ga.realmName and ga.realmName ~= "" then server = ga.realmName end
        end
    end
    if not name or name == "" then return nil, nil end

    local fullName = (server and server ~= "" and not name:find("-", 1, true))
        and (name .. "-" .. server)
        or QR.Compat.NormalizeName(name)

    if QR.Compat.SamePlayer(fullName, QR.Compat.GetPlayerFullName()) then
        return nil, nil
    end
    return fullName, classFile
end

-- v2.0: Auto-create a sleek 5-man Virtual Party when right-clicking a player before opening any raid!
local function ensureLeaderGroupReady()
    if not QR.State.raid then
        QR.State:CreateParty("虚拟小队")
        QR.UI.RaidHUD:ShowOnScreen()
        return true
    end
    if not QR.State:IsLeader() then
        QR.Compat.PrintError("只有当前虚拟队伍的队长/团长可以发起虚拟邀请。")
        return false
    end
    return true
end

function QR.UI.ContextMenu:PopulateMenu(rootDescription, contextData)
    if not rootDescription or not rootDescription.CreateButton then return end
    local targetFull, classFile = extractTargetInfo(contextData)
    if not targetFull then return end

    local displayName = QR.Compat.DisplayName(targetFull)
    local inGroup = QR.State.raid ~= nil
    local isParty = QR.State:IsPartyMode()
    local isLeader = QR.State:IsLeader()
    local isFollowing = QR.Follows and QR.Follows:IsFollowing(targetFull) or false

    local existingKey, existingMember = nil, nil
    if inGroup and isLeader then existingKey, existingMember = QR.State:FindMember(targetFull) end

    if rootDescription.CreateDivider then rootDescription:CreateDivider() end
    if rootDescription.CreateTitle then rootDescription:CreateTitle("|cFFFFD100QuickRaid 虚拟组队|r") end

    if not inGroup or isLeader then
        if existingMember then
            local maxG = QR.State:GetMaxGroups()
            if maxG > 1 then
                local moveSub = rootDescription:CreateButton("虚拟团换队 (当前第" .. (existingMember.group or 1) .. "队)")
                if moveSub and moveSub.CreateButton then
                    for g = 1, maxG do
                        moveSub:CreateButton("移动到 第 " .. g .. " 队", function()
                            QR.State:MoveOrSwapMember(existingKey, g, nil)
                        end)
                    end
                end
            end
            if existingMember.status == "alt_online" then
                rootDescription:CreateButton("|cFF38B6FF提醒切回排班大号 (" .. existingMember.name .. ")|r", function()
                    QR.State:PromptSwitchToMain(existingKey)
                end)
            end
            rootDescription:CreateButton(isParty and "|cFFFF7070移出虚拟小队|r" or "|cFFFF7070移出虚拟活动|r", function()
                QR.State:KickMember(existingKey)
            end)
        else
            local invLabel = (not inGroup or isParty)
                and ("|cFFFFD100虚拟小队邀请|r (" .. displayName .. ")")
                or  ("|cFFFFD100虚拟组队邀请|r (" .. displayName .. ")")
            rootDescription:CreateButton(invLabel, function()
                if not ensureLeaderGroupReady() then return end
                local ok, err = QR.State:SendVirtualInvite(targetFull, nil, "DPS", classFile)
                if not ok and err then QR.Compat.PrintError(err) end
            end)

            local maxG = inGroup and QR.State:GetMaxGroups() or 1
            if maxG > 1 then
                local grpSub = rootDescription:CreateButton("虚拟邀请到指定小队...")
                if grpSub and grpSub.CreateButton then
                    for g = 1, maxG do
                        grpSub:CreateButton("邀请到 第 " .. g .. " 队", function()
                            if not ensureLeaderGroupReady() then return end
                            local ok, err = QR.State:SendVirtualInvite(targetFull, g, "DPS", classFile)
                            if not ok and err then QR.Compat.PrintError(err) end
                        end)
                    end
                end

                rootDescription:CreateButton("直接添加为无插件占位", function()
                    if not ensureLeaderGroupReady() then return end
                    local ok, err = QR.State:AddPlaceholder(targetFull, nil, "DPS", classFile)
                    if not ok and err then QR.Compat.PrintError(err) end
                end)
            end
        end
    end

    if QR.Follows then
        if not isFollowing then
            rootDescription:CreateButton("|cFF52D1FF关注该玩家 (跨小号感知)|r", function()
                local ok, err = QR.Follows:FollowPlayer(targetFull, nil, classFile)
                if not ok and err then QR.Compat.PrintError(err) end
            end)
        else
            rootDescription:CreateButton("取消关注 (" .. displayName .. ")", function()
                QR.Follows:UnfollowPlayer(targetFull)
            end)
        end
    end
end

function QR.UI.ContextMenu:Init()
    if self.registered then return end
    if (not Menu or not Menu.ModifyMenu) and C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, "Blizzard_Menu")
    end
    if not Menu or not Menu.ModifyMenu then return end

    self.registered = true
    for i = 1, #MENU_TAGS do
        local tag = MENU_TAGS[i]
        pcall(Menu.ModifyMenu, tag, function(_, rootDescription, contextData)
            self:PopulateMenu(rootDescription, contextData)
        end)
    end
end
