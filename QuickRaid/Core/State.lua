local _, QR = ...

QR.State = {
    db = nil,
    raid = nil,               -- Active virtual group table (5-man party OR 10/20/25/40-man raid) or nil
    importedActivity = nil,   -- Multi-run activity imported from QRVP2 / TRG_DATA_V1
    activeRunIndex = 1,
    pendingInvites = {},      -- [normalizedKey] = pending invite record (RL side)
    incomingInvite = nil,     -- Pending incoming virtual invite (Member side)
    activeReadyCheck = nil,
    chatLog = {},             -- Unified /q virtual group chat history (max 50 entries)
    seenMsgIds = {},          -- Dedup set for relayed GCHAT / GEVENT packets
    isDemoMode = false,
    myStatusTag = "做任务中",
    lastSyncAt = 0,
    _pendingSeq = 0,
    _chatSeq = 0,
    _lastTelemSentAt = 0,
}

local DEFAULT_DB = {
    profile = {
        alias = "",
        mainChar = "",
        myChars = {}, -- [fullName] = { key, name, classFile, realm, lastLogin }
    },
    ownedTeams = {},  -- [teamId] = { teamId, teamName, joinKey, anchors={}, directory={}, ... }
    joinedTeams = {}, -- [teamId] = { teamId, teamName, joinKey, anchors={}, autoJoinTeamRaids=true, ... }
    follows = {},     -- [primaryKey] = { key, alias, classFile, chars={}, mutual, online, activeChar, activeClass, level, zone, ... }
    activeTeamId = nil,
    settings = {
        autoAcceptFromLeader = true,
        autoJoinBoundTeam = true,
        autoJoinMutualFollow = false,        -- Default off: mutual follows light up in Follows list; enable for 1-click auto-join
        autoAcceptFromMutualFollow = false,  -- Optional: auto-accept real party invites from mutual follows
        announceGroupEvents = true,          -- Broadcast level-up & death SOS into /q group chat
        allowStrangers = true,
        whisperOnPlaceholder = true,
        autoHideInRealRaid = true,
        autoScanEnabled = true,
        shareMapPosition = true,
        showWorldMapPins = true,
        hudLocked = false,
        hudCollapsed = false,
        hudScale = 1.0,
        hudColumns = 4,
        hudPos = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 18, y = -120 },
        minimapAngle = 215,
        launchMode = "auto",
    },
    blockedLeaders = {},
    savedRaid = nil,
    savedActivity = nil,
}

local function mergeDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            mergeDefaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
end

local function generateRaidId()
    return string.format("QR%d_%d", QR.Compat.Epoch() % 1000000, math.random(100, 999))
end

local function generateJoinKey()
    local chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    local out = {}
    for i = 1, 4 do
        local idx = math.random(1, #chars)
        out[i] = chars:sub(idx, idx)
    end
    return table.concat(out)
end

function QR.State:Init()
    if type(QuickRaidDB) ~= "table" then
        QuickRaidDB = {}
    end
    mergeDefaults(QuickRaidDB, DEFAULT_DB)
    self.db = QuickRaidDB

    -- Restore recent (< 6h) non-demo raid
    local saved = self.db.savedRaid
    if type(saved) == "table" and saved.id and saved.leader and saved.members then
        local age = QR.Compat.Epoch() - (saved.savedEpoch or 0)
        if age >= 0 and age < 21600 then
            self.raid = saved
            local now = QR.Compat.Now()
            for _, m in pairs(self.raid.members) do
                m.lastSeen = now
            end
        else
            self.db.savedRaid = nil
        end
    end
    if type(self.db.savedActivity) == "table" and self.db.savedActivity.runs then
        self.importedActivity = self.db.savedActivity
    end

    self:RegisterProtocolHandlers()
    self:StartTickers()
end

function QR.State:Persist()
    if not self.db then return end
    if self.isDemoMode then return end
    if self.raid then
        self.raid.savedEpoch = QR.Compat.Epoch()
        self.db.savedRaid = self.raid
    else
        self.db.savedRaid = nil
    end
    self.db.savedActivity = self.importedActivity
end

function QR.State:GetMaxGroups()
    if not self.raid then return 8 end
    return QR.VALID_SIZES[self.raid.size] or 8
end

function QR.State:IsPartyMode()
    return self.raid ~= nil and self.raid.size == 5
end

function QR.State:IsLeader()
    if not self.raid then return false end
    local me = QR.Compat.GetPlayerFullName()
    if QR.Compat.SamePlayer(self.raid.leader, me) then return true end
    -- Also treat RL's own other characters in the owned team as leader
    if self.raid.teamId and self.db.ownedTeams[self.raid.teamId] then
        local myChars = self.db.profile.myChars or {}
        if myChars[self.raid.leader] then return true end
    end
    return false
end

-- Finds my member slot whether I am logged in on my scheduled main OR on an alt!
function QR.State:GetMyMember()
    if not self.raid or not self.raid.members then return nil end
    local me = QR.Compat.GetPlayerFullName()
    if self.raid.members[me] then return self.raid.members[me] end
    for k, m in pairs(self.raid.members) do
        if QR.Compat.SamePlayer(k, me) then return m end
        if m.activeChar and QR.Compat.SamePlayer(m.activeChar, me) then return m end
    end
    -- Check if any of my account's other characters is the scheduled main in this raid!
    local myChars = self.db and self.db.profile and self.db.profile.myChars or {}
    for myCharKey in pairs(myChars) do
        for k, m in pairs(self.raid.members) do
            if QR.Compat.SamePlayer(k, myCharKey) then
                return m
            end
        end
    end
    return nil
end

function QR.State:FindMember(nameOrKey)
    if not self.raid or not self.raid.members or not nameOrKey then return nil, nil end
    local norm = QR.Compat.NormalizeName(nameOrKey)
    if self.raid.members[norm] then return norm, self.raid.members[norm] end
    for k, m in pairs(self.raid.members) do
        if QR.Compat.SamePlayer(k, nameOrKey) then return k, m end
        if m.activeChar and QR.Compat.SamePlayer(m.activeChar, nameOrKey) then return k, m end
    end
    return nil, nil
end

function QR.State:GetMemberCount()
    if not self.raid then return 0, 0, 0, 0, 0, 0 end
    local total, online, altOnline, busy, offline, noaddon = 0, 0, 0, 0, 0, 0
    for _, m in pairs(self.raid.members) do
        total = total + 1
        if m.status == "online" then online = online + 1
        elseif m.status == "alt_online" then altOnline = altOnline + 1
        elseif m.status == "busy" then busy = busy + 1
        elseif m.status == "noaddon" then noaddon = noaddon + 1
        else offline = offline + 1 end -- offline or waiting
    end
    return total, online, altOnline, busy, offline, noaddon
end

function QR.State:GetRoleCounts()
    local t, h, d = 0, 0, 0
    if not self.raid then return t, h, d end
    for _, m in pairs(self.raid.members) do
        if m.role == "TANK" then t = t + 1
        elseif m.role == "HEALER" then h = h + 1
        else d = d + 1 end
    end
    return t, h, d
end

function QR.State:GetGroupMatrix()
    local maxG = self:GetMaxGroups()
    local matrix = {}
    for g = 1, maxG do matrix[g] = {} end
    if not self.raid then return matrix end
    for _, m in pairs(self.raid.members) do
        local g = math.max(1, math.min(maxG, m.group or 1))
        local s = math.max(1, math.min(5, m.slot or 1))
        if not matrix[g][s] then
            matrix[g][s] = m
        else
            local placed = false
            for idx = 1, 5 do
                if not matrix[g][idx] then
                    m.slot = idx
                    matrix[g][idx] = m
                    placed = true
                    break
                end
            end
            if not placed then
                for og = 1, maxG do
                    for idx = 1, 5 do
                        if not matrix[og][idx] then
                            m.group, m.slot = og, idx
                            matrix[og][idx] = m
                            placed = true
                            break
                        end
                    end
                    if placed then break end
                end
            end
        end
    end
    return matrix
end

function QR.State:FindFirstFreeSlot(preferredGroup)
    local matrix = self:GetGroupMatrix()
    local maxG = self:GetMaxGroups()
    if preferredGroup and preferredGroup >= 1 and preferredGroup <= maxG then
        for s = 1, 5 do
            if not matrix[preferredGroup][s] then return preferredGroup, s end
        end
    end
    for g = 1, maxG do
        for s = 1, 5 do
            if not matrix[g][s] then return g, s end
        end
    end
    return nil, nil
end

function QR.State:FindFirstFreeSlotForRole(role)
    local matrix = self:GetGroupMatrix()
    local maxG = self:GetMaxGroups()
    -- Smart role-based seating for self-service Activity Code joins:
    -- Tanks -> Group 1, Healers -> Last group downwards, DPS -> Group 2..maxG
    if role == "TANK" then
        return self:FindFirstFreeSlot(1)
    elseif role == "HEALER" then
        for g = maxG, 1, -1 do
            for s = 1, 5 do
                if not matrix[g][s] then return g, s end
            end
        end
    else
        local startG = (maxG >= 2) and 2 or 1
        for g = startG, maxG do
            for s = 1, 5 do
                if not matrix[g][s] then return g, s end
            end
        end
    end
    return self:FindFirstFreeSlot(nil)
end

-- ==================== STAGE-1 LIGHT ACTIVITY CODE (QRA1:...) ====================

function QR.State:ExportActivityCode()
    if not self.raid or not self:IsLeader() then
        return nil, "请先创建一个虚拟活动"
    end
    if not self.raid.joinKey or self.raid.joinKey == "" then
        self.raid.joinKey = generateJoinKey()
        self:Persist()
    end
    local safeTitle = (self.raid.title or "虚拟活动"):gsub("|", " ")
    local body = table.concat({
        "1",
        self.raid.id,
        safeTitle,
        tostring(self.raid.size or 25),
        self.raid.startTime or "22:00",
        self.raid.joinKey,
        self.raid.leader,
    }, "|")
    local checksum = QR.Compat.ShortHash(body)
    return "QRA1:" .. QR.Compat.Base64Encode(body .. "|" .. checksum, true)
end

function QR.State:DecodeActivityCode(codeStr)
    if type(codeStr) ~= "string" then return nil, "请粘贴团长发送的活动码" end
    local trimmed = QR.Compat.Trim(codeStr)
    if trimmed:sub(1, 5) ~= "QRA1:" then
        return nil, "不是有效的活动码（需以 QRA1: 开头）"
    end
    local decoded, err = QR.Compat.Base64Decode(trimmed:sub(6))
    if not decoded then return nil, "活动码解码失败: " .. tostring(err) end
    local parts = QR.Protocol.Split(decoded, "|")
    if #parts < 8 or parts[1] ~= "1" then
        return nil, "活动码格式不完整或版本不支持"
    end
    local body = table.concat({ parts[1], parts[2], parts[3], parts[4], parts[5], parts[6], parts[7] }, "|")
    if QR.Compat.ShortHash(body) ~= parts[8] then
        return nil, "活动码校验失败，请确认是否完整复制（勿漏掉首尾字符）"
    end
    local size = tonumber(parts[4]) or 25
    if not QR.VALID_SIZES[size] then size = 25 end
    if not parts[7] or parts[7] == "" then
        return nil, "活动码缺少团长信息"
    end
    return {
        raidId = parts[2],
        title = parts[3],
        size = size,
        startTime = parts[5],
        joinKey = parts[6],
        leader = parts[7],
    }
end

-- Member pastes QRA1:... -> 1-click self-service join (works on main OR alt, auto-retries if RL briefly AFK!)
function QR.State:JoinRaidByCode(codeStr, role, scheduledMainName, customAlias)
    local info, err = self:DecodeActivityCode(codeStr)
    if not info then return false, err end

    local me = QR.Compat.GetPlayerFullName()
    if QR.Compat.SamePlayer(info.leader, me) then
        return false, "你是该活动的团长，无需重复加入"
    end

    if customAlias and QR.Compat.Trim(customAlias) ~= "" then
        QR.Identity:SetAlias(customAlias)
    end

    -- Leave any different prior virtual raid cleanly
    if self.raid and self.raid.id ~= info.raidId then
        self:LeaveRaid()
    end

    local cls = QR.Compat.GetPlayerClass()
    local chosenRole = (role and QR.ROLES[role]) and role or QR.Compat.GuessDefaultRole(cls)
    local schedRaw = QR.Compat.Trim(scheduledMainName or "")
    local schedKey = (schedRaw ~= "") and QR.Compat.NormalizeName(schedRaw) or me
    local isAlt = not QR.Compat.SamePlayer(schedKey, me)
    local zone = QR.Compat.GetPlayerZone()
    local inParty = QR.Compat.IsInRealPartyOnly()
    local inInst = select(1, QR.Compat.IsInRestrictedInstance())
    local level, xpPct, hpPct, dead, inCombat = QR.Compat.GetPlayerTelemetry()

    self.isDemoMode = false
    self.chatLog = {}
    self.seenMsgIds = {}
    self.raid = {
        id = info.raidId,
        rev = 0,
        title = info.title,
        size = info.size,
        startTime = info.startTime,
        leader = info.leader,
        joinKey = info.joinKey,
        pendingJoin = true,
        pendingRole = chosenRole,
        pendingSchedKey = schedKey,
        members = {
            [info.leader] = {
                key = info.leader,
                name = QR.Compat.DisplayName(info.leader),
                classFile = "WARRIOR",
                role = "TANK",
                group = 1,
                slot = 1,
                status = "online",
                zone = info.size == 5 and "队长" or "团长",
                lastSeen = QR.Compat.Now(),
            },
            [schedKey] = {
                key = schedKey,
                name = QR.Compat.DisplayName(schedKey),
                alias = QR.Identity:GetAlias(),
                classFile = isAlt and "UNKNOWN" or cls,
                role = chosenRole,
                group = 1,
                slot = 2,
                status = isAlt and "alt_online" or "online",
                activeChar = isAlt and me or nil,
                activeClass = isAlt and cls or nil,
                inParty = inParty,
                inInstance = inInst,
                zone = zone,
                level = level,
                xpPct = xpPct,
                hpPct = hpPct,
                dead = dead,
                inCombat = inCombat,
                lastSeen = QR.Compat.Now(),
            },
        },
    }
    self:Persist()

    self:SendJoinCodePacket()
    QR.Compat.Print(string.format("正在通过活动码加入 [%s (%d人 · %s开组)]，连接团长 %s 中...",
        info.title, info.size, info.startTime, QR.Compat.DisplayName(info.leader)))
    QR.Events:Emit("STATE_CHANGED", "JOIN_PENDING")
    return true, info
end

function QR.State:SendJoinCodePacket()
    if not self.raid or self:IsLeader() or self.isDemoMode then return end
    if not self.raid.joinKey or self.raid.joinKey == "" then return end
    local me = QR.Compat.GetPlayerFullName()
    local cls = QR.Compat.GetPlayerClass()
    local schedKey = self.raid.pendingSchedKey or (self:GetMyMember() and self:GetMyMember().key) or me
    local chosenRole = self.raid.pendingRole or (self:GetMyMember() and self:GetMyMember().role) or QR.Compat.GuessDefaultRole(cls)

    QR.Comm:SendWhisper(self.raid.leader, "JOIN_CODE", {
        self.raid.id,
        self.raid.joinKey,
        chosenRole,
        schedKey,
        me,
        cls,
        QR.Identity:GetAlias(),
        QR.Compat.GetPlayerZone(),
        QR.Compat.IsInRealPartyOnly() and "1" or "0",
        select(1, QR.Compat.IsInRestrictedInstance()) and "1" or "0",
        QR.Identity:GetMyCharsCSV(8),
    }, "HIGH", true)
end

-- ==================== RL RAID CREATION & MULTI-RUN IMPORT ====================

function QR.State:CreateParty(title)
    title = QR.Compat.Trim(title or "")
    if title == "" then title = "虚拟小队" end
    return self:CreateRaid(title, 5, "随时")
end

function QR.State:UpgradePartyToRaid(raidTitle, raidSize, startTime)
    if not self.raid or not self:IsLeader() then
        return false, "只有队长/团长可以升级为团本"
    end
    raidSize = tonumber(raidSize) or QR.Compat.GetDefaultRaidSize()
    if raidSize < 10 or not QR.VALID_SIZES[raidSize] then
        raidSize = QR.Compat.GetDefaultRaidSize()
    end
    raidTitle = QR.Compat.Trim(raidTitle or "")
    if raidTitle == "" then
        raidTitle = QR.Compat.GetDefaultDemoTitle()
    end
    startTime = QR.Compat.Trim(startTime or "")
    if startTime == "" or startTime == "随时" then
        startTime = "20:00"
    end

    self.raid.title = raidTitle
    self.raid.size = raidSize
    self.raid.startTime = startTime
    self.raid.rev = (self.raid.rev or 1) + 1
    self:Persist()
    if not self.isDemoMode then
        self:BroadcastSnapshotAll()
    end
    QR.Compat.Print(string.format("|cFFFFD100已无损升级为【%s (%d人 · %s开组)】！|r原虚拟小队成员全部保留在第 1 队，可直接复制活动码扩招。",
        raidTitle, raidSize, startTime))
    QR.Events:Emit("STATE_CHANGED", "UPGRADE")
    return true
end

function QR.State:InviteOnlinePartyToRealGroup()
    if not self.raid then return 0, "当前没有活跃的虚拟小队" end
    if self.isDemoMode then
        QR.Compat.Print("演示模式下不发送真实组队邀请。")
        return 0
    end
    local me = QR.Compat.GetPlayerFullName()
    local invited = 0
    for k, m in pairs(self.raid.members) do
        local isSelf = QR.Compat.SamePlayer(k, me) or (m.activeChar and QR.Compat.SamePlayer(m.activeChar, me))
        if not isSelf and (m.status == "online" or m.status == "alt_online" or m.status == "busy") then
            local target = (m.status == "alt_online" and m.activeChar) or m.key
            if target and target ~= "" then
                QR.Compat.InviteUnit(target)
                invited = invited + 1
            end
        end
    end
    if invited > 0 then
        QR.Compat.Print(string.format("已向 %d 名在线虚拟队友发送真实 5 人小队邀请！", invited))
    else
        QR.Compat.Print("当前没有可邀请的其他在线虚拟队友。")
    end
    return invited
end

function QR.State:CreateRaid(title, size, startTime)
    size = tonumber(size) or QR.Compat.GetDefaultRaidSize()
    if not QR.VALID_SIZES[size] then size = QR.Compat.GetDefaultRaidSize() end
    title = QR.Compat.Trim(title or "")
    if title == "" then
        title = (size == 5) and "虚拟小队" or "虚拟团队"
    end
    startTime = QR.Compat.Trim(startTime or "")
    if startTime == "" then startTime = (size == 5) and "随时" or "20:00" end

    self.isDemoMode = false
    self.pendingInvites = {}
    self.activeReadyCheck = nil
    self.chatLog = {}
    self.seenMsgIds = {}

    local team = QR.Identity:GetActiveOwnedTeam()
    local me = QR.Compat.GetPlayerFullName()
    local cls = QR.Compat.GetPlayerClass()
    local role = QR.Compat.GuessDefaultRole(cls)
    local level, xpPct, hpPct, dead, inCombat = QR.Compat.GetPlayerTelemetry()

    self.raid = {
        id = generateRaidId(),
        rev = 1,
        title = title,
        size = size,
        startTime = startTime,
        leader = me,
        joinKey = generateJoinKey(),
        teamId = team and team.teamId or nil,
        runKey = "custom_1",
        members = {
            [me] = {
                key = me,
                name = QR.Compat.DisplayName(me),
                alias = QR.Identity:GetAlias(),
                classFile = cls,
                role = role,
                group = 1,
                slot = 1,
                status = "online",
                inParty = QR.Compat.IsInRealPartyOnly(),
                inInstance = select(1, QR.Compat.IsInRestrictedInstance()),
                isAFK = QR.Compat.IsPlayerAFK(),
                zone = QR.Compat.GetPlayerZone(),
                level = level,
                xpPct = xpPct,
                hpPct = hpPct,
                dead = dead,
                inCombat = inCombat,
                lastSeen = QR.Compat.Now(),
            },
        },
    }

    self:Persist()
    if size == 5 then
        QR.Compat.Print(string.format("已创建 5 人虚拟小队：%s（支持 /q 队聊、大地图定位，随时可一键「升级为团本」）。", title))
    else
        QR.Compat.Print(string.format("已创建 %d 人虚拟活动：%s（预定开组 %s）", size, title, startTime))
    end
    QR.Events:Emit("STATE_CHANGED", "CREATE")
    return self.raid
end

-- Load a parsed QuickRaid activity (QRVP2 or legacy TRG_DATA_V1) and activate runIndex
function QR.State:LoadImportedActivity(parsed, runIndex)
    if not parsed or type(parsed.runs) ~= "table" or #parsed.runs == 0 then
        return false, "导入数据中不包含有效车次"
    end
    self.isDemoMode = false
    self.importedActivity = parsed
    local ok, err = self:ActivateImportedRun(runIndex or 1)
    return ok, err
end

function QR.State:ActivateImportedRun(runIndex)
    local act = self.importedActivity
    if not act or not act.runs or not act.runs[runIndex] then
        return false, "车次不存在"
    end
    local run = act.runs[runIndex]
    self.activeRunIndex = runIndex
    self.pendingInvites = {}
    self.activeReadyCheck = nil

    local me = QR.Compat.GetPlayerFullName()
    local myCls = QR.Compat.GetPlayerClass()
    local team = (act.teamId and self.db.ownedTeams[act.teamId]) or QR.Identity:GetActiveOwnedTeam()
    local teamId = (team and team.teamId) or act.teamId
    local now = QR.Compat.Now()

    local members = {}
    local leaderIncluded = false

    for i = 1, #run.slots do
        local s = run.slots[i]
        local key = QR.Compat.NormalizeName(s.key)
        local isSelf = QR.Compat.SamePlayer(key, me)
        if isSelf then leaderIncluded = true end

        -- Merge knownAlts from both import payload and RL's team directory
        local alts = {}
        local seen = { [key] = true }
        if type(s.knownAlts) == "table" then
            for _, ak in ipairs(s.knownAlts) do
                local n = QR.Compat.NormalizeName(ak)
                if n ~= "" and not seen[n] then
                    seen[n] = true
                    alts[#alts + 1] = n
                end
            end
        end
        if team then
            QR.Identity:UpsertDirectoryMember(team.teamId, key, s.alias, alts, s.classFile, s.role)
            local dirAlts = QR.Identity:GetKnownAltsForMain(team.teamId, key)
            for _, ak in ipairs(dirAlts) do
                if not seen[ak] then
                    seen[ak] = true
                    alts[#alts + 1] = ak
                end
            end
        end

        members[key] = {
            key = key,
            name = QR.Compat.DisplayName(key),
            alias = s.alias or "",
            classFile = isSelf and myCls or (s.classFile or "UNKNOWN"),
            role = s.role or "DPS",
            group = s.group or 1,
            slot = s.slot or 1,
            status = isSelf and "online" or "waiting",
            inParty = isSelf and QR.Compat.IsInRealPartyOnly() or false,
            inInstance = isSelf and select(1, QR.Compat.IsInRestrictedInstance()) or false,
            isAFK = false,
            zone = isSelf and QR.Compat.GetPlayerZone() or "等待上线",
            knownAlts = alts,
            lastSeen = now,
        }
    end

    -- Note: if RL is organizing with an alt not in the roster, RL still owns `raid.leader = me`
    self.raid = {
        id = (act.activityId or generateRaidId()) .. ":" .. (run.runKey or tostring(runIndex)),
        rev = act.publicationNumber or 1,
        title = run.title or act.activityName or "QuickRaid 活动",
        size = QR.VALID_SIZES[run.size] and run.size or 25,
        startTime = run.startTime or "22:00",
        leader = me,
        joinKey = generateJoinKey(),
        teamId = teamId,
        runKey = run.runKey or ("run_" .. runIndex),
        sourceFormat = act.format,
        members = members,
    }
    if not leaderIncluded then
        -- RL is organizing from outside the run (e.g. managing 2nd car on an alt) — totally supported!
        QR.Compat.Print("提示：当前角色不在本车排班席位中，已以「场外团长」模式挂起本车排班。")
    end

    self:Persist()
    QR.Compat.Print(string.format("已激活活动「%s」(%d人 · %s开组 · 共 %d 名排班成员)，挂机自动巡检已启动！",
        self.raid.title, self.raid.size, self.raid.startTime, #run.slots))
    QR.Events:Emit("STATE_CHANGED", "IMPORT_RUN")

    -- Immediately trigger one safe low-rate discovery pass!
    if QR.Scanner and QR.Scanner.enabled then
        QR.Scanner:ScanNow()
    end
    return true
end

function QR.State:UpdateMeta(title, size, startTime)
    if not self.raid or not self:IsLeader() then return false, "只有团长可以修改活动设置" end
    size = tonumber(size) or self.raid.size
    if not QR.VALID_SIZES[size] then return false, "仅支持 5 / 10 / 20 / 25 / 40 人规模" end

    local total = self:GetMemberCount()
    if total > size then
        return false, string.format("当前已有 %d 人，无法直接缩减为 %d 人，请先移出多余成员。", total, size)
    end

    title = QR.Compat.Trim(title or self.raid.title)
    if title == "" then title = self.raid.title end
    startTime = QR.Compat.Trim(startTime or self.raid.startTime)
    if startTime == "" then startTime = self.raid.startTime end

    local oldMaxG = self:GetMaxGroups()
    local newMaxG = QR.VALID_SIZES[size]
    self.raid.title = title
    self.raid.size = size
    self.raid.startTime = startTime

    if newMaxG < oldMaxG then
        for _, m in pairs(self.raid.members) do
            if (m.group or 1) > newMaxG then
                local g, s = self:FindFirstFreeSlot(1)
                if g and s then m.group, m.slot = g, s end
            end
        end
    end

    self.raid.rev = self.raid.rev + 1
    self:Persist()
    self:BroadcastSnapshotAll()
    QR.Events:Emit("STATE_CHANGED", "META")
    return true
end

-- ==================== INVITES, PLACEHOLDERS & ROSTER OPS ====================

function QR.State:SendVirtualInvite(rawName, preferredGroup, role, classFile, alias)
    if not self.raid or not self:IsLeader() then
        return false, "请先创建或导入虚拟活动"
    end
    local key = QR.Compat.NormalizeName(rawName)
    if key == "" then return false, "请输入有效的角色名" end
    if QR.Compat.SamePlayer(key, QR.Compat.GetPlayerFullName()) then
        return false, "无需邀请自己"
    end
    if self:FindMember(key) then
        return false, QR.Compat.DisplayName(key) .. " 已在当前活动中"
    end

    local total, online, altOnline, busy = self:GetMemberCount()
    if total >= self.raid.size then
        return false, string.format("虚拟活动已满 (%d/%d)", total, self.raid.size)
    end

    local g, s = self:FindFirstFreeSlot(preferredGroup)
    if not g then return false, "没有可用空位" end

    self._pendingSeq = self._pendingSeq + 1
    local seq = self._pendingSeq
    local disp = QR.Compat.DisplayName(key)
    local team = self.raid.teamId and self.db.ownedTeams[self.raid.teamId] or QR.Identity:GetActiveOwnedTeam()

    self.pendingInvites[key] = {
        key = key,
        name = disp,
        alias = alias or "",
        group = g,
        slot = s,
        role = role or "DPS",
        classFile = classFile or "UNKNOWN",
        sentAt = QR.Compat.Now(),
        acked = false,
        noAddon = false,
        offline = false,
        seq = seq,
    }

    local leaderMember = self:GetMyMember()
    QR.Comm:SendWhisper(key, "INV", {
        self.raid.id,
        self.raid.title,
        tostring(self.raid.size),
        self.raid.startTime,
        tostring(g),
        tostring(total),
        tostring(online + altOnline + busy),
        leaderMember and leaderMember.classFile or QR.Compat.GetPlayerClass(),
        team and team.teamId or "",
        team and team.teamName or "",
        key,
        alias or "",
    }, "HIGH")

    -- 5-second no-ACK fallback detector -> placeholder conversion
    QR.Compat.After(5.0, function()
        local entry = self.pendingInvites[key]
        if entry and entry.seq == seq and not entry.acked and not entry.offline then
            entry.noAddon = true
            QR.Compat.Print(string.format("|cFFF08A38%s|r 5秒内未收到插件回执（可能未安装插件），可在管理面板一键转为「无插件占位」。", disp))
            QR.Events:Emit("PENDING_CHANGED")
        end
    end)

    QR.Compat.Print(string.format("已向 %s 发送虚拟组队邀请（预分配第 %d 队）。", disp, g))
    QR.Events:Emit("PENDING_CHANGED")
    return true
end

function QR.State:CancelPendingInvite(key)
    if self.pendingInvites[key] then
        self.pendingInvites[key] = nil
        QR.Events:Emit("PENDING_CHANGED")
    end
end

function QR.State:ConvertPendingToPlaceholder(key, sendWhisper)
    if not self.raid or not self:IsLeader() then return false end
    local entry = self.pendingInvites[key]
    if not entry then return false end
    self.pendingInvites[key] = nil
    local ok, err = self:AddPlaceholder(entry.key, entry.group, entry.role, entry.classFile, sendWhisper, entry.alias)
    QR.Events:Emit("PENDING_CHANGED")
    return ok, err
end

function QR.State:AddPlaceholder(rawName, preferredGroup, role, classFile, sendWhisper, alias)
    if not self.raid or not self:IsLeader() then return false, "仅团长可添加占位成员" end
    local key = QR.Compat.NormalizeName(rawName)
    if key == "" then return false, "角色名不能为空" end
    if self:FindMember(key) then return false, "该角色已在活动中" end

    local g, s = self:FindFirstFreeSlot(preferredGroup)
    if not g then return false, "虚拟活动已满" end

    local m = {
        key = key,
        name = QR.Compat.DisplayName(key),
        alias = alias or "",
        classFile = classFile or "UNKNOWN",
        role = role or "DPS",
        group = g,
        slot = s,
        status = "noaddon",
        inParty = false,
        inInstance = false,
        isAFK = false,
        zone = "无插件占位",
        knownAlts = QR.Identity:GetKnownAltsForMain(self.raid.teamId, key),
        lastSeen = QR.Compat.Now(),
    }
    self.raid.members[key] = m
    self.raid.rev = self.raid.rev + 1
    self:Persist()

    self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })

    local shouldWhisper = (sendWhisper == nil) and self.db.settings.whisperOnPlaceholder or sendWhisper
    if shouldWhisper and not self.isDemoMode then
        local text = string.format("[QuickRaid] 已为你预留[%s(%d人)]第%d队位置，预定%s开组，届时直接拉你进团。",
            self.raid.title, self.raid.size, g, self.raid.startTime)
        QR.Compat.SendChatWhisper(key, text)
    end

    QR.Compat.Print(string.format("已将 %s 添加为「无插件占位」成员（第 %d 队）。", m.name, g))
    QR.Events:Emit("STATE_CHANGED", "ADD")
    return true
end

function QR.State:MoveOrSwapMember(memberKey, targetGroup, targetSlot)
    if not self.raid or not self:IsLeader() then return false end
    local k, m = self:FindMember(memberKey)
    if not m then return false end

    local maxG = self:GetMaxGroups()
    targetGroup = math.max(1, math.min(maxG, tonumber(targetGroup) or 1))
    local matrix = self:GetGroupMatrix()

    if targetSlot then
        targetSlot = math.max(1, math.min(5, tonumber(targetSlot) or 1))
        local occupant = matrix[targetGroup][targetSlot]
        if occupant and occupant.key ~= m.key then
            local og, os = m.group, m.slot
            m.group, m.slot = targetGroup, targetSlot
            occupant.group, occupant.slot = og, os
            self.raid.rev = self.raid.rev + 1
            self:Persist()
            self:BroadcastDelta("SWAP", { m.key, occupant.key, tostring(m.group), tostring(m.slot), tostring(occupant.group), tostring(occupant.slot) })
            QR.Events:Emit("STATE_CHANGED", "SWAP")
            return true
        else
            m.group, m.slot = targetGroup, targetSlot
            self.raid.rev = self.raid.rev + 1
            self:Persist()
            self:BroadcastDelta("MOVE", { m.key, tostring(m.group), tostring(m.slot) })
            QR.Events:Emit("STATE_CHANGED", "MOVE")
            return true
        end
    else
        for s = 1, 5 do
            if not matrix[targetGroup][s] then
                return self:MoveOrSwapMember(k, targetGroup, s)
            end
        end
        return self:MoveOrSwapMember(k, targetGroup, 5)
    end
end

function QR.State:SetMemberRole(memberKey, role)
    if not self.raid or not self:IsLeader() then return false end
    if not QR.ROLES[role] then return false end
    local _, m = self:FindMember(memberKey)
    if not m then return false end
    m.role = role
    self.raid.rev = self.raid.rev + 1
    self:Persist()
    self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
    QR.Events:Emit("STATE_CHANGED", "ROLE")
    return true
end

function QR.State:ConfirmUnverifiedAlt(memberKey)
    if not self.raid or not self:IsLeader() then return false end
    local k, m = self:FindMember(memberKey)
    if not m or not m.activeChar then return false end
    m.unverifiedAlt = false
    m.knownAlts = m.knownAlts or {}
    m.knownAlts[#m.knownAlts + 1] = m.activeChar
    QR.Identity:UpsertDirectoryMember(self.raid.teamId, k, m.alias, { m.activeChar }, m.classFile, m.role)
    self.raid.rev = self.raid.rev + 1
    self:Persist()
    self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
    QR.Compat.Print(string.format("已确认 %s 为 %s 的本人小号并记入团队档案！", QR.Compat.DisplayName(m.activeChar), m.name))
    QR.Events:Emit("STATE_CHANGED", "ALT_VERIFIED")
    return true
end

function QR.State:WhisperMemberSmart(memberKey)
    local _, m = self:FindMember(memberKey)
    if not m then return end
    local target = (m.status == "alt_online" and m.activeChar) or m.key
    QR.Compat.OpenWhisperInput(target)
end

function QR.State:PromptSwitchToMain(memberKey, note)
    if not self.raid or not self:IsLeader() then return false end
    local _, m = self:FindMember(memberKey)
    if not m or m.status ~= "alt_online" or not m.activeChar then return false end
    note = note or string.format("活动【%s】即将开组，请切回排班大号【%s】！", self.raid.title, m.name)
    QR.Comm:SendWhisper(m.activeChar, "SWITCH_MAIN", { self.raid.id, m.key, note }, "HIGH")
    QR.Compat.Print(string.format("已向 %s 的当前小号 [%s] 发送切大号提醒！", m.name, QR.Compat.DisplayName(m.activeChar)))
    return true
end

function QR.State:KickMember(memberKey)
    if not self.raid or not self:IsLeader() then return false end
    local k, m = self:FindMember(memberKey)
    if not m or QR.Compat.SamePlayer(k, self.raid.leader) then return false end

    self.raid.members[k] = nil
    self.raid.rev = self.raid.rev + 1
    self:Persist()

    local target = QR.Comm:GetMemberReachableTarget(m)
    if target then
        QR.Comm:SendWhisper(target, "DELTA", { self.raid.id, tostring(self.raid.rev), "KICK", k }, "HIGH")
    end
    self:BroadcastDelta("REM", { k })
    QR.Compat.Print("已将 " .. m.name .. " 移出虚拟活动。")
    QR.Events:Emit("STATE_CHANGED", "REM")
    return true
end

function QR.State:DisbandRaid()
    if not self.raid then return end
    local wasParty = self:IsPartyMode()
    if self:IsLeader() and not self.isDemoMode then
        QR.Comm:BroadcastToMembers(self.raid.members, "DELTA", { self.raid.id, tostring(self.raid.rev + 1), "DISBAND" }, "HIGH")
    end
    self.raid = nil
    self.pendingInvites = {}
    self.activeReadyCheck = nil
    self.chatLog = {}
    self.seenMsgIds = {}
    self.isDemoMode = false
    self:Persist()
    QR.Compat.Print(wasParty and "虚拟小队已解散。" or "虚拟活动已结束。")
    QR.Events:Emit("STATE_CHANGED", "DISBAND")
end

function QR.State:LeaveRaid()
    if not self.raid then return end
    if self:IsLeader() then self:DisbandRaid(); return end
    local wasParty = self:IsPartyMode()
    local leader = self.raid.leader
    local raidId = self.raid.id
    self.raid = nil
    self.activeReadyCheck = nil
    self.chatLog = {}
    self.seenMsgIds = {}
    self.isDemoMode = false
    self:Persist()
    QR.Comm:SendWhisper(leader, "LEAVE", { raidId }, "HIGH")
    QR.Compat.Print(wasParty and "你已退出虚拟小队。" or "你已退出虚拟活动。")
    QR.Events:Emit("STATE_CHANGED", "LEAVE")
end

function QR.State:ImportTextList(text, asPlaceholder)
    if not self.raid or not self:IsLeader() then return 0 end
    local added = 0
    for line in (tostring(text) .. "\n"):gmatch("([^\r\n]+)") do
        local trimmed = QR.Compat.Trim(line)
        if trimmed ~= "" and not trimmed:match("^#") then
            local tokens = {}
            for tok in trimmed:gmatch("%S+") do tokens[#tokens + 1] = tok end
            local group, name, role, alias = nil, nil, "DPS", ""
            if #tokens == 1 then
                name = tokens[1]
            elseif tonumber(tokens[1]) then
                group = tonumber(tokens[1])
                name = tokens[2]
                if tokens[3] then role = QR.Compat.NormalizeRole(tokens[3]) end
                if tokens[4] then alias = tokens[4] end
            else
                name = tokens[1]
                if tokens[2] then role = QR.Compat.NormalizeRole(tokens[2]) end
                if tokens[3] then alias = tokens[3] end
            end
            if name and name ~= "" and not self:FindMember(name) then
                if asPlaceholder then
                    if self:AddPlaceholder(name, group, role, "UNKNOWN", false, alias) then added = added + 1 end
                else
                    if self:SendVirtualInvite(name, group, role, "UNKNOWN", alias) then added = added + 1 end
                end
            end
        end
    end
    return added
end

-- ==================== CROSS-ALT MEMBER HELLO MATCHING ====================

-- Core magic: matches an arriving player (on scheduled main OR any alt!) into the active raid!
function QR.State:HandleMemberHello(sender, info)
    if not self.raid or not self:IsLeader() then return false end
    local now = QR.Compat.Now()
    local matchedKey, matchedMember = nil, nil
    local isMainMatch = false
    local isTrustedAlt = false

    -- 1. Direct match on scheduled main character
    for k, m in pairs(self.raid.members) do
        if QR.Compat.SamePlayer(k, sender) then
            matchedKey, matchedMember = k, m
            isMainMatch = true
            break
        end
    end

    -- 2. Match via knownAlts on slot or RL's team directory (pre-trusted!)
    if not matchedMember then
        for k, m in pairs(self.raid.members) do
            if type(m.knownAlts) == "table" then
                for _, ak in ipairs(m.knownAlts) do
                    if QR.Compat.SamePlayer(ak, sender) then
                        matchedKey, matchedMember = k, m
                        isTrustedAlt = true
                        break
                    end
                end
            end
            if matchedMember then break end
        end
    end
    if not matchedMember then
        local dirMain = QR.Identity:FindMainByAltInDirectory(self.raid.teamId, sender)
        if dirMain and self.raid.members[dirMain] then
            matchedKey, matchedMember = dirMain, self.raid.members[dirMain]
            isTrustedAlt = true
        end
    end

    -- 3. Match via member's account-wide character list (`reportedChars`) intersecting scheduled main!
    if not matchedMember and type(info.reportedChars) == "table" then
        for _, rc in ipairs(info.reportedChars) do
            for k, m in pairs(self.raid.members) do
                if QR.Compat.SamePlayer(k, rc) then
                    matchedKey, matchedMember = k, m
                    isTrustedAlt = (info.verifiedTeam == true)
                    break
                end
            end
            if matchedMember then break end
        end
    end

    -- 4. Explicit scheduledChar claim from ACT_HELLO
    if not matchedMember and info.scheduledChar and info.scheduledChar ~= "" then
        local k, m = self:FindMember(info.scheduledChar)
        if m then
            matchedKey, matchedMember = k, m
            isTrustedAlt = (info.verifiedTeam == true)
        end
    end

    if not matchedMember then
        -- Not on current run's schedule; notify RL nicely if verified team member came online!
        if info.verifiedTeam then
            local label = (info.alias and info.alias ~= "") and (info.alias .. " (" .. QR.Compat.DisplayName(sender) .. ")") or QR.Compat.DisplayName(sender)
            QR.Compat.Print(string.format("团队成员 |cFF38B6FF%s|r 已上线（暂未排入本车，可在面板邀请）。", label))
        end
        return false
    end

    -- Update member state cleanly!
    local prevStatus = matchedMember.status
    if info.alias and info.alias ~= "" then
        matchedMember.alias = info.alias
    end
    matchedMember.zone = info.zone or matchedMember.zone
    matchedMember.inParty = info.inParty and true or false
    matchedMember.inInstance = info.inInstance and true or false
    matchedMember.lastSeen = now

    if isMainMatch then
        matchedMember.status = matchedMember.inInstance and "busy" or "online"
        matchedMember.activeChar = nil
        matchedMember.activeClass = nil
        matchedMember.unverifiedAlt = false
        if info.activeClass and info.activeClass ~= "UNKNOWN" then
            matchedMember.classFile = info.activeClass
        end
        if prevStatus == "alt_online" or prevStatus == "waiting" or prevStatus == "offline" then
            QR.Compat.Print(string.format("|cFF38D36E%s|r%s 大号已上线就位（第 %d 队）！",
                matchedMember.name,
                (matchedMember.alias ~= "" and ("(" .. matchedMember.alias .. ")") or ""),
                matchedMember.group or 1))
        end
    else
        matchedMember.status = "alt_online"
        matchedMember.activeChar = sender
        matchedMember.activeClass = info.activeClass or "UNKNOWN"
        matchedMember.unverifiedAlt = not isTrustedAlt
        if isTrustedAlt then
            QR.Identity:UpsertDirectoryMember(self.raid.teamId, matchedKey, matchedMember.alias, { sender }, matchedMember.classFile, matchedMember.role)
        end
        if prevStatus ~= "alt_online" then
            QR.Compat.Print(string.format("|cFF38B6FF%s|r%s 已通过小号 [%s] 虚拟报到（第 %d 队）%s",
                matchedMember.name,
                (matchedMember.alias ~= "" and ("(" .. matchedMember.alias .. ")") or ""),
                QR.Compat.DisplayName(sender),
                matchedMember.group or 1,
                matchedMember.unverifiedAlt and " |cFFF08A38[陌生小号·请确认]|r" or ""))
        end
    end

    self.raid.rev = self.raid.rev + 1
    self:Persist()

    -- Push full snapshot directly to sender (whether main OR alt!) so their RaidHUD lights up immediately!
    self:SendSnapshotTo(sender)
    QR.Comm:BroadcastToMembers(self.raid.members, "DELTA", {
        self.raid.id, tostring(self.raid.rev), "ADD", QR.Protocol.EncodeMember(matchedMember)
    }, "NORMAL", sender)

    -- Notify launch console if main just became ready!
    if isMainMatch and QR.Bridge and QR.Bridge.OnMemberMainReady then
        QR.Bridge:OnMemberMainReady(matchedKey)
    end
    QR.Events:Emit("STATE_CHANGED", isMainMatch and "MAIN_ONLINE" or "ALT_ONLINE")
    return true
end

-- ==================== READY CHECK, ANNOUNCE & INVITE RESPONSE ====================

function QR.State:StartReadyCheck(note)
    if not self.raid or not self:IsLeader() then return false end
    note = QR.Compat.Trim(note or "")
    if note == "" then note = "即将开组，请确认你在电脑前！" end
    local me = QR.Compat.GetPlayerFullName()
    for k, m in pairs(self.raid.members) do
        m.readyState = QR.Compat.SamePlayer(k, me) and "ready" or nil
    end
    self.activeReadyCheck = { startedAt = QR.Compat.Now(), duration = 30, note = note }
    self.raid.rev = self.raid.rev + 1
    QR.Comm:BroadcastToMembers(self.raid.members, "RC_START", { self.raid.id, "30", note }, "HIGH")
    QR.Compat.Print("已发起虚拟就位确认（已同时发送至大号与当前在线小号）。")
    QR.Events:Emit("STATE_CHANGED", "RC_START")
    return true
end

function QR.State:RespondReadyCheck(answer)
    if not self.raid then return end
    local me = self:GetMyMember()
    if me then me.readyState = answer end
    if not self:IsLeader() then
        QR.Comm:SendWhisper(self.raid.leader, "RC_ANS", { self.raid.id, answer }, "HIGH")
    end
    QR.Events:Emit("STATE_CHANGED", "RC_ANS")
end

function QR.State:BroadcastAnnouncement(text)
    if not self.raid or not self:IsLeader() then return false end
    text = QR.Compat.Trim(text or "")
    if text == "" then return false end
    QR.Comm:BroadcastToMembers(self.raid.members, "ANNOUNCE", { self.raid.id, text }, "HIGH")
    QR.Events:Emit("ANNOUNCE_RECEIVED", QR.Compat.DisplayName(self.raid.leader), text)
    return true
end

function QR.State:RespondToIncomingInvite(accept, blockLeader)
    local inv = self.incomingInvite
    if not inv then return end
    self.incomingInvite = nil

    if blockLeader then
        self.db.blockedLeaders[inv.leader] = true
    end
    if not accept then
        QR.Comm:SendWhisper(inv.leader, "INV_RES", { inv.raidId, "0" }, "HIGH")
        QR.Compat.Print("已拒绝来自 " .. QR.Compat.DisplayName(inv.leader) .. " 的虚拟活动邀请。")
        QR.Events:Emit("STATE_CHANGED", "DECLINE")
        return
    end

    if self.raid and self.raid.id ~= inv.raidId then
        self:LeaveRaid()
    end

    local me = QR.Compat.GetPlayerFullName()
    local cls = QR.Compat.GetPlayerClass()
    local role = QR.Compat.GuessDefaultRole(cls)
    local zone = QR.Compat.GetPlayerZone()
    local inParty = QR.Compat.IsInRealPartyOnly() and "1" or "0"
    local inInst = select(1, QR.Compat.IsInRestrictedInstance()) and "1" or "0"
    local alias = QR.Identity:GetAlias()
    local myCharsCSV = QR.Identity:GetMyCharsCSV(8)
    local schedKey = (inv.scheduledChar and inv.scheduledChar ~= "") and QR.Compat.NormalizeName(inv.scheduledChar) or me
    local isAlt = not QR.Compat.SamePlayer(schedKey, me)
    local level, xpPct, hpPct, dead, inCombat = QR.Compat.GetPlayerTelemetry()

    self.isDemoMode = false
    self.chatLog = {}
    self.seenMsgIds = {}
    self.raid = {
        id = inv.raidId,
        rev = 0,
        title = inv.title,
        size = QR.VALID_SIZES[inv.size] and inv.size or 40,
        startTime = inv.startTime,
        leader = inv.leader,
        teamId = (inv.teamId and inv.teamId ~= "") and inv.teamId or nil,
        members = {
            [inv.leader] = {
                key = inv.leader,
                name = QR.Compat.DisplayName(inv.leader),
                classFile = inv.leaderClass or "WARRIOR",
                role = "TANK",
                group = 1,
                slot = 1,
                status = "online",
                zone = inv.size == 5 and "队长" or "团长",
                lastSeen = QR.Compat.Now(),
            },
            [schedKey] = {
                key = schedKey,
                name = QR.Compat.DisplayName(schedKey),
                alias = alias,
                classFile = isAlt and "UNKNOWN" or cls,
                role = role,
                group = inv.subgroup or 1,
                slot = 1,
                status = isAlt and "alt_online" or "online",
                activeChar = isAlt and me or nil,
                activeClass = isAlt and cls or nil,
                inParty = (inParty == "1"),
                inInstance = (inInst == "1"),
                zone = zone,
                level = level,
                xpPct = xpPct,
                hpPct = hpPct,
                dead = dead,
                inCombat = inCombat,
                lastSeen = QR.Compat.Now(),
            },
        },
    }
    self:Persist()

    QR.Comm:SendWhisper(inv.leader, "INV_RES", {
        inv.raidId, "1", cls, role, zone, inParty, inInst, alias, me, cls, myCharsCSV, schedKey
    }, "HIGH")
    QR.Compat.PlaySound("IG_PLAYER_INVITE")
    if self:IsPartyMode() then
        QR.Compat.Print(string.format("已加入虚拟小队 [%s]，可用 /q 聊天、按 M 看队友位置，不进真队不卡任务！", inv.title))
    else
        QR.Compat.Print(string.format("已加入虚拟活动 [%s]（第 %d 队%s），做任务/玩小号互不干扰！",
            inv.title, inv.subgroup or 1, isAlt and (" · 小号报到 -> 大号:" .. QR.Compat.DisplayName(schedKey)) or ""))
    end
    QR.Events:Emit("STATE_CHANGED", "JOIN")
end

-- ==================== SYNC & HEARTBEAT ====================

function QR.State:SendSnapshotTo(targetKey)
    if not self.raid or not self:IsLeader() then return end
    local encodedMembers = QR.Protocol.EncodeMemberList(self.raid.members)
    QR.Comm:SendWhisper(targetKey, "SNAP", {
        self.raid.id,
        tostring(self.raid.rev),
        self.raid.title,
        tostring(self.raid.size),
        self.raid.startTime,
        self.raid.leader,
        self.raid.teamId or "",
        encodedMembers,
    }, "BULK")
end

function QR.State:BroadcastSnapshotAll()
    if not self.raid or not self:IsLeader() then return end
    local encodedMembers = QR.Protocol.EncodeMemberList(self.raid.members)
    QR.Comm:BroadcastToMembers(self.raid.members, "SNAP", {
        self.raid.id,
        tostring(self.raid.rev),
        self.raid.title,
        tostring(self.raid.size),
        self.raid.startTime,
        self.raid.leader,
        self.raid.teamId or "",
        encodedMembers,
    }, "BULK")
end

function QR.State:BroadcastDelta(op, payloadFields)
    if not self.raid or not self:IsLeader() then return end
    local fields = { self.raid.id, tostring(self.raid.rev), op }
    if payloadFields then
        for i = 1, #payloadFields do fields[#fields + 1] = payloadFields[i] end
    end
    QR.Comm:BroadcastToMembers(self.raid.members, "DELTA", fields, "NORMAL")
end

function QR.State:SendHeartbeat(customStatusTag)
    if not self.raid or self.isDemoMode then return end
    if customStatusTag then self.myStatusTag = customStatusTag end

    local zone = QR.Compat.GetPlayerZone()
    if self.myStatusTag and self.myStatusTag ~= "" then
        zone = zone .. " · " .. self.myStatusTag
    end
    local inParty = QR.Compat.IsInRealPartyOnly()
    local inInst = select(1, QR.Compat.IsInRestrictedInstance())
    local isAFK = QR.Compat.IsPlayerAFK()
    local curChar = QR.Compat.GetPlayerFullName()
    local curCls = QR.Compat.GetPlayerClass()
    local alias = QR.Identity:GetAlias()
    local level, xpPct, hpPct, dead, inCombat = QR.Compat.GetPlayerTelemetry()
    local sharePos = self.db and self.db.settings and self.db.settings.shareMapPosition ~= false
    local mapID, mapX, mapY = nil, nil, nil
    if sharePos and not inInst then
        mapID, mapX, mapY = QR.Compat.GetPlayerMapPosition()
    end

    local me = self:GetMyMember()
    if me then
        local isAlt = not QR.Compat.SamePlayer(me.key, curChar)
        me.zone = zone
        me.alias = alias
        me.inParty = inParty
        me.inInstance = inInst
        me.isAFK = isAFK
        me.activeChar = isAlt and curChar or nil
        me.activeClass = isAlt and curCls or nil
        me.status = isAlt and "alt_online" or ((inInst or isAFK) and "busy" or "online")
        me.mapID = mapID
        me.mapX = mapX
        me.mapY = mapY
        me.level = level
        me.xpPct = xpPct
        me.hpPct = hpPct
        me.dead = dead
        me.inCombat = inCombat
        me.lastSeen = QR.Compat.Now()
    end

    local midStr = (mapID and mapX and mapY) and tostring(math.floor(mapID)) or "0"
    local mxStr = (mapID and mapX and mapY) and tostring(math.max(0, math.min(999, math.floor(mapX * 999 + 0.5)))) or "0"
    local myStr = (mapID and mapX and mapY) and tostring(math.max(0, math.min(999, math.floor(mapY * 999 + 0.5)))) or "0"

    if self:IsLeader() then
        if me then
            self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(me) })
        end
        QR.Events:Emit("STATE_CHANGED", "HB_SELF")
        QR.Events:Emit("MAP_POSITIONS_UPDATED")
    else
        QR.Comm:SendWhisper(self.raid.leader, "HB", {
            self.raid.id,
            tostring(self.raid.rev or 0),
            zone,
            inParty and "1" or "0",
            inInst and "1" or "0",
            isAFK and "1" or "0",
            curChar,
            curCls,
            alias,
            midStr,
            mxStr,
            myStr,
            tostring(level),
            tostring(xpPct),
            tostring(hpPct),
            dead and "1" or "0",
            inCombat and "1" or "0",
        }, "NORMAL")
    end
end

-- ==================== UNIFIED /q VIRTUAL GROUP CHAT & LIVE EVENTS ====================

function QR.State:PrintGroupChat(senderKey, alias, classFile, text, isEvent)
    local prefix = self:IsPartyMode() and "|cFF52D1FF[虚拟小队]|r " or "|cFFFFD100[虚拟团聊]|r "
    local out
    if isEvent then
        out = prefix .. tostring(text or "")
    else
        local disp = QR.Compat.DisplayName(senderKey or "")
        local nameTag = QR.Compat.ColorizeName(disp, classFile)
        if alias and alias ~= "" and alias ~= disp then
            nameTag = nameTag .. "|cFF8A96A8(" .. alias .. ")|r"
        end
        out = prefix .. nameTag .. ": " .. tostring(text or "")
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(out)
    elseif print then
        print(out)
    end
end

function QR.State:PushChatLog(senderKey, alias, classFile, text, isEvent)
    self.chatLog[#self.chatLog + 1] = {
        ts = QR.Compat.Epoch(),
        sender = senderKey,
        alias = alias or "",
        classFile = classFile or "UNKNOWN",
        text = text or "",
        isEvent = isEvent and true or false,
    }
    while #self.chatLog > 50 do
        table.remove(self.chatLog, 1)
    end
    QR.Events:Emit("GROUP_CHAT", self.chatLog[#self.chatLog])
end

function QR.State:SendGroupChat(rawText)
    if not self.raid then
        QR.Compat.PrintError("你当前不在虚拟队伍中，输入 /qr 或右键同阵营玩家即可发起虚拟组队。")
        return false
    end
    local text = QR.Compat.Trim(rawText or "")
    if text == "" then return false end

    -- Quick coordinate shortcut: /q pos
    local low = text:lower()
    if low == "pos" or text == "坐标" or text == "位置" then
        local mapID, mx, my = QR.Compat.GetPlayerMapPosition()
        local zName = (mapID and QR.Compat.GetMapName(mapID)) or QR.Compat.GetPlayerZone()
        if mx and my then
            text = string.format("我在 [%s (%.1f, %.1f)]", zName, mx * 100, my * 100)
        else
            text = string.format("我在 [%s]", zName)
        end
    end
    if #text > 190 then text = text:sub(1, 190) end

    local me = QR.Compat.GetPlayerFullName()
    local alias = QR.Identity:GetAlias()
    local cls = QR.Compat.GetPlayerClass()
    self._chatSeq = (self._chatSeq or 0) + 1
    local msgId = string.format("%s_%d_%d", me, QR.Compat.Epoch() % 100000, self._chatSeq)
    self.seenMsgIds[msgId] = true

    self:PrintGroupChat(me, alias, cls, text, false)
    self:PushChatLog(me, alias, cls, text, false)

    if self.isDemoMode then return true end
    local payload = { self.raid.id, msgId, me, alias, cls, text }
    if self:IsLeader() then
        QR.Comm:BroadcastToMembers(self.raid.members, "GCHAT", payload, "HIGH")
    else
        QR.Comm:SendWhisper(self.raid.leader, "GCHAT", payload, "HIGH")
    end
    return true
end

function QR.State:FormatGroupEventText(senderKey, alias, classFile, kind, extra1, extra2)
    local disp = QR.Compat.DisplayName(senderKey or "")
    local label = QR.Compat.ColorizeName((alias and alias ~= "" and alias ~= disp) and (alias .. "(" .. disp .. ")") or disp, classFile)
    if kind == "LVL" then
        return string.format("|cFF38D36E[升级]|r 恭喜 %s 升到了 |cFFFFD100Lv.%s|r！", label, tostring(extra1 or "?"))
    elseif kind == "DEAD" then
        local where = (extra2 and extra2 ~= "") and (tostring(extra1 or "") .. " (" .. tostring(extra2) .. ")") or tostring(extra1 or "野外")
        return string.format("|cFFFF5555[求救]|r %s 在 |cFFFFC386%s|r 阵亡了！", label, where)
    end
    return label .. " " .. tostring(extra1 or "")
end

function QR.State:SendGroupEvent(kind, extra1, extra2)
    if not self.raid then return end
    if self.db and self.db.settings and self.db.settings.announceGroupEvents == false then return end

    local me = QR.Compat.GetPlayerFullName()
    local alias = QR.Identity:GetAlias()
    local cls = QR.Compat.GetPlayerClass()
    self._chatSeq = (self._chatSeq or 0) + 1
    local msgId = string.format("E_%s_%d_%d", me, QR.Compat.Epoch() % 100000, self._chatSeq)
    self.seenMsgIds[msgId] = true

    local formatted = self:FormatGroupEventText(me, alias, cls, kind, extra1, extra2)
    self:PrintGroupChat(me, alias, cls, formatted, true)
    self:PushChatLog(me, alias, cls, formatted, true)

    if self.isDemoMode then return end
    local payload = { self.raid.id, msgId, me, alias, cls, kind, extra1 or "", extra2 or "" }
    if self:IsLeader() then
        QR.Comm:BroadcastToMembers(self.raid.members, "GEVENT", payload, "HIGH")
    else
        QR.Comm:SendWhisper(self.raid.leader, "GEVENT", payload, "HIGH")
    end
end

function QR.State:OnPlayerLevelUp(newLevel)
    if not self.raid or self.isDemoMode then return end
    local lv = tonumber(newLevel) or (UnitLevel and UnitLevel("player")) or 1
    local me = self:GetMyMember()
    if me then
        me.level = lv
        me.xpPct = 0
    end
    self:SendGroupEvent("LVL", tostring(lv), "")
    self:SendHeartbeat()
end

function QR.State:OnPlayerDead()
    if not self.raid or self.isDemoMode then return end
    local me = self:GetMyMember()
    if me then
        me.dead = true
        me.hpPct = 0
        me.inCombat = false
    end
    local mapID, mx, my = QR.Compat.GetPlayerMapPosition()
    local zName = (mapID and QR.Compat.GetMapName(mapID)) or QR.Compat.GetPlayerZone()
    local coordStr = (mx and my) and string.format("%.1f, %.1f", mx * 100, my * 100) or ""
    self:SendGroupEvent("DEAD", zName, coordStr)
    self:SendHeartbeat()
    self:ReportLocationIfChanged(true)
end

function QR.State:OnPlayerAliveOrCombatChanged()
    if not self.raid or self.isDemoMode then return end
    local me = self:GetMyMember()
    local wasDead = me and me.dead or false
    local _, _, _, dead = QR.Compat.GetPlayerTelemetry()
    local now = QR.Compat.Now()
    if dead == wasDead and (now - (self._lastTelemSentAt or 0)) < 1.5 then
        return
    end
    self._lastTelemSentAt = now
    self:SendHeartbeat()
end

-- Lightweight change-gated position sync (only sends when moved >0.8% or map changed!)
function QR.State:ReportLocationIfChanged(force)
    if not self.raid or self.isDemoMode or self.raid.pendingJoin then return end
    local sharePos = self.db and self.db.settings and self.db.settings.shareMapPosition ~= false
    local mapID, mapX, mapY = nil, nil, nil
    if sharePos then
        mapID, mapX, mapY = QR.Compat.GetPlayerMapPosition()
    end
    local mid = (mapID and mapX and mapY) and math.floor(mapID) or 0
    local xi = (mid > 0) and math.max(0, math.min(999, math.floor(mapX * 999 + 0.5))) or 0
    local yi = (mid > 0) and math.max(0, math.min(999, math.floor(mapY * 999 + 0.5))) or 0

    local now = QR.Compat.Now()
    local changed = force
        or (mid ~= (self._lastLocMap or -1))
        or (math.abs(xi - (self._lastLocX or -999)) >= 8)
        or (math.abs(yi - (self._lastLocY or -999)) >= 8)
    if not changed and (now - (self._lastLocSentAt or 0)) < 45 then
        return
    end

    self._lastLocMap = mid
    self._lastLocX = xi
    self._lastLocY = yi
    self._lastLocSentAt = now

    local me = self:GetMyMember()
    if me then
        me.mapID = mid > 0 and mid or nil
        me.mapX = mid > 0 and (xi / 999) or nil
        me.mapY = mid > 0 and (yi / 999) or nil
        me._locDirty = true
    end

    if not self:IsLeader() then
        QR.Comm:SendWhisper(self.raid.leader, "LOC", {
            self.raid.id,
            tostring(mid),
            tostring(xi),
            tostring(yi),
        }, "NORMAL")
    end
end

function QR.State:FlushLocationBroadcast()
    if not self.raid or not self:IsLeader() or self.isDemoMode then return end
    local dirty = {}
    for _, m in pairs(self.raid.members) do
        if m._locDirty then
            dirty[#dirty + 1] = { key = m.key, mapID = m.mapID, mapX = m.mapX, mapY = m.mapY }
            m._locDirty = false
        end
    end
    if #dirty == 0 then return end
    local payload = QR.Protocol.EncodeLocBatch(dirty)
    if payload ~= "" then
        QR.Comm:BroadcastToMembers(self.raid.members, "LOCB", { self.raid.id, payload }, "BULK")
    end
    QR.Events:Emit("MAP_POSITIONS_UPDATED")
end

-- Called when member logs in on ANY character (main OR alt) while having a saved active raid!
function QR.State:SendActivityHelloOnLogin()
    if not self.raid or self:IsLeader() or self.isDemoMode then return end
    if self.raid.pendingJoin and self.raid.joinKey then
        self:SendJoinCodePacket()
        return
    end
    local curChar = QR.Compat.GetPlayerFullName()
    local curCls = QR.Compat.GetPlayerClass()
    local me = self:GetMyMember()
    local schedKey = me and me.key or ""
    local jt = self.raid.teamId and self.db.joinedTeams[self.raid.teamId] or nil

    QR.Comm:SendWhisper(self.raid.leader, "ACT_HELLO", {
        self.raid.id,
        self.raid.teamId or "",
        jt and jt.joinKey or "",
        QR.Identity:GetAlias(),
        schedKey,
        curChar,
        curCls,
        QR.Compat.GetPlayerZone(),
        QR.Compat.IsInRealPartyOnly() and "1" or "0",
        select(1, QR.Compat.IsInRestrictedInstance()) and "1" or "0",
        QR.Identity:GetMyCharsCSV(8),
        self.raid.joinKey or "",
    }, "HIGH", true)
end

function QR.State:RequestSnapshotFromLeader()
    if not self.raid or self:IsLeader() or self.isDemoMode then return end
    self:SendActivityHelloOnLogin()
end

function QR.State:OnPlayerLogout()
    if not self.raid or self.isDemoMode then return end
    self:Persist()
    if not self:IsLeader() then
        local pkt = QR.Protocol.Packetize(QR.Protocol.Encode("OFF", { self.raid.id }))[1]
        QR.Compat.SendAddonMessage(QR.Protocol.PREFIX, pkt, "WHISPER", self.raid.leader)
    end
end

function QR.State:OnWhisperTargetOffline(targetKey)
    for pk, entry in pairs(self.pendingInvites) do
        if QR.Compat.SamePlayer(pk, targetKey) then
            entry.offline = true
            entry.noAddon = true
            QR.Events:Emit("PENDING_CHANGED")
        end
    end
    if self.raid and self:IsLeader() then
        local k, m = self:FindMember(targetKey)
        if m and m.status ~= "offline" and m.status ~= "waiting" and m.status ~= "noaddon" then
            -- Only mark offline if the offline target matches their active character!
            if (m.status == "alt_online" and m.activeChar and QR.Compat.SamePlayer(m.activeChar, targetKey))
                or (m.status ~= "alt_online" and QR.Compat.SamePlayer(k, targetKey)) then
                m.status = "offline"
                m.activeChar = nil
                m.activeClass = nil
                m.mapID = nil
                m.mapX = nil
                m.mapY = nil
                m.zone = "已离线"
                self.raid.rev = self.raid.rev + 1
                self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
                QR.Events:Emit("STATE_CHANGED", "OFFLINE")
                QR.Events:Emit("MAP_POSITIONS_UPDATED")
            end
        end
    end
end

function QR.State:EvaluatePresence()
    if not self.raid or not self:IsLeader() or self.isDemoMode then return end
    local now = QR.Compat.Now()
    local me = QR.Compat.GetPlayerFullName()
    local changed = false
    for k, m in pairs(self.raid.members) do
        if not QR.Compat.SamePlayer(k, me)
            and m.status ~= "noaddon"
            and m.status ~= "waiting" then
            local age = now - (m.lastSeen or now)
            local newStatus = m.status
            if age > 150 then
                newStatus = "offline"
                m.activeChar = nil
                m.activeClass = nil
            elseif m.status ~= "alt_online" and (age > 75 or m.inInstance or m.isAFK) then
                newStatus = "busy"
            end
            if newStatus ~= m.status then
                m.status = newStatus
                changed = true
                self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
            end
        end
    end
    if changed then
        self.raid.rev = self.raid.rev + 1
        self:Persist()
        QR.Events:Emit("STATE_CHANGED", "PRESENCE")
    end
end

function QR.State:StartTickers()
    self._hbTicker = QR.Compat.NewTicker(40, function()
        if self.raid and not self.isDemoMode then
            if self.raid.pendingJoin and not self:IsLeader() then
                self:SendJoinCodePacket()
            else
                self:SendHeartbeat()
            end
        end
    end)
    self._presenceTicker = QR.Compat.NewTicker(15, function()
        self:EvaluatePresence()
    end)
    -- Lightweight World Map coordinate sync ticker (change-gated: 0 packets when idle!)
    self._locTicker = QR.Compat.NewTicker(10, function()
        if self.raid and not self.isDemoMode then
            self:ReportLocationIfChanged(false)
            if self:IsLeader() then
                self:FlushLocationBroadcast()
            end
        end
    end)
end

-- ==================== PROTOCOL HANDLERS ====================

function QR.State:RegisterProtocolHandlers()
    -- Member receives INV (either manual RL invite or idle scanner auto-discovery!)
    QR.Comm:RegisterHandler("INV", function(sender, f)
        if self.db.blockedLeaders[sender] then return end
        local raidId = f[1]
        local title = f[2] or "虚拟活动"
        local size = tonumber(f[3]) or 40
        local startTime = f[4] or "22:00"
        local subgroup = tonumber(f[5]) or 1
        local memberCount = tonumber(f[6]) or 1
        local onlineCount = tonumber(f[7]) or 1
        local leaderClass = f[8] or "WARRIOR"
        local teamId = f[9] or ""
        local teamName = f[10] or ""
        local scheduledChar = f[11] or ""
        local alias = f[12] or ""

        -- Ignore duplicate scanner probes if we are ALREADY in this exact raid!
        if self.raid and self.raid.id == raidId and QR.Compat.SamePlayer(self.raid.leader, sender) then
            self:SendActivityHelloOnLogin()
            return
        end

        local isTrustedTeam = (teamId ~= "" and self.db.joinedTeams[teamId] ~= nil)
        local isMutualFollow = (QR.Follows and QR.Follows:IsMutualFollow(sender)) and true or false
        if not isTrustedTeam and not isMutualFollow and not self.db.settings.allowStrangers and not QR.Compat.IsGuildOrFriend(sender) then
            return
        end

        local me = QR.Compat.GetPlayerFullName()
        local cls = QR.Compat.GetPlayerClass()
        QR.Comm:SendWhisper(sender, "INV_ACK", {
            raidId, QR.Version, me, cls, QR.Identity:GetAlias(), QR.Identity:GetMyCharsCSV(8)
        }, "HIGH")

        local inv = {
            leader = sender,
            raidId = raidId,
            title = title,
            size = size,
            startTime = startTime,
            subgroup = subgroup,
            memberCount = memberCount,
            onlineCount = onlineCount,
            leaderClass = leaderClass,
            teamId = teamId,
            teamName = teamName,
            scheduledChar = scheduledChar,
            alias = alias,
            isTrustedTeam = isTrustedTeam,
            isMutualFollow = isMutualFollow,
            receivedAt = QR.Compat.Now(),
        }
        self.incomingInvite = inv

        -- Auto-join if bound permanent team (when enabled) OR mutual follow (when explicitly enabled by user)
        if not self.raid and (
            (isTrustedTeam and self.db.settings.autoJoinBoundTeam)
            or (isMutualFollow and self.db.settings.autoJoinMutualFollow)
        ) then
            self:RespondToIncomingInvite(true, false)
            return
        end

        QR.Compat.PlaySound("IG_PLAYER_INVITE")
        QR.Events:Emit("INVITE_RECEIVED", inv)
    end)

    -- RL receives instant INV_ACK
    QR.Comm:RegisterHandler("INV_ACK", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        for pk, entry in pairs(self.pendingInvites) do
            if QR.Compat.SamePlayer(pk, sender) then
                entry.acked = true
                entry.noAddon = false
                if f[5] and f[5] ~= "" then entry.alias = f[5] end
                QR.Events:Emit("PENDING_CHANGED")
                break
            end
        end
    end)

    -- RL receives Accept / Decline (supports both main and alt accepting!)
    QR.Comm:RegisterHandler("INV_RES", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        local accepted = (f[2] == "1")
        local pendingKey, entry = nil, nil
        for pk, e in pairs(self.pendingInvites) do
            if QR.Compat.SamePlayer(pk, sender) then pendingKey, entry = pk, e; break end
        end
        if pendingKey then self.pendingInvites[pendingKey] = nil end
        QR.Events:Emit("PENDING_CHANGED")

        local disp = QR.Compat.DisplayName(sender)
        if not accepted then
            QR.Compat.Print(disp .. " 拒绝了虚拟活动邀请。")
            return
        end

        local cls = f[3] or (entry and entry.classFile) or "UNKNOWN"
        local role = (f[4] and QR.ROLES[f[4]]) and f[4] or (entry and entry.role) or "DPS"
        local zone = f[5] or "在线"
        local inParty = (f[6] == "1")
        local inInst = (f[7] == "1")
        local alias = f[8] or (entry and entry.alias) or ""
        local activeClass = f[10] or cls
        local reportedChars = QR.Protocol.Split(f[11] or "", ",")
        local schedChar = (f[12] and f[12] ~= "") and QR.Compat.NormalizeName(f[12]) or sender

        -- If this player already occupies a scheduled slot (e.g. imported from QuickRaid or scanned on alt!), update via HandleMemberHello!
        if self:FindMember(schedChar) or self:FindMember(sender) then
            self:HandleMemberHello(sender, {
                verifiedTeam = true,
                alias = alias,
                scheduledChar = schedChar,
                activeChar = sender,
                activeClass = activeClass,
                zone = zone,
                inParty = inParty,
                inInstance = inInst,
                reportedChars = reportedChars,
            })
            return
        end

        local prefGroup = entry and entry.group or nil
        local g, s = self:FindFirstFreeSlot(prefGroup)
        if not g then
            QR.Compat.Print("虚拟活动已满，无法加入 " .. disp)
            return
        end

        local isAlt = not QR.Compat.SamePlayer(schedChar, sender)
        local m = {
            key = schedChar,
            name = QR.Compat.DisplayName(schedChar),
            alias = alias,
            classFile = isAlt and "UNKNOWN" or cls,
            role = role,
            group = g,
            slot = s,
            status = isAlt and "alt_online" or (inInst and "busy" or "online"),
            activeChar = isAlt and sender or nil,
            activeClass = isAlt and activeClass or nil,
            inParty = inParty,
            inInstance = inInst,
            isAFK = false,
            zone = zone,
            knownAlts = reportedChars,
            lastSeen = QR.Compat.Now(),
        }
        self.raid.members[schedChar] = m
        self.raid.rev = self.raid.rev + 1
        QR.Identity:UpsertDirectoryMember(self.raid.teamId, schedChar, alias, reportedChars, m.classFile, role)
        self:Persist()

        self:SendSnapshotTo(sender)
        QR.Comm:BroadcastToMembers(self.raid.members, "DELTA", {
            self.raid.id, tostring(self.raid.rev), "ADD", QR.Protocol.EncodeMember(m)
        }, "NORMAL", sender)

        QR.Compat.Print(string.format("%s%s 已加入虚拟活动（第 %d 队）。",
            QR.Compat.ColorizeName(m.name, m.classFile),
            alias ~= "" and ("(" .. alias .. ")") or "", g))
        QR.Events:Emit("STATE_CHANGED", "JOIN_MEMBER")
    end)

    -- RL receives self-service JOIN_CODE from member pasting QRA1:... activity code!
    QR.Comm:RegisterHandler("JOIN_CODE", function(sender, f)
        local raidId, joinKey = f[1], f[2]
        if not self.raid or not self:IsLeader() or self.raid.id ~= raidId then
            QR.Comm:SendWhisper(sender, "JOIN_ERR", { raidId or "", "NOT_FOUND", "团长当前未开启该活动或活动已结束" }, "HIGH")
            return
        end
        if not self.raid.joinKey or self.raid.joinKey ~= joinKey then
            return -- Invalid passcode -> silently ignore spoof
        end

        local role = (f[3] and QR.ROLES[f[3]]) and f[3] or "DPS"
        local schedChar = (f[4] and f[4] ~= "") and QR.Compat.NormalizeName(f[4]) or sender
        local activeClass = f[6] or "UNKNOWN"
        local alias = f[7] or ""
        local zone = f[8] or "在线"
        local inParty = (f[9] == "1")
        local inInst = (f[10] == "1")
        local reportedChars = QR.Protocol.Split(f[11] or "", ",")

        -- Already in roster? Reconnect & refresh cleanly!
        local existKey, existM = self:FindMember(schedChar)
        if not existM then existKey, existM = self:FindMember(sender) end
        if existM then
            existM.role = role
            self:HandleMemberHello(sender, {
                verifiedTeam = true,
                alias = alias,
                scheduledChar = existKey,
                activeChar = sender,
                activeClass = activeClass,
                zone = zone,
                inParty = inParty,
                inInstance = inInst,
                reportedChars = reportedChars,
            })
            return
        end

        -- Check capacity
        local total = self:GetMemberCount()
        if total >= self.raid.size then
            QR.Comm:SendWhisper(sender, "JOIN_ERR", { raidId, "FULL", string.format("该活动人数已满 (%d/%d)", total, self.raid.size) }, "HIGH")
            return
        end

        local g, s = self:FindFirstFreeSlotForRole(role)
        if not g then
            QR.Comm:SendWhisper(sender, "JOIN_ERR", { raidId, "FULL", "该活动暂无空位" }, "HIGH")
            return
        end

        local isAlt = not QR.Compat.SamePlayer(schedChar, sender)
        local m = {
            key = schedChar,
            name = QR.Compat.DisplayName(schedChar),
            alias = alias,
            classFile = isAlt and "UNKNOWN" or activeClass,
            role = role,
            group = g,
            slot = s,
            status = isAlt and "alt_online" or (inInst and "busy" or "online"),
            activeChar = isAlt and sender or nil,
            activeClass = isAlt and activeClass or nil,
            inParty = inParty,
            inInstance = inInst,
            isAFK = false,
            unverifiedAlt = false,
            zone = zone,
            knownAlts = reportedChars,
            lastSeen = QR.Compat.Now(),
        }
        self.raid.members[schedChar] = m
        self.raid.rev = self.raid.rev + 1
        QR.Identity:UpsertDirectoryMember(self.raid.teamId, schedChar, alias, reportedChars, m.classFile, role)
        self:Persist()

        self:SendSnapshotTo(sender)
        QR.Comm:BroadcastToMembers(self.raid.members, "DELTA", {
            self.raid.id, tostring(self.raid.rev), "ADD", QR.Protocol.EncodeMember(m)
        }, "NORMAL", sender)

        local roleLabel = (QR.ROLES[role] and QR.ROLES[role].label) or "输出"
        QR.Compat.Print(string.format("|cFF38D36E%s|r%s 凭活动码自助加入（第 %d 队 · %s%s）！",
            m.name,
            alias ~= "" and ("(" .. alias .. ")") or "",
            g, roleLabel,
            isAlt and (" · 正玩小号:" .. QR.Compat.DisplayName(sender)) or ""))
        QR.Events:Emit("STATE_CHANGED", "JOIN_CODE")
    end)

    -- Member receives JOIN_ERR if raid ended or is full
    QR.Comm:RegisterHandler("JOIN_ERR", function(sender, f)
        if not self.raid or not self.raid.pendingJoin then return end
        if f[1] ~= "" and f[1] ~= self.raid.id then return end
        if not QR.Compat.SamePlayer(sender, self.raid.leader) then return end
        self.raid = nil
        self:Persist()
        QR.Compat.PrintError("加入活动失败：" .. tostring(f[3] or "活动不可用"))
        QR.Events:Emit("STATE_CHANGED", "JOIN_ERR")
    end)

    -- RL receives ACT_HELLO from returning main OR newly logged-in alt!
    QR.Comm:RegisterHandler("ACT_HELLO", function(sender, f)
        if not self.raid or not self:IsLeader() then return end
        local raidId, teamId, joinKey = f[1], f[2], f[3]
        if raidId ~= self.raid.id then return end
        local actJoinKey = f[12] or ""
        local verifiedTeam = false
        if teamId ~= "" and self.db.ownedTeams[teamId] and self.db.ownedTeams[teamId].joinKey == joinKey then
            verifiedTeam = true
        elseif self.raid.joinKey and actJoinKey ~= "" and actJoinKey == self.raid.joinKey then
            verifiedTeam = true
        end
        self:HandleMemberHello(sender, {
            teamId = teamId,
            verifiedTeam = verifiedTeam,
            alias = f[4] or "",
            scheduledChar = f[5] or "",
            activeChar = sender,
            activeClass = f[7] or "UNKNOWN",
            zone = f[8] or "在线",
            inParty = (f[9] == "1"),
            inInstance = (f[10] == "1"),
            reportedChars = QR.Protocol.Split(f[11] or "", ","),
        })
    end)

    -- Member receives SNAP
    QR.Comm:RegisterHandler("SNAP", function(sender, f)
        local raidId = f[1]
        local rev = tonumber(f[2]) or 1
        local title = f[3] or "虚拟活动"
        local size = tonumber(f[4]) or 40
        local startTime = f[5] or "22:00"
        local leader = f[6] or sender
        local teamId = (f[7] and f[7] ~= "") and f[7] or nil
        local members = QR.Protocol.DecodeMemberList(f[8] or "")

        local isTrustedTeam = teamId and self.db.joinedTeams[teamId] ~= nil
        if not isTrustedTeam then
            if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) then
                return
            end
        end

        local wasPendingJoin = (self.raid and self.raid.pendingJoin) and true or false
        local keepJoinKey = (self.raid and self.raid.joinKey) or nil

        self.raid = {
            id = raidId,
            rev = rev,
            title = title,
            size = QR.VALID_SIZES[size] and size or 40,
            startTime = startTime,
            leader = leader,
            teamId = teamId,
            joinKey = keepJoinKey,
            pendingJoin = false,
            members = members,
        }
        self.lastSyncAt = QR.Compat.Now()
        self:Persist()

        if wasPendingJoin then
            QR.Compat.PlaySound("IG_PLAYER_INVITE")
            local myM = self:GetMyMember()
            if self:IsPartyMode() then
                QR.Compat.Print(string.format("|cFF38D36E成功加入虚拟小队 [%s]|r，可用 /q 队聊、按 M 看队友位置！", title))
            else
                QR.Compat.Print(string.format("|cFF38D36E成功加入 [%s (%d人)]|r（你在第 %d 队 · 预定 %s 开组），现在可以安心做任务或玩小号！",
                    title, self.raid.size, (myM and myM.group) or 1, startTime))
            end
            QR.Events:Emit("JOIN_CODE_CONFIRMED", self.raid)
            self:SendHeartbeat()
        end
        QR.Events:Emit("STATE_CHANGED", "SNAP")
    end)

    -- Member receives DELTA
    QR.Comm:RegisterHandler("DELTA", function(sender, f)
        if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) then return end
        local raidId, rev, op = f[1], tonumber(f[2]) or 0, f[3]
        if raidId ~= self.raid.id then return end

        self.lastSyncAt = QR.Compat.Now()
        if op == "DISBAND" then
            self.raid = nil
            self:Persist()
            QR.Compat.Print("团长已结束本次虚拟活动。")
            QR.Events:Emit("STATE_CHANGED", "DISBAND")
            return
        elseif op == "KICK" then
            local myM = self:GetMyMember()
            if myM and QR.Compat.SamePlayer(f[4], myM.key) then
                self.raid = nil
                self:Persist()
                QR.Compat.Print("你已被移出本次虚拟活动。")
                QR.Events:Emit("STATE_CHANGED", "KICK")
                return
            end
        elseif op == "ADD" then
            local m = QR.Protocol.DecodeMember(f[4])
            if m then self.raid.members[m.key] = m end
        elseif op == "REM" then
            local k = self:FindMember(f[4])
            if k then self.raid.members[k] = nil end
        elseif op == "MOVE" then
            local _, m = self:FindMember(f[4])
            if m then
                m.group = tonumber(f[5]) or m.group
                m.slot = tonumber(f[6]) or m.slot
            end
        elseif op == "SWAP" then
            local _, m1 = self:FindMember(f[4])
            local _, m2 = self:FindMember(f[5])
            if m1 then m1.group = tonumber(f[6]) or m1.group; m1.slot = tonumber(f[7]) or m1.slot end
            if m2 then m2.group = tonumber(f[8]) or m2.group; m2.slot = tonumber(f[9]) or m2.slot end
        end

        if rev > (self.raid.rev or 0) + 1 then
            self:RequestSnapshotFromLeader()
        end
        self.raid.rev = math.max(self.raid.rev or 0, rev)
        self:Persist()
        QR.Events:Emit("STATE_CHANGED", "DELTA_" .. tostring(op))
    end)

    -- RL receives Heartbeat (from main OR active alt!)
    QR.Comm:RegisterHandler("HB", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        local memberRev = tonumber(f[2]) or 0
        local k, m = self:FindMember(sender)
        if not m then return end

        local zone = f[3] or m.zone
        local inParty = (f[4] == "1")
        local inInst = (f[5] == "1")
        local isAFK = (f[6] == "1")
        local curCls = f[8] or m.activeClass or m.classFile
        local alias = f[9] or ""
        local mid = tonumber(f[10]) or 0
        local xi = tonumber(f[11]) or 0
        local yi = tonumber(f[12]) or 0
        local level = tonumber(f[13])
        local xpPct = tonumber(f[14])
        local hpPct = tonumber(f[15])
        local hasDeadField = (f[16] ~= nil and f[16] ~= "")
        local dead = hasDeadField and (f[16] == "1") or m.dead
        local hasCombatField = (f[17] ~= nil and f[17] ~= "")
        local inCombat = hasCombatField and (f[17] == "1") or m.inCombat
        local isAlt = not QR.Compat.SamePlayer(k, sender)
        local newStatus = isAlt and "alt_online" or ((inInst or isAFK) and "busy" or "online")

        local deadChanged = (dead ~= m.dead)
        local telemChanged = (level ~= nil and level > 0 and level ~= m.level)
            or (xpPct ~= nil and xpPct ~= m.xpPct)
            or (hpPct ~= nil and hpPct ~= m.hpPct)
            or deadChanged
            or (inCombat ~= m.inCombat)

        local changed = (m.status ~= newStatus) or (m.zone ~= zone) or (m.inParty ~= inParty)
            or (m.inInstance ~= inInst) or (alias ~= "" and m.alias ~= alias) or telemChanged
        m.status = newStatus
        m.zone = zone
        m.inParty = inParty
        m.inInstance = inInst
        m.isAFK = isAFK
        if level and level > 0 then m.level = level end
        if xpPct ~= nil then m.xpPct = xpPct end
        if hpPct ~= nil then m.hpPct = hpPct end
        m.dead = dead
        m.inCombat = inCombat
        if alias ~= "" then m.alias = alias end
        if isAlt then
            m.activeChar = sender
            m.activeClass = curCls
        else
            m.activeChar = nil
            m.activeClass = nil
        end
        if f[10] ~= nil then
            if mid > 0 and not inInst then
                m.mapID = mid
                m.mapX = xi / 999
                m.mapY = yi / 999
                m._locDirty = true
            else
                m.mapID, m.mapX, m.mapY = nil, nil, nil
                m._locDirty = true
            end
        end
        m.lastSeen = QR.Compat.Now()

        if memberRev < self.raid.rev then self:SendSnapshotTo(sender) end
        if changed then
            self.raid.rev = self.raid.rev + 1
            self:Persist()
            self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
            QR.Events:Emit("STATE_CHANGED", "HB")
        end
        if f[10] ~= nil or deadChanged then
            QR.Events:Emit("MAP_POSITIONS_UPDATED")
        end
    end)

    -- Unified /q Virtual Group Chat (Star-relayed via leader for 5-man party AND 10-40 man raid!)
    QR.Comm:RegisterHandler("GCHAT", function(sender, f)
        if not self.raid or f[1] ~= self.raid.id then return end
        local msgId, originChar, alias, cls, text = f[2], f[3] or sender, f[4] or "", f[5] or "UNKNOWN", f[6] or ""
        if not msgId or msgId == "" or self.seenMsgIds[msgId] then return end
        if text == "" then return end

        if self:IsLeader() then
            -- Verify sender is a member of this virtual group before relaying
            local _, m = self:FindMember(sender)
            if not m then return end
            self.seenMsgIds[msgId] = true
            self:PrintGroupChat(originChar, alias, cls, text, false)
            self:PushChatLog(originChar, alias, cls, text, false)
            QR.Comm:BroadcastToMembers(self.raid.members, "GCHAT", { self.raid.id, msgId, originChar, alias, cls, text }, "HIGH", sender)
        else
            if not QR.Compat.SamePlayer(sender, self.raid.leader) then return end
            self.seenMsgIds[msgId] = true
            self:PrintGroupChat(originChar, alias, cls, text, false)
            self:PushChatLog(originChar, alias, cls, text, false)
        end
    end)

    -- Unified Group Events (Level-Up celebration & Death SOS coordinates)
    QR.Comm:RegisterHandler("GEVENT", function(sender, f)
        if not self.raid or f[1] ~= self.raid.id then return end
        local msgId, originChar, alias, cls, kind, e1, e2 = f[2], f[3] or sender, f[4] or "", f[5] or "UNKNOWN", f[6] or "", f[7] or "", f[8] or ""
        if not msgId or msgId == "" or self.seenMsgIds[msgId] then return end

        local formatted = self:FormatGroupEventText(originChar, alias, cls, kind, e1, e2)
        if self:IsLeader() then
            local _, m = self:FindMember(sender)
            if not m then return end
            self.seenMsgIds[msgId] = true
            if kind == "LVL" and tonumber(e1) then m.level = tonumber(e1); m.xpPct = 0 end
            if kind == "DEAD" then m.dead = true; m.hpPct = 0 end
            if self.db.settings.announceGroupEvents ~= false then
                self:PrintGroupChat(originChar, alias, cls, formatted, true)
                self:PushChatLog(originChar, alias, cls, formatted, true)
            end
            QR.Comm:BroadcastToMembers(self.raid.members, "GEVENT", { self.raid.id, msgId, originChar, alias, cls, kind, e1, e2 }, "HIGH", sender)
            QR.Events:Emit("STATE_CHANGED", "GEVENT")
            if kind == "DEAD" then QR.Events:Emit("MAP_POSITIONS_UPDATED") end
        else
            if not QR.Compat.SamePlayer(sender, self.raid.leader) then return end
            self.seenMsgIds[msgId] = true
            if self.db.settings.announceGroupEvents ~= false then
                self:PrintGroupChat(originChar, alias, cls, formatted, true)
                self:PushChatLog(originChar, alias, cls, formatted, true)
            end
        end
    end)

    -- RL receives compact change-only location update from member
    QR.Comm:RegisterHandler("LOC", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        local _, m = self:FindMember(sender)
        if not m then return end
        local mid = tonumber(f[2]) or 0
        local xi = tonumber(f[3]) or 0
        local yi = tonumber(f[4]) or 0
        if mid > 0 then
            m.mapID = mid
            m.mapX = xi / 999
            m.mapY = yi / 999
        else
            m.mapID, m.mapX, m.mapY = nil, nil, nil
        end
        m._locDirty = true
        m.lastSeen = QR.Compat.Now()
        QR.Events:Emit("MAP_POSITIONS_UPDATED")
    end)

    -- Member receives batched World Map positions from RL
    QR.Comm:RegisterHandler("LOCB", function(sender, f)
        if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) or f[1] ~= self.raid.id then return end
        local list = QR.Protocol.DecodeLocBatch(f[2] or "")
        for i = 1, #list do
            local item = list[i]
            local _, m = self:FindMember(item.key)
            if m then
                m.mapID = item.mapID
                m.mapX = item.mapX
                m.mapY = item.mapY
            end
        end
        QR.Events:Emit("MAP_POSITIONS_UPDATED")
    end)

    QR.Comm:RegisterHandler("LEAVE", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        local k, m = self:FindMember(sender)
        if not m then return end
        self.raid.members[k] = nil
        self.raid.rev = self.raid.rev + 1
        self:Persist()
        self:BroadcastDelta("REM", { k })
        QR.Compat.Print(m.name .. " 退出了虚拟活动。")
        QR.Events:Emit("STATE_CHANGED", "LEAVE")
    end)

    QR.Comm:RegisterHandler("OFF", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        self:OnWhisperTargetOffline(sender)
    end)

    QR.Comm:RegisterHandler("RC_START", function(sender, f)
        if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) or f[1] ~= self.raid.id then return end
        QR.Compat.PlaySound("READY_CHECK")
        QR.Events:Emit("READYCHECK_RECEIVED", { leader = sender, duration = tonumber(f[2]) or 30, note = f[3] or "请确认就位！" })
    end)

    QR.Comm:RegisterHandler("RC_ANS", function(sender, f)
        if not self.raid or not self:IsLeader() or f[1] ~= self.raid.id then return end
        local _, m = self:FindMember(sender)
        if not m then return end
        m.readyState = f[2] or "ready"
        m.lastSeen = QR.Compat.Now()
        self.raid.rev = self.raid.rev + 1
        self:BroadcastDelta("ADD", { QR.Protocol.EncodeMember(m) })
        QR.Events:Emit("STATE_CHANGED", "RC_ANS")
    end)

    QR.Comm:RegisterHandler("ANNOUNCE", function(sender, f)
        if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) or f[1] ~= self.raid.id then return end
        QR.Compat.PlaySound("RAID_WARNING")
        QR.Events:Emit("ANNOUNCE_RECEIVED", QR.Compat.DisplayName(sender), f[2] or "")
    end)

    QR.Comm:RegisterHandler("SWITCH_MAIN", function(sender, f)
        if not self.raid or not QR.Compat.SamePlayer(sender, self.raid.leader) or f[1] ~= self.raid.id then return end
        QR.Compat.PlaySound("RAID_WARNING")
        QR.Events:Emit("SWITCH_MAIN_RECEIVED", {
            leader = sender,
            raidTitle = self.raid.title,
            scheduledChar = f[2] or "",
            note = f[3] or "活动即将开组，请尽快切回排班大号！",
        })
    end)

    QR.Comm:RegisterHandler("PING", function(sender, f)
        QR.Comm:SendWhisper(sender, "PONG", { f[1] or "0", QR.Version, QR.Identity:GetAlias() }, "HIGH")
    end)

    QR.Comm:RegisterHandler("PONG", function(sender, f)
        local sentAt = tonumber(f[1]) or QR.Compat.Now()
        local rtt = math.max(0, math.floor((QR.Compat.Now() - sentAt) * 1000))
        QR.Compat.Print(string.format("|cFF38D36E[自检成功]|r 收到 %s(%s) 插件回执（v%s，延迟 %d ms）！",
            QR.Compat.DisplayName(sender), tostring(f[3] or "?"), tostring(f[2] or "?"), rtt))
    end)
end

-- ==================== DEMO MODE (/qr demo 5|10|20|25|40) ====================

function QR.State:LoadDemoParty()
    local isTitan = QR.Compat.IsTitanClient()
    local capLv = isTitan and 80 or 60
    self:CreateParty("虚拟小队(演示)")
    self.isDemoMode = true

    local now = QR.Compat.Now()
    local demoMapID, baseX, baseY = QR.Compat.GetPlayerMapPosition()
    if not demoMapID or demoMapID <= 0 then demoMapID = 1422 end
    if not baseX or not baseY then baseX, baseY = 0.50, 0.50 end

    local myM = self:GetMyMember()
    if myM then
        myM.mapID, myM.mapX, myM.mapY = demoMapID, baseX, baseY
    end

    local samples = {
        {
            name = "狂暴老王", alias = "老王", cls = "WARRIOR", role = "TANK", status = "online",
            zone = isTitan and "灰熊丘陵 · 战斗中" or "东瘟疫之地 · 战斗中",
            lv = capLv - 3, xp = 82, hp = 68, combat = true, dead = false,
            dx = 0.08, dy = -0.05,
        },
        {
            name = "冰法小雪", alias = "小雪", cls = "MAGE", role = "DPS", status = "online",
            zone = isTitan and "北风苔原 · 阵亡" or "冬泉谷 · 阵亡",
            lv = capLv - 4, xp = 45, hp = 0, combat = false, dead = true,
            dx = -0.09, dy = 0.06,
        },
        {
            name = "熊坦阿木", alias = "阿木", cls = "DRUID", role = "HEALER", status = "alt_online",
            activeChar = "采药小德", activeClass = "DRUID",
            zone = "菲拉斯 · 采草药",
            lv = capLv - 10, xp = 63, hp = 100, combat = false, dead = false,
            dx = 0.06, dy = 0.09,
        },
        {
            name = "神圣诗诗", alias = "诗诗", cls = "PRIEST", role = "HEALER", status = "online",
            zone = isTitan and "达拉然 · 拍卖行" or "铁炉堡 · 拍卖行",
            lv = capLv, xp = 0, hp = 96, combat = false, dead = false,
            dx = -0.06, dy = -0.08,
        },
    }

    for i = 1, #samples do
        local s = samples[i]
        local key = QR.Compat.NormalizeName(s.name)
        self.raid.members[key] = {
            key = key,
            name = s.name,
            alias = s.alias,
            classFile = s.cls,
            role = s.role,
            group = 1,
            slot = i + 1,
            status = s.status,
            activeChar = s.activeChar and QR.Compat.NormalizeName(s.activeChar) or nil,
            activeClass = s.activeClass,
            zone = s.zone,
            level = s.lv,
            xpPct = s.xp,
            hpPct = s.hp,
            inCombat = s.combat,
            dead = s.dead,
            mapID = demoMapID,
            mapX = math.max(0.08, math.min(0.92, baseX + s.dx)),
            mapY = math.max(0.08, math.min(0.92, baseY + s.dy)),
            lastSeen = now,
        }
    end

    self:PushChatLog(QR.Compat.NormalizeName("狂暴老王"), "老王", "WARRIOR", "各自做任务刷怪，晚上 20 点直接点「升级为团本」开团！", false)
    self:PushChatLog(QR.Compat.NormalizeName("冰法小雪"), "小雪", "MAGE",
        self:FormatGroupEventText("冰法小雪", "小雪", "MAGE", "DEAD", isTitan and "北风苔原" or "冬泉谷", "41.2, 56.4"), true)
    self:PushChatLog(QR.Compat.NormalizeName("熊坦阿木"), "阿木", "DRUID", "马上过来拉人，我先切大号！", false)

    QR.Compat.Print("已载入 5 人虚拟小队演示模式（支持 /q 队聊、等级/血条、按 M 看大地图点位，随时可点「转团本」）。")
    QR.Events:Emit("STATE_CHANGED", "DEMO")
    QR.Events:Emit("MAP_POSITIONS_UPDATED")
end

function QR.State:LoadDemoRaid(size)
    size = tonumber(size) or QR.Compat.GetDefaultDemoSize()
    if size == 5 then
        return self:LoadDemoParty()
    end
    if not QR.VALID_SIZES[size] then size = QR.Compat.GetDefaultDemoSize() end

    local isTitan = QR.Compat.IsTitanClient()
    local capLv = isTitan and 80 or 60
    local titles = isTitan and {
        [10] = "团队活动(演示)",
        [20] = "团队活动(演示)",
        [25] = "太阳之井高地(演示)",
        [40] = "世界首领(演示)",
    } or {
        [10] = "深穴(演示)",
        [20] = "海加尔峰(演示)",
        [25] = "团队活动(演示)",
        [40] = "奥妮克希亚的巢穴(演示)",
    }
    self:CreateRaid(titles[size], size, "20:00")
    self.isDemoMode = true

    -- Client-authentic demo roster (no Death Knights / Dalaran on Forever 60!)
    local thirdTank = isTitan
        and { "死骑寒霜", "老张", "DEATHKNIGHT", "TANK", "online", "奎尔丹纳斯 · 买药" }
        or  { "防战老张", "老张", "WARRIOR", "TANK", "online", "铁炉堡 · 买药" }
    local samples = {
        { "盾墙大熊", "老熊", "WARRIOR", "TANK", "online", isTitan and "太阳井门口" or "海加尔山门口" },
        { "熊坦阿木", "阿木", "DRUID", "TANK", "alt_online", "东瘟疫 · 采药", false, false, "采药小德", "DRUID" },
        thirdTank,
        { "圣光奶爸", "奶爸", "PALADIN", "HEALER", "online", "暴风城 · 待命" },
        { "狂暴阿飞", "阿飞", "WARRIOR", "DPS", "online", "冬泉谷 · 做任务", true },
        { "暗影刀锋", "小刀", "ROGUE", "DPS", "alt_online", "冬泉谷 · 刷火酒", false, false, "火法小刀", "MAGE" },
        { "背刺老K", "老K", "ROGUE", "DPS", "busy", "斯坦索姆 · 副本中", false, true },
        { "斩杀之王", "王哥", "WARRIOR", "DPS", "waiting", "名单待上线" },
        { "王者祝福", "小骑", "PALADIN", "HEALER", "online", "暴风城 · 待命" },
        { "疾风刺客", "阿风", "ROGUE", "DPS", "online", "安戈洛 · 做任务" },
        { "剑专老赵", "老赵", "ROGUE", "DPS", "online", "黑石山门口" },
        { "怒火中烧", "路人甲", "WARRIOR", "DPS", "noaddon", "无插件占位" },
        { "祝福骑士", "圣光", "PALADIN", "HEALER", "online", "铁炉堡 · 待命" },
        { "百步穿杨", "老杨", "HUNTER", "DPS", "alt_online", "艾萨拉 · 钓鱼", false, false, "钓鱼小贼", "ROGUE" },
        { "孤狼老李", "老李", "HUNTER", "DPS", "online", "燃烧平原 · 做任务" },
        { "瞄准射击", "阿射", "HUNTER", "DPS", "offline", "已离线" },
        { "风筝大师", "风筝", "HUNTER", "DPS", "online", "厄运之槌 · 单刷" },
        { "奥爆小雪", "小雪", "MAGE", "DPS", "online", "暴风城 · 做水" },
        { "冰环达人", "冰冰", "MAGE", "DPS", "online", "东瘟疫 · 刷怪" },
        { "烈焰风暴", "老火", "MAGE", "DPS", "waiting", "名单待上线" },
        { "闪现大师", "路人乙", "MAGE", "DPS", "noaddon", "无插件占位" },
        { "寒冰箭手", "小冰", "MAGE", "DPS", "online", "铁炉堡 · 拍卖行" },
        { "暗影诅咒", "老术", "WARLOCK", "DPS", "online", "燃烧平原 · 吸片" },
        { "糖门滚", "糖门", "WARLOCK", "DPS", "online", "黑石山门口" },
        { "痛苦之源", "阿痛", "WARLOCK", "DPS", "busy", "暂离 AFK" },
        { "虚空之眼", "暗牧", "PRIEST", "DPS", "online", "西瘟疫 · 做任务" },
        { "神圣赞美诗", "诗诗", "PRIEST", "HEALER", "online", "暴风城 · 待命" },
        { "恢复小鹿", "小鹿", "DRUID", "HEALER", "online", "月光林地 · 待命" },
        { "戒律大师", "老牧", "PRIEST", "HEALER", "online", "东瘟疫 · 做任务", true },
        { "圣疗手速", "小疗", "PALADIN", "HEALER", "online", "铁炉堡 · 买材料" },
        { "大治疗术", "老白", "PRIEST", "HEALER", "online", "黑石山门口" },
        { "回春之森", "森林", "DRUID", "HEALER", "online", "菲拉斯 · 采草药" },
        { "光明使者", "路人丙", "PALADIN", "HEALER", "noaddon", "无插件占位" },
        { "祷言天使", "天使", "PRIEST", "HEALER", "online", "暴风城 · 待命" },
    }

    local targetCount = ({ [10] = 8, [20] = 17, [25] = 22, [40] = 34 })[size] or 22
    local now = QR.Compat.Now()
    local demoMapID, baseX, baseY = QR.Compat.GetPlayerMapPosition()
    if not demoMapID or demoMapID <= 0 then demoMapID = 1422 end
    if not baseX or not baseY then baseX, baseY = 0.50, 0.50 end

    local myM = self:GetMyMember()
    if myM then
        myM.mapID, myM.mapX, myM.mapY = demoMapID, baseX, baseY
    end

    for i = 1, math.min(targetCount, #samples) do
        local s = samples[i]
        local g, slot = self:FindFirstFreeSlot()
        if not g then break end
        local key = QR.Compat.NormalizeName(s[1])
        local hasWorldPin = (s[5] == "online" or s[5] == "alt_online" or (s[5] == "busy" and not s[8]))
        local mMapID, mX, mY = nil, nil, nil
        if hasWorldPin then
            -- Spread demo teammates organically around current map so pressing M immediately showcases live pins!
            local angle = (i * 2.39996) -- golden angle
            local radius = 0.05 + ((i % 7) * 0.042)
            mMapID = demoMapID
            mX = math.max(0.08, math.min(0.92, baseX + math.cos(angle) * radius))
            mY = math.max(0.08, math.min(0.92, baseY + math.sin(angle) * radius * 0.85))
        end
        self.raid.members[key] = {
            key = key,
            name = s[1],
            alias = s[2],
            classFile = s[3],
            role = s[4],
            group = g,
            slot = slot,
            status = s[5],
            inParty = s[7] or false,
            inInstance = s[8] or false,
            isAFK = (s[6] == "暂离 AFK"),
            zone = s[6],
            activeChar = s[9] and QR.Compat.NormalizeName(s[9]) or nil,
            activeClass = s[10] or nil,
            mapID = mMapID,
            mapX = mX,
            mapY = mY,
            level = (s[5] == "alt_online") and (capLv - 6) or capLv,
            xpPct = (s[5] == "alt_online") and 55 or 0,
            hpPct = (s[5] == "online" or s[5] == "alt_online") and 100 or nil,
            lastSeen = now,
        }
    end

    local pKey = QR.Compat.NormalizeName("独行猎手")
    self.pendingInvites[pKey] = {
        key = pKey, name = "独行猎手", alias = "独行",
        group = math.min(4, self:GetMaxGroups()), slot = 5,
        role = "DPS", classFile = "HUNTER",
        sentAt = now - 6, acked = false, noAddon = true, seq = 999,
    }

    QR.Compat.Print(string.format("已载入 %d 人演示模式（左上角看团队框体，按 M 可在世界地图查看队友圆点；/qr disband 退出）。", size))
    QR.Events:Emit("STATE_CHANGED", "DEMO")
    QR.Events:Emit("MAP_POSITIONS_UPDATED")
    QR.Events:Emit("PENDING_CHANGED")
end
