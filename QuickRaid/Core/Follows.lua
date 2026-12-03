local _, QR = ...

-- QuickRaid "关注 (Follows)" — Universal Cross-Alt Contact Directory
-- Replaces separate "亲友模式": follow anyone from a virtual party/raid or right-click portrait.
-- Mutual follows silently exchange known alt lists, light up online with level/alt/zone in the
-- Follows list for 1-click inviting into your virtual party/raid, and optionally allow auto-join.
QR.Follows = {
    inboundFollowers = {}, -- [charKey] = { key, alias, classFile, chars, ts } people who followed me
}

local MAX_CHARS_PER_FOLLOW = 6

local function addUniqueChar(list, charKey)
    if not list or not charKey or charKey == "" then return false end
    local norm = QR.Compat.NormalizeName(charKey)
    for i = 1, #list do
        if QR.Compat.SamePlayer(list[i], norm) then return false end
    end
    if #list >= MAX_CHARS_PER_FOLLOW then table.remove(list, 1) end
    list[#list + 1] = norm
    return true
end

function QR.Follows:GetStore()
    if not QR.State or not QR.State.db then return {} end
    if type(QR.State.db.follows) ~= "table" then QR.State.db.follows = {} end
    return QR.State.db.follows
end

function QR.Follows:FindByChar(charName)
    if not charName or charName == "" then return nil, nil end
    local store = self:GetStore()
    for k, rec in pairs(store) do
        if QR.Compat.SamePlayer(k, charName) or (rec.activeChar and QR.Compat.SamePlayer(rec.activeChar, charName)) then
            return k, rec
        end
        for i = 1, #(rec.chars or {}) do
            if QR.Compat.SamePlayer(rec.chars[i], charName) then
                return k, rec
            end
        end
    end
    return nil, nil
end

function QR.Follows:IsFollowing(charName)
    local k = self:FindByChar(charName)
    return k ~= nil
end

function QR.Follows:IsMutualFollow(charName)
    local _, rec = self:FindByChar(charName)
    return rec ~= nil and rec.mutual == true
end

function QR.Follows:GetCounts()
    local total, online = 0, 0
    for _, rec in pairs(self:GetStore()) do
        total = total + 1
        if rec.online then online = online + 1 end
    end
    return total, online
end

function QR.Follows:GetSortedList()
    local list = {}
    for _, rec in pairs(self:GetStore()) do
        list[#list + 1] = rec
    end
    table.sort(list, function(a, b)
        if (a.online and true or false) ~= (b.online and true or false) then
            return a.online and true or false
        end
        if (a.mutual and true or false) ~= (b.mutual and true or false) then
            return a.mutual and true or false
        end
        return (a.alias or a.key or "") < (b.alias or b.key or "")
    end)
    return list
end

function QR.Follows:BuildSelfFields()
    local level, xpPct, hpPct, dead, inCombat = QR.Compat.GetPlayerTelemetry()
    local flags = (dead and 1 or 0)
        + (inCombat and 2 or 0)
        + (select(1, QR.Compat.IsInRestrictedInstance()) and 4 or 0)
        + (QR.Compat.IsInRealPartyOnly() and 8 or 0)
    return {
        QR.Compat.GetPlayerFullName(),
        QR.Identity:GetAlias(),
        QR.Compat.GetPlayerClass(),
        tostring(level),
        tostring(xpPct),
        tostring(hpPct),
        tostring(flags),
        QR.Compat.GetPlayerZone(),
        QR.Identity:GetMyCharsCSV(MAX_CHARS_PER_FOLLOW),
    }
end

function QR.Follows:FollowPlayer(targetName, alias, classFile, knownChars)
    targetName = QR.Compat.Trim(targetName or "")
    if targetName == "" then return false, "请输入角色名" end
    local norm = QR.Compat.NormalizeName(targetName)
    if QR.Compat.SamePlayer(norm, QR.Compat.GetPlayerFullName()) then
        return false, "不能关注自己"
    end

    local store = self:GetStore()
    local existKey, rec = self:FindByChar(norm)
    if not rec then
        rec = {
            key = norm,
            alias = (alias and alias ~= "") and alias or QR.Compat.DisplayName(norm),
            classFile = classFile or "UNKNOWN",
            chars = { norm },
            mutual = false,
            online = false,
            activeChar = norm,
            activeClass = classFile or "UNKNOWN",
            level = 0,
            zone = "探测在线中...",
            addedAt = QR.Compat.Epoch(),
            lastSeen = 0,
        }
        store[norm] = rec
        existKey = norm
    else
        if alias and alias ~= "" then rec.alias = alias end
        if classFile and classFile ~= "UNKNOWN" then rec.classFile = classFile end
        addUniqueChar(rec.chars, norm)
    end
    for i = 1, #(knownChars or {}) do
        addUniqueChar(rec.chars, knownChars[i])
    end

    -- If they already followed us earlier -> immediately becomes mutual!
    for ik, irec in pairs(self.inboundFollowers) do
        if QR.Compat.SamePlayer(ik, norm) or QR.Compat.SamePlayer(ik, existKey) then
            rec.mutual = true
            if irec.alias and irec.alias ~= "" then rec.alias = irec.alias end
            for ci = 1, #(irec.chars or {}) do addUniqueChar(rec.chars, irec.chars[ci]) end
            self.inboundFollowers[ik] = nil
            break
        end
    end

    -- Notify peer silently (isProbeOnly=true so offline target gives zero red error)
    local fields = self:BuildSelfFields()
    fields[#fields + 1] = rec.mutual and "1" or "0"
    QR.Comm:SendWhisper(norm, "FLW_REQ", fields, "NORMAL", true)

    QR.Compat.Print(string.format("已关注 |cFF52D1FF%s|r（%s）。对方登任意大小号上线将在关注列表亮灯。",
        rec.alias or QR.Compat.DisplayName(norm), rec.mutual and "已互相关注" or "待对方回关即可跨小号互看"))
    QR.Events:Emit("FOLLOWS_CHANGED", "ADD")
    return true, rec
end

function QR.Follows:UnfollowPlayer(followKey)
    local store = self:GetStore()
    local k, rec = self:FindByChar(followKey)
    if not k or not rec then return false end
    local label = rec.alias or QR.Compat.DisplayName(k)
    store[k] = nil
    QR.Compat.Print("已取消关注 " .. label .. "。")
    QR.Events:Emit("FOLLOWS_CHANGED", "REMOVE")
    return true
end

-- Personal Follow Card (QRF1:...) for sharing all your alts with a friend in 1 line
function QR.Follows:ExportMyCard()
    local me = QR.Compat.GetPlayerFullName()
    local alias = (QR.Identity:GetAlias() or QR.Compat.DisplayName(me)):gsub("|", " ")
    local cls = QR.Compat.GetPlayerClass()
    local charsCSV = QR.Identity:GetMyCharsCSV(MAX_CHARS_PER_FOLLOW)
    if charsCSV == "" then charsCSV = me end
    local body = table.concat({ "1", me, alias, cls, charsCSV }, "|")
    local chk = QR.Compat.ShortHash(body)
    return "QRF1:" .. QR.Compat.Base64Encode(body .. "|" .. chk, true)
end

function QR.Follows:FollowByCard(codeStr)
    if type(codeStr) ~= "string" then return false, "请粘贴关注名片码 (QRF1:...)" end
    local trimmed = QR.Compat.Trim(codeStr)
    if trimmed:sub(1, 5) ~= "QRF1:" then
        return false, "不是有效的关注名片码（需以 QRF1: 开头）"
    end
    local decoded, err = QR.Compat.Base64Decode(trimmed:sub(6))
    if not decoded then return false, "名片码解码失败: " .. tostring(err) end
    local parts = QR.Protocol.Split(decoded, "|")
    if #parts < 6 or parts[1] ~= "1" then return false, "名片码格式不完整" end
    local body = table.concat({ parts[1], parts[2], parts[3], parts[4], parts[5] }, "|")
    if QR.Compat.ShortHash(body) ~= parts[6] then return false, "名片码校验失败" end
    local chars = QR.Protocol.Split(parts[5], ",")
    return self:FollowPlayer(parts[2], parts[3], parts[4], chars)
end

-- 1-Click Invite from Follows List into Virtual Party (5-man) or active Raid!
function QR.Follows:InviteFollowedToVirtualGroup(followKey)
    local _, rec = self:FindByChar(followKey)
    if not rec then return false, "未找到该关注联系人" end
    local targetChar = (rec.online and rec.activeChar) or rec.key
    if not QR.State.raid then
        QR.State:CreateParty("虚拟小队")
    elseif not QR.State:IsLeader() then
        return false, "当前你在他人的虚拟队伍中，无法代发邀请"
    end
    return QR.State:SendVirtualInvite(targetChar, nil, "DPS", rec.activeClass or rec.classFile)
end

-- Silent cross-alt online probe on login & periodically
function QR.Follows:ProbeAllFollows(includeOnline)
    local store = self:GetStore()
    local me = QR.Compat.GetPlayerFullName()
    local fields = self:BuildSelfFields()
    local probed = 0
    for k, rec in pairs(store) do
        if includeOnline or not rec.online then
            local cands = {}
            local seen = {}
            local function addCand(c)
                if not c or c == "" then return end
                local n = QR.Compat.NormalizeName(c)
                if not seen[n] and not QR.Compat.SamePlayer(n, me) and #cands < 4 then
                    seen[n] = true
                    cands[#cands + 1] = n
                end
            end
            addCand(rec.activeChar)
            addCand(k)
            for ci = 1, #(rec.chars or {}) do addCand(rec.chars[ci]) end
            for ci = 1, #cands do
                QR.Comm:SendWhisper(cands[ci], "FLW_HELLO", fields, "NORMAL", true)
                probed = probed + 1
            end
        end
    end
    return probed
end

function QR.Follows:ApplyIncomingPresence(sender, f, replyBack, markMutual)
    local _, rec = self:FindByChar(sender)
    local reportedChars = QR.Protocol.Split(f[9] or "", ",")
    if not rec then
        for ci = 1, #reportedChars do
            _, rec = self:FindByChar(reportedChars[ci])
            if rec then break end
        end
    end
    if not rec then return false end

    local wasOffline = not rec.online
    rec.online = true
    rec.activeChar = sender
    rec.activeClass = (f[3] and f[3] ~= "") and f[3] or rec.activeClass
    if f[2] and f[2] ~= "" then rec.alias = f[2] end
    rec.level = tonumber(f[4]) or rec.level or 0
    rec.xpPct = tonumber(f[5]) or 0
    rec.hpPct = tonumber(f[6]) or 100
    local flags = tonumber(f[7]) or 0
    rec.dead = (flags % 2) >= 1
    rec.inCombat = (math.floor(flags / 2) % 2) >= 1
    rec.inInstance = (math.floor(flags / 4) % 2) >= 1
    rec.inParty = (math.floor(flags / 8) % 2) >= 1
    rec.zone = f[8] or rec.zone or "在线"
    rec.lastSeen = QR.Compat.Now()
    if markMutual then rec.mutual = true end
    rec.chars = rec.chars or {}
    addUniqueChar(rec.chars, sender)
    for ci = 1, #reportedChars do addUniqueChar(rec.chars, reportedChars[ci]) end

    if replyBack then
        local myF = self:BuildSelfFields()
        myF[#myF + 1] = "1" -- confirm I also follow them (mutual!)
        QR.Comm:SendWhisper(sender, "FLW_STATUS", myF, "NORMAL", true)
    end

    if wasOffline and rec.mutual then
        local disp = QR.Compat.DisplayName(sender)
        local label = (rec.alias ~= "" and rec.alias ~= disp) and (rec.alias .. "(" .. disp .. ")") or disp
        QR.Compat.Print(string.format("互关好友 |cFF52D1FF%s|r (Lv.%d · %s) 已上线！", label, rec.level or 0, rec.zone or "在线"))
    end
    QR.Events:Emit("FOLLOWS_CHANGED", "PRESENCE")
    return true
end

function QR.Follows:OnPlayerLogout()
    local store = self:GetStore()
    local me = QR.Compat.GetPlayerFullName()
    local pkt = QR.Protocol.Packetize(QR.Protocol.Encode("FLW_OFF", { me }))[1]
    for _, rec in pairs(store) do
        if rec.online and rec.activeChar and not QR.Compat.SamePlayer(rec.activeChar, me) then
            QR.Compat.SendAddonMessage(QR.Protocol.PREFIX, pkt, "WHISPER", rec.activeChar)
        end
    end
end

function QR.Follows:Init()
    -- Reset ephemeral online flags on login until probes return
    for _, rec in pairs(self:GetStore()) do
        rec.online = false
        rec.inCombat = false
    end

    QR.Comm:RegisterHandler("FLW_REQ", function(sender, f)
        local matched = self:ApplyIncomingPresence(sender, f, true, true)
        if not matched then
            local reportedChars = QR.Protocol.Split(f[9] or "", ",")
            self.inboundFollowers[sender] = {
                key = sender,
                alias = (f[2] and f[2] ~= "") and f[2] or QR.Compat.DisplayName(sender),
                classFile = f[3] or "UNKNOWN",
                chars = reportedChars,
                ts = QR.Compat.Now(),
            }
            QR.Compat.Print(string.format("|cFF52D1FF%s|r 关注了你！打开 /qr「关注」页可一键回关，跨大小号互看在线。",
                self.inboundFollowers[sender].alias))
            QR.Events:Emit("FOLLOWS_CHANGED", "INBOUND")
        end
    end)

    QR.Comm:RegisterHandler("FLW_HELLO", function(sender, f)
        local matched = self:ApplyIncomingPresence(sender, f, true, true)
        if not matched then
            -- If I don't follow them yet, stay silent (privacy!)
            return
        end
    end)

    QR.Comm:RegisterHandler("FLW_STATUS", function(sender, f)
        local isMutual = (f[10] == "1")
        self:ApplyIncomingPresence(sender, f, false, isMutual)
    end)

    QR.Comm:RegisterHandler("FLW_OFF", function(sender)
        local _, rec = self:FindByChar(sender)
        if rec and rec.online then
            rec.online = false
            rec.inCombat = false
            QR.Events:Emit("FOLLOWS_CHANGED", "OFF")
        end
    end)

    -- Gentle 90s re-probe for followed contacts + presence timeout
    self._ticker = QR.Compat.NewTicker(90, function()
        local now = QR.Compat.Now()
        local changed = false
        for _, rec in pairs(self:GetStore()) do
            if rec.online and (now - (rec.lastSeen or 0)) > 210 then
                rec.online = false
                changed = true
            end
        end
        if changed then QR.Events:Emit("FOLLOWS_CHANGED", "TIMEOUT") end
        self:ProbeAllFollows(false)
    end)
end
