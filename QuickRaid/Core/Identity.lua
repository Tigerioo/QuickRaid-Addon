local _, QR = ...

-- Account-wide 3-Layer Identity & Permanent Team Unique Code (QRT1:...) Engine
-- Solves: no friends / no guild required, cross-alt recognition, permanent team binding
QR.Identity = {
    initialized = false,
    teamHelloAcked = {}, -- [teamId] = { anchor = key, ts = now }
}

local function randomToken(len)
    local chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    local out = {}
    for i = 1, len do
        local idx = math.random(1, #chars)
        out[i] = chars:sub(idx, idx)
    end
    return table.concat(out)
end

function QR.Identity:Init()
    if self.initialized then return end
    self.initialized = true

    self:RecordCurrentCharacter()
    self:RegisterProtocolHandlers()
end

function QR.Identity:GetProfile()
    return QR.State.db.profile
end

function QR.Identity:GetAlias()
    local prof = self:GetProfile()
    if prof.alias and prof.alias ~= "" then
        return prof.alias
    end
    return QR.Compat.DisplayName(QR.Compat.GetPlayerFullName())
end

function QR.Identity:SetAlias(newAlias)
    newAlias = QR.Compat.Trim(newAlias or "")
    if #newAlias > 24 then newAlias = newAlias:sub(1, 24) end
    local prof = self:GetProfile()
    prof.alias = newAlias
    QR.Events:Emit("IDENTITY_CHANGED")
    if QR.State.raid then
        QR.State:SendHeartbeat()
    end
end

-- Silently record every character logged in on this WoW account (Account-wide SavedVariables!)
function QR.Identity:RecordCurrentCharacter()
    local prof = self:GetProfile()
    local full = QR.Compat.GetPlayerFullName()
    local cls = QR.Compat.GetPlayerClass()
    local realm = QR.Compat.GetOwnRealm()
    prof.myChars[full] = {
        key = full,
        name = QR.Compat.DisplayName(full),
        classFile = cls,
        realm = realm,
        lastLogin = QR.Compat.Epoch(),
    }
    if not prof.alias or prof.alias == "" then
        prof.alias = QR.Compat.DisplayName(full)
    end
    if not prof.mainChar or prof.mainChar == "" then
        prof.mainChar = full
    end

    -- Auto-append RL's own newly logged-in alt to any teams they own (up to 5 anchors)
    for _, team in pairs(QR.State.db.ownedTeams) do
        if team.autoSyncMyAlts ~= false then
            self:AddAnchor(team.teamId, full, true)
        end
    end
end

function QR.Identity:GetMyCharsList()
    local list = {}
    local prof = self:GetProfile()
    local ownRealm = QR.Compat.GetOwnRealm()
    for key, info in pairs(prof.myChars) do
        if ownRealm == "" or not info.realm or info.realm == "" or info.realm == ownRealm then
            list[#list + 1] = info
        end
    end
    table.sort(list, function(a, b) return (a.lastLogin or 0) > (b.lastLogin or 0) end)
    return list
end

function QR.Identity:GetMyCharsCSV(maxCount)
    maxCount = maxCount or 8
    local list = self:GetMyCharsList()
    local out = {}
    for i = 1, math.min(maxCount, #list) do
        out[#out + 1] = list[i].key
    end
    return table.concat(out, ",")
end

-- ==================== PERMANENT TEAM UNIQUE CODE (QRT1:...) ====================

function QR.Identity:CreateOwnedTeam(teamName)
    teamName = QR.Compat.Trim(teamName or "")
    if teamName == "" then teamName = self:GetAlias() .. "的团队" end

    local teamId = "T" .. randomToken(6)
    local joinKey = randomToken(6)
    local anchors = {}

    -- Include current character + up to 3 other known account characters as permanent contact anchors
    local me = QR.Compat.GetPlayerFullName()
    anchors[1] = me
    local myChars = self:GetMyCharsList()
    for i = 1, #myChars do
        if #anchors >= 4 then break end
        if not QR.Compat.SamePlayer(myChars[i].key, me) then
            anchors[#anchors + 1] = myChars[i].key
        end
    end

    local team = {
        teamId = teamId,
        teamName = teamName,
        joinKey = joinKey,
        anchors = anchors,
        autoSyncMyAlts = true,
        directory = {}, -- [mainKey] = { alias, mainChar, knownAlts = { altKey = true }, classFile, role }
        createdAt = QR.Compat.Epoch(),
    }
    QR.State.db.ownedTeams[teamId] = team
    QR.State.db.activeTeamId = teamId
    QR.Compat.Print(string.format("已创建永久团队「%s」（ID: %s），可复制永久团队码发给团员！", teamName, teamId))
    QR.Events:Emit("TEAM_CHANGED")
    return team
end

function QR.Identity:GetActiveOwnedTeam()
    local id = QR.State.db.activeTeamId
    if id and QR.State.db.ownedTeams[id] then
        return QR.State.db.ownedTeams[id]
    end
    for _, team in pairs(QR.State.db.ownedTeams) do
        QR.State.db.activeTeamId = team.teamId
        return team
    end
    return nil
end

function QR.Identity:AddAnchor(teamId, charName, silent)
    local team = QR.State.db.ownedTeams[teamId]
    if not team then return false end
    local norm = QR.Compat.NormalizeName(charName)
    if norm == "" then return false end
    for i = 1, #team.anchors do
        if QR.Compat.SamePlayer(team.anchors[i], norm) then
            return true
        end
    end
    if #team.anchors >= 5 then
        if not silent then QR.Compat.PrintError("单个团队最多保留 5 个常驻联络锚点角色。") end
        return false
    end
    team.anchors[#team.anchors + 1] = norm
    if not silent then
        QR.Compat.Print("已添加团队联络角色：" .. QR.Compat.DisplayName(norm))
        self:BroadcastUpdatedAnchors(team)
        QR.Events:Emit("TEAM_CHANGED")
    end
    return true
end

function QR.Identity:RemoveAnchor(teamId, charName)
    local team = QR.State.db.ownedTeams[teamId]
    if not team or #team.anchors <= 1 then return false end
    for i = #team.anchors, 1, -1 do
        if QR.Compat.SamePlayer(team.anchors[i], charName) then
            table.remove(team.anchors, i)
            self:BroadcastUpdatedAnchors(team)
            QR.Events:Emit("TEAM_CHANGED")
            return true
        end
    end
    return false
end

function QR.Identity:BroadcastUpdatedAnchors(team)
    if not team or not QR.State.raid or not QR.State:IsLeader() then return end
    if QR.State.raid.teamId ~= team.teamId then return end
    QR.Comm:BroadcastToMembers(QR.State.raid.members, "TEAM_ANCHORS", {
        team.teamId,
        team.joinKey,
        table.concat(team.anchors, ","),
    }, "NORMAL")
end

-- Encode self-contained Permanent Team Code: QRT1:<base64url>
function QR.Identity:ExportTeamCode(teamId)
    local team = QR.State.db.ownedTeams[teamId] or self:GetActiveOwnedTeam()
    if not team then return nil, "请先创建一个团队" end
    local anchorsStr = table.concat(team.anchors, ",")
    local safeName = (team.teamName or "团队"):gsub("|", " ")
    local body = table.concat({ "1", team.teamId, safeName, team.joinKey, anchorsStr }, "|")
    local checksum = QR.Compat.ShortHash(body)
    local full = body .. "|" .. checksum
    return "QRT1:" .. QR.Compat.Base64Encode(full, true)
end

function QR.Identity:DecodeTeamCode(codeStr)
    if type(codeStr) ~= "string" then return nil, "团队码不能为空" end
    local trimmed = QR.Compat.Trim(codeStr)
    if trimmed:sub(1, 5) ~= "QRT1:" then
        return nil, "不是有效的 QuickRaid 永久团队码（需以 QRT1: 开头）"
    end
    local decoded, err = QR.Compat.Base64Decode(trimmed:sub(6))
    if not decoded then return nil, "团队码解码失败: " .. tostring(err) end

    local parts = QR.Protocol.Split(decoded, "|")
    if #parts < 6 or parts[1] ~= "1" then
        return nil, "团队码格式不完整或版本不支持"
    end
    local body = table.concat({ parts[1], parts[2], parts[3], parts[4], parts[5] }, "|")
    if QR.Compat.ShortHash(body) ~= parts[6] then
        return nil, "团队码校验失败，请确认是否复制完整"
    end
    local anchors = {}
    local rawAnchors = QR.Protocol.Split(parts[5], ",")
    for i = 1, #rawAnchors do
        local a = QR.Compat.Trim(rawAnchors[i])
        if a ~= "" and #anchors < 5 then
            anchors[#anchors + 1] = a
        end
    end
    if #anchors == 0 then return nil, "团队码缺少联络角色锚点" end

    return {
        teamId = parts[2],
        teamName = parts[3],
        joinKey = parts[4],
        anchors = anchors,
    }
end

-- Member pastes Permanent Team Code ONCE -> bound across ALL characters on this WoW account!
function QR.Identity:JoinTeamByCode(codeStr, customAlias)
    local info, err = self:DecodeTeamCode(codeStr)
    if not info then return false, err end

    if customAlias and QR.Compat.Trim(customAlias) ~= "" then
        self:SetAlias(customAlias)
    end

    QR.State.db.joinedTeams[info.teamId] = {
        teamId = info.teamId,
        teamName = info.teamName,
        joinKey = info.joinKey,
        anchors = info.anchors,
        autoJoinTeamRaids = true,
        joinedAt = QR.Compat.Epoch(),
        lastContactAnchor = nil,
        lastContactAt = 0,
    }

    QR.Compat.Print(string.format("已永久绑定团队「%s」（含 %d 个联络锚点），今后无论登大号还是小号上线都会自动联系团长！",
        info.teamName, #info.anchors))
    self:ProbeJoinedTeam(info.teamId)
    QR.Events:Emit("TEAM_CHANGED")
    return true, info
end

function QR.Identity:LeaveJoinedTeam(teamId)
    if QR.State.db.joinedTeams[teamId] then
        local name = QR.State.db.joinedTeams[teamId].teamName
        QR.State.db.joinedTeams[teamId] = nil
        self.teamHelloAcked[teamId] = nil
        QR.Compat.Print("已解除绑定团队「" .. tostring(name) .. "」。")
        QR.Events:Emit("TEAM_CHANGED")
    end
end

-- Member-side: sequentially probe team anchors (1.2s stagger, stops as soon as ANY anchor welcomes us!)
function QR.Identity:ProbeJoinedTeam(teamId)
    local jt = QR.State.db.joinedTeams[teamId]
    if not jt or not jt.anchors or #jt.anchors == 0 then return end
    if QR.State.isDemoMode then return end

    self.teamHelloAcked[teamId] = nil

    -- Order anchors: last successfully contacted anchor FIRST to minimize probes!
    local ordered = {}
    if jt.lastContactAnchor then
        ordered[1] = jt.lastContactAnchor
    end
    for i = 1, #jt.anchors do
        if not jt.lastContactAnchor or not QR.Compat.SamePlayer(jt.anchors[i], jt.lastContactAnchor) then
            ordered[#ordered + 1] = jt.anchors[i]
        end
    end

    local me = QR.Compat.GetPlayerFullName()
    local cls = QR.Compat.GetPlayerClass()
    local alias = self:GetAlias()
    local zone = QR.Compat.GetPlayerZone()
    local inParty = QR.Compat.IsInRealPartyOnly() and "1" or "0"
    local inInst = select(1, QR.Compat.IsInRestrictedInstance()) and "1" or "0"
    local charsCSV = self:GetMyCharsCSV(8)

    local function tryIndex(idx)
        if idx > #ordered then return end
        if self.teamHelloAcked[teamId] then return end -- Already connected to an anchor!
        local anchor = ordered[idx]
        if not QR.Compat.SamePlayer(anchor, me) then
            QR.Comm:SendWhisper(anchor, "TEAM_HELLO", {
                jt.teamId,
                jt.joinKey,
                alias,
                me,
                cls,
                zone,
                inParty,
                inInst,
                charsCSV,
            }, "NORMAL", true) -- isProbeOnly = true -> zero offline red spam!
        end
        if idx < #ordered then
            QR.Compat.After(1.2, function() tryIndex(idx + 1) end)
        end
    end

    tryIndex(1)
end

-- Called automatically on PLAYER_LOGIN on ANY character (main or alt!)
function QR.Identity:AutoHelloOnLogin()
    if QR.State.isDemoMode then return end
    local delay = 0
    for teamId in pairs(QR.State.db.joinedTeams) do
        local tid = teamId
        if delay == 0 then
            self:ProbeJoinedTeam(tid)
        else
            QR.Compat.After(delay, function() self:ProbeJoinedTeam(tid) end)
        end
        delay = delay + 1.5
    end
end

-- ==================== RL TEAM DIRECTORY (昵称 ↔ 大号 ↔ 已知小号) ====================

function QR.Identity:UpsertDirectoryMember(teamId, mainKey, alias, knownAltsList, classFile, role)
    local team = teamId and QR.State.db.ownedTeams[teamId] or self:GetActiveOwnedTeam()
    if not team then return nil end
    mainKey = QR.Compat.NormalizeName(mainKey)
    if mainKey == "" then return nil end

    local rec = team.directory[mainKey]
    if not rec then
        rec = {
            mainChar = mainKey,
            alias = alias or "",
            knownAlts = {},
            classFile = classFile or "UNKNOWN",
            role = role or "DPS",
        }
        team.directory[mainKey] = rec
    end
    if alias and alias ~= "" then rec.alias = alias end
    if classFile and classFile ~= "UNKNOWN" then rec.classFile = classFile end
    if role and QR.ROLES[role] then rec.role = role end

    if type(knownAltsList) == "table" then
        for i = 1, #knownAltsList do
            local ak = QR.Compat.NormalizeName(knownAltsList[i])
            if ak ~= "" and not QR.Compat.SamePlayer(ak, mainKey) then
                rec.knownAlts[ak] = true
            end
        end
    end
    return rec
end

function QR.Identity:GetKnownAltsForMain(teamId, mainKey)
    local out = {}
    local seen = {}
    local function addFromTeam(team)
        if not team or not team.directory then return end
        local norm = QR.Compat.NormalizeName(mainKey)
        local rec = team.directory[norm]
        if rec and rec.knownAlts then
            for ak in pairs(rec.knownAlts) do
                if not seen[ak] then
                    seen[ak] = true
                    out[#out + 1] = ak
                end
            end
        end
    end
    if teamId and QR.State.db.ownedTeams[teamId] then
        addFromTeam(QR.State.db.ownedTeams[teamId])
    else
        for _, team in pairs(QR.State.db.ownedTeams) do
            addFromTeam(team)
        end
    end
    return out
end

function QR.Identity:FindMainByAltInDirectory(teamId, altKey)
    local normAlt = QR.Compat.NormalizeName(altKey)
    local function searchTeam(team)
        if not team or not team.directory then return nil, nil end
        for mainKey, rec in pairs(team.directory) do
            if QR.Compat.SamePlayer(mainKey, normAlt) then
                return mainKey, rec
            end
            if rec.knownAlts then
                for ak in pairs(rec.knownAlts) do
                    if QR.Compat.SamePlayer(ak, normAlt) then
                        return mainKey, rec
                    end
                end
            end
        end
        return nil, nil
    end
    if teamId and QR.State.db.ownedTeams[teamId] then
        return searchTeam(QR.State.db.ownedTeams[teamId])
    end
    for _, team in pairs(QR.State.db.ownedTeams) do
        local mk, r = searchTeam(team)
        if mk then return mk, r end
    end
    return nil, nil
end

-- ==================== PROTOCOL HANDLERS ====================

function QR.Identity:RegisterProtocolHandlers()
    -- Team Leader/Anchor receives TEAM_HELLO from a member (on main OR any alt!)
    QR.Comm:RegisterHandler("TEAM_HELLO", function(sender, f)
        local teamId, joinKey, alias = f[1], f[2], f[3]
        local activeChar = f[4] or sender
        local activeClass = f[5] or "UNKNOWN"
        local zone = f[6] or "在线"
        local inParty = (f[7] == "1")
        local inInst = (f[8] == "1")
        local charsCSV = f[9] or ""

        local team = QR.State.db.ownedTeams[teamId]
        if not team or team.joinKey ~= joinKey then
            return -- Invalid team or wrong joinKey -> silently reject spoof!
        end

        -- Reply TEAM_WELCOME immediately with fresh anchors (auto-refreshing member's permanent binding!)
        local activeTitle = (QR.State.raid and QR.State.raid.title) or ""
        QR.Comm:SendWhisper(sender, "TEAM_WELCOME", {
            team.teamId,
            team.teamName,
            table.concat(team.anchors, ","),
            activeTitle,
        }, "HIGH")

        local reportedChars = QR.Protocol.Split(charsCSV, ",")
        if #reportedChars == 0 then reportedChars = { sender } end

        -- If RL currently has an active virtual raid, match this member (main OR alt!) and light up their slot!
        if QR.State.raid and QR.State:IsLeader() then
            QR.State:HandleMemberHello(sender, {
                teamId = teamId,
                verifiedTeam = true,
                alias = alias,
                activeChar = sender, -- Trust WoW event sender, never spoofed payload!
                activeClass = activeClass,
                zone = zone,
                inParty = inParty,
                inInstance = inInst,
                reportedChars = reportedChars,
            })
        end
    end)

    -- Member receives TEAM_WELCOME (anchors auto-updated!)
    QR.Comm:RegisterHandler("TEAM_WELCOME", function(sender, f)
        local teamId, teamName, anchorsCSV = f[1], f[2], f[3]
        local jt = QR.State.db.joinedTeams[teamId]
        if not jt then return end

        self.teamHelloAcked[teamId] = { anchor = sender, ts = QR.Compat.Now() }
        jt.teamName = (teamName and teamName ~= "") and teamName or jt.teamName
        jt.lastContactAnchor = sender
        jt.lastContactAt = QR.Compat.Epoch()

        if anchorsCSV and anchorsCSV ~= "" then
            local updated = QR.Protocol.Split(anchorsCSV, ",")
            if #updated > 0 and #updated <= 5 then
                jt.anchors = updated
            end
        end
        QR.Events:Emit("TEAM_CHANGED")
    end)

    -- Member receives live anchor refresh when RL adds a new alt or officer
    QR.Comm:RegisterHandler("TEAM_ANCHORS", function(_, f)
        local teamId, joinKey, anchorsCSV = f[1], f[2], f[3]
        local jt = QR.State.db.joinedTeams[teamId]
        if not jt or jt.joinKey ~= joinKey then return end
        local updated = QR.Protocol.Split(anchorsCSV or "", ",")
        if #updated > 0 and #updated <= 5 then
            jt.anchors = updated
            QR.Events:Emit("TEAM_CHANGED")
        end
    end)
end
