local _, QR = ...

QR.Comm = {
    initialized = false,
    isLockedDown = false,
    tokens = 12,
    maxTokens = 12,
    refillPerSec = 10,
    lastRefill = 0,
    queues = { HIGH = {}, NORMAL = {}, BULK = {} },
    suppressedOffline = {},
    offlinePattern = nil,
    handlers = {},
    stats = { sent = 0, received = 0, droppedLockdown = 0 },
}

local function buildOfflinePattern()
    local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local pat = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    pat = pat:gsub("%%%%s", "(.+)")
    return "^" .. pat .. "$"
end

function QR.Comm:Init()
    if self.initialized then return end
    self.initialized = true
    self.lastRefill = QR.Compat.Now()
    self.offlinePattern = buildOfflinePattern()

    QR.Compat.RegisterAddonPrefix(QR.Protocol.PREFIX)

    QR.Compat.AddChatFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        return self:HandleSystemMessage(msg)
    end)

    self.ticker = QR.Compat.NewTicker(0.1, function()
        self:PumpQueue()
    end)
end

function QR.Comm:HandleSystemMessage(msg)
    if type(msg) ~= "string" then return false end
    local now = QR.Compat.Now()
    local hasAny = false
    for k, rec in pairs(self.suppressedOffline) do
        if rec.expire <= now then
            self.suppressedOffline[k] = nil
        else
            hasAny = true
        end
    end
    if not hasAny then return false end

    local extracted = self.offlinePattern and msg:match(self.offlinePattern) or nil
    if not extracted then
        extracted = msg:match("未找到名为[\"“']?([^\"”'。]+)[\"”']?的在线玩家")
            or msg:match("No player named '([^']+)' is currently playing")
    end
    if not extracted then
        -- Friendly warning if RL manually typed an opposite-faction character name
        local wrongFaction = (type(ERR_CHAT_WRONG_FACTION) == "string" and ERR_CHAT_WRONG_FACTION ~= "" and msg == ERR_CHAT_WRONG_FACTION)
            or msg:find("敌对阵营", 1, true)
            or msg:find("different faction", 1, true)
        if wrongFaction then
            QR.Compat.PrintError("无法向对立阵营玩家发送虚拟邀请（联盟与部落不支持跨阵营组队）。")
            return false
        end
        return false
    end

    local short = QR.Compat.ShortName(extracted)
    local disp = QR.Compat.DisplayName(extracted)
    local rec = self.suppressedOffline[short] or self.suppressedOffline[disp] or self.suppressedOffline[extracted]
    if rec then
        if QR.State and QR.State.OnWhisperTargetOffline and not rec.isProbeOnly then
            QR.State:OnWhisperTargetOffline(rec.fullTarget)
        end
        return true
    end
    return false
end

function QR.Comm:TrackOutboundWhisper(target, isProbeOnly)
    local now = QR.Compat.Now()
    local short = QR.Compat.ShortName(target)
    local disp = QR.Compat.DisplayName(target)
    local rec = { expire = now + 4.5, fullTarget = target, isProbeOnly = isProbeOnly and true or false }
    self.suppressedOffline[short] = rec
    self.suppressedOffline[disp] = rec
    self.suppressedOffline[target] = rec
end

function QR.Comm:RegisterHandler(msgType, fn)
    self.handlers[msgType] = fn
end

function QR.Comm:Enqueue(priority, chatType, target, packet, isProbeOnly)
    local q = self.queues[priority] or self.queues.NORMAL
    q[#q + 1] = { chatType = chatType, target = target, packet = packet, isProbeOnly = isProbeOnly }
end

function QR.Comm:SendWhisper(target, msgType, fields, priority, isProbeOnly)
    if not target or target == "" then return false end
    if QR.Compat.SamePlayer(target, QR.Compat.GetPlayerFullName()) then
        return false
    end
    if QR.State and QR.State.isDemoMode then
        return true
    end
    local encoded = QR.Protocol.Encode(msgType, fields)
    local packets = QR.Protocol.Packetize(encoded)
    local prio = priority or "NORMAL"
    for i = 1, #packets do
        self:Enqueue(prio, "WHISPER", target, packets[i], isProbeOnly)
    end
    self:PumpQueue()
    return true
end

-- Smart routing: automatically delivers to the member's currently online alt if playing alt!
function QR.Comm:GetMemberReachableTarget(member)
    if not member then return nil end
    if member.status == "alt_online" and member.activeChar and member.activeChar ~= "" then
        return member.activeChar
    end
    if member.status == "online" or member.status == "busy" then
        return member.key
    end
    return nil
end

function QR.Comm:SendToMember(member, msgType, fields, priority)
    local target = self:GetMemberReachableTarget(member)
    if not target then return false end
    return self:SendWhisper(target, msgType, fields, priority)
end

function QR.Comm:BroadcastToMembers(membersMap, msgType, fields, priority, skipKey)
    if QR.State and QR.State.isDemoMode then return 0 end
    local me = QR.Compat.GetPlayerFullName()
    local encoded = QR.Protocol.Encode(msgType, fields)
    local packets = QR.Protocol.Packetize(encoded)
    local prio = priority or "NORMAL"
    local count = 0
    for key, m in pairs(membersMap) do
        local target = self:GetMemberReachableTarget(m)
        if target
            and not QR.Compat.SamePlayer(key, me)
            and not QR.Compat.SamePlayer(target, me)
            and (not skipKey or (not QR.Compat.SamePlayer(key, skipKey) and not QR.Compat.SamePlayer(target, skipKey))) then
            for i = 1, #packets do
                self:Enqueue(prio, "WHISPER", target, packets[i], false)
            end
            count = count + 1
        end
    end
    self:PumpQueue()
    return count
end

function QR.Comm:DequeueNext()
    if #self.queues.HIGH > 0 then return table.remove(self.queues.HIGH, 1) end
    if #self.queues.NORMAL > 0 then return table.remove(self.queues.NORMAL, 1) end
    if #self.queues.BULK > 0 then return table.remove(self.queues.BULK, 1) end
    return nil
end

function QR.Comm:GetQueueDepth()
    return #self.queues.HIGH + #self.queues.NORMAL + #self.queues.BULK
end

function QR.Comm:PumpQueue()
    local now = QR.Compat.Now()
    local dt = math.max(0, now - self.lastRefill)
    self.lastRefill = now
    self.tokens = math.min(self.maxTokens, self.tokens + dt * self.refillPerSec)

    local sentThisTick = 0
    while self.tokens >= 1 and sentThisTick < 5 do
        local item = self:DequeueNext()
        if not item then break end

        if item.chatType == "WHISPER" and item.target then
            self:TrackOutboundWhisper(item.target, item.isProbeOnly)
        end

        local ok, lockedDown = QR.Compat.SendAddonMessage(QR.Protocol.PREFIX, item.packet, item.chatType, item.target)
        if lockedDown then
            self.isLockedDown = true
            self.stats.droppedLockdown = self.stats.droppedLockdown + 1
            self.queues.BULK = {}
            break
        elseif ok then
            self.isLockedDown = false
            self.tokens = self.tokens - 1
            self.stats.sent = self.stats.sent + 1
            sentThisTick = sentThisTick + 1
        else
            self.tokens = self.tokens - 1
            sentThisTick = sentThisTick + 1
        end
    end
end

function QR.Comm:OnAddonMessage(prefix, message, channel, sender)
    if prefix ~= QR.Protocol.PREFIX then return end
    if not sender or sender == "" then return end

    local fullPayload = QR.Protocol.FeedPacket(sender, message)
    if not fullPayload then return end

    local msgType, fields = QR.Protocol.Decode(fullPayload)
    if not msgType then return end

    self.stats.received = self.stats.received + 1
    local normalizedSender = QR.Compat.NormalizeName(sender)
    local fn = self.handlers[msgType]
    if fn then
        local ok, err = pcall(fn, normalizedSender, fields, channel)
        if not ok then
            QR.Compat.PrintError("处理协议消息 [" .. tostring(msgType) .. "] 异常: " .. tostring(err))
        end
    end
end
