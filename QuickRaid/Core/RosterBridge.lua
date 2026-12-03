local _, QR = ...

-- Alt-Aware Real-Raid Bridge (22:00 Two-Stage Launch Engine)
-- Stage 1: Smart Call-to-Arms -> prompts ALT_ONLINE players on their active alt to switch to main,
--          prompts quest-party players to leave party, primes auto-accept for ready mains!
-- Stage 2: Seed 1-4 ready mains -> ConvertToRaid() at 2 members
-- Stage 3: Mode A (0.45s throttle) / Mode B (Hardware Click fallback QuickRaidHardwareInviteBtn)
-- Stage 4: SetRaidSubgroup / SwapRaidSubgroup exact subgroup reconciler (10/20/25/40)
QR.Bridge = {
    stage = "IDLE",
    queue = {},
    queueByKey = {},
    autoTicker = nil,
    syncTicker = nil,
    syncStepsLeft = 0,
    callSentAt = 0,
}

function QR.Bridge:Init()
    QR.Comm:RegisterHandler("CALL", function(sender, f)
        local raid = QR.State.raid
        if not raid or not QR.Compat.SamePlayer(sender, raid.leader) or f[1] ~= raid.id then return end

        QR.Compat.PlaySound("READY_CHECK")
        local inParty = QR.Compat.IsInRealPartyOnly()
        local myM = QR.State:GetMyMember()
        QR.Events:Emit("CALL_RECEIVED", {
            leader = sender,
            raidTitle = raid.title,
            raidSize = raid.size,
            note = f[2] or "活动时间到，正在开始真进组！",
            inParty = inParty,
            myGroup = (myM and myM.group) or 1,
        })
        QR.Comm:SendWhisper(sender, "CALL_ACK", { raid.id, inParty and "in_party" or "ready" }, "HIGH")
    end)

    QR.Comm:RegisterHandler("CALL_ACK", function(sender, f)
        local raid = QR.State.raid
        if not raid or not QR.State:IsLeader() or f[1] ~= raid.id then return end
        local status = f[2] or "ready"
        local item = self:FindQueueItem(sender)
        if item then
            if status == "ready" then
                if item.state == "retry_party" or item.state == "alt_switching" then
                    item.state = "pending"
                    item.note = "大号已就绪待拉"
                end
            elseif status == "in_party" then
                if item.state ~= "joined" then
                    item.state = "retry_party"
                    item.note = "正在任务小队 · 待退队"
                end
            elseif status == "switching_main" then
                if item.state ~= "joined" then
                    item.state = "alt_switching"
                    item.note = "正在切回大号..."
                end
            elseif status == "delay1m" then
                if item.state ~= "joined" then
                    item.state = "delayed"
                    item.note = "交任务中 · 1分钟后补邀"
                end
            end
            QR.Events:Emit("LAUNCH_CHANGED")
        end
    end)
end

function QR.Bridge:FindQueueItem(nameOrKey)
    if not nameOrKey then return nil end
    local norm = QR.Compat.NormalizeName(nameOrKey)
    if self.queueByKey[norm] then return self.queueByKey[norm] end
    for i = 1, #self.queue do
        local q = self.queue[i]
        if QR.Compat.SamePlayer(q.key, nameOrKey) or (q.activeChar and QR.Compat.SamePlayer(q.activeChar, nameOrKey)) then
            return q
        end
    end
    return nil
end

function QR.Bridge:GetRealRaidMemberSet()
    local set = {}
    local n = QR.Compat.GetNumRealGroupMembers()
    if n <= 0 then return set end
    if QR.Compat.IsInRealRaid() then
        for i = 1, n do
            local name = QR.Compat.GetRaidRosterInfo(i)
            if name then set[QR.Compat.NormalizeName(name)] = true end
        end
    else
        set[QR.Compat.GetPlayerFullName()] = true
        for i = 1, n - 1 do
            if UnitName then
                local uName, uRealm = UnitName("party" .. i)
                if uName then
                    local full = (uRealm and uRealm ~= "") and (uName .. "-" .. uRealm) or QR.Compat.NormalizeName(uName)
                    set[full] = true
                end
            end
        end
    end
    return set
end

function QR.Bridge:BuildQueue()
    local raid = QR.State.raid
    if not raid or not QR.State:IsLeader() then return end

    local me = QR.Compat.GetPlayerFullName()
    local inReal = self:GetRealRaidMemberSet()
    local oldByKey = self.queueByKey
    self.queue = {}
    self.queueByKey = {}

    local ordered = {}
    for _, m in pairs(raid.members) do
        if not QR.Compat.SamePlayer(m.key, me) then
            ordered[#ordered + 1] = m
        end
    end
    table.sort(ordered, function(a, b)
        local function score(x)
            if x.status == "online" and not x.inParty then return 1 end
            if x.status == "busy" then return 2 end
            if x.status == "noaddon" then return 3 end
            if x.inParty then return 4 end
            if x.status == "alt_online" then return 5 end
            return 6 -- waiting / offline
        end
        local sa, sb = score(a), score(b)
        if sa ~= sb then return sa < sb end
        if a.group ~= b.group then return a.group < b.group end
        return (a.slot or 1) < (b.slot or 1)
    end)

    for i = 1, #ordered do
        local m = ordered[i]
        local prev = oldByKey[m.key]
        local state, note
        if inReal[m.key] then
            state, note = "joined", "已进入真实团队"
        elseif m.status == "alt_online" then
            state = "alt_switching"
            note = "玩小号:" .. QR.Compat.DisplayName(m.activeChar or "?") .. " · 需切大号"
        elseif m.status == "offline" or m.status == "waiting" then
            state, note = "skipped_offline", (m.status == "waiting" and "尚未上线（可单邀）" or "离线跳过（可单邀）")
        elseif m.inParty then
            state, note = "retry_party", "正在任务小队 · 待退队"
        elseif prev and prev.state == "sent" then
            state, note = "sent", "已发真邀请 · 等待接组"
        elseif prev and prev.state == "delayed" then
            state, note = "delayed", "交任务中 · 稍后补邀"
        else
            state = "pending"
            note = (m.status == "noaddon") and "无插件占位 · 待发送" or "大号在线 · 待发送"
        end
        local item = {
            key = m.key,
            name = m.name,
            alias = m.alias or "",
            classFile = m.classFile,
            targetGroup = m.group,
            activeChar = m.activeChar,
            isNoAddon = (m.status == "noaddon"),
            state = state,
            note = note,
        }
        self.queue[#self.queue + 1] = item
        self.queueByKey[m.key] = item
    end

    QR.Events:Emit("LAUNCH_CHANGED")
end

-- Called when an alt player switches back to their scheduled main!
function QR.Bridge:OnMemberMainReady(mainKey)
    local item = self:FindQueueItem(mainKey)
    if item and (item.state == "alt_switching" or item.state == "skipped_offline") then
        item.state = "pending"
        item.activeChar = nil
        item.note = "大号刚切回 · 可立即拉人！"
        QR.Events:Emit("LAUNCH_CHANGED")
    end
end

-- Step 1A: Prompt ONLY alt players to switch back to their scheduled mains (great at T-10m!)
function QR.Bridge:PromptAllAltsToSwitch(note)
    local raid = QR.State.raid
    if not raid or not QR.State:IsLeader() then return 0 end
    local count = 0
    for _, m in pairs(raid.members) do
        if m.status == "alt_online" and m.activeChar then
            local msg = note or string.format("活动【%s】即将开组，请切回排班大号【%s】准备进团！", raid.title, m.name)
            QR.Comm:SendWhisper(m.activeChar, "SWITCH_MAIN", { raid.id, m.key, msg }, "HIGH")
            count = count + 1
        end
    end
    QR.Compat.Print(count > 0 and string.format("已向 %d 名正在玩小号的团员发出「切大号弹窗提醒」！", count) or "当前没有正在玩小号的团员。")
    return count
end

-- Step 1B: Full Call-to-Arms (smartly splits: SWITCH_MAIN to alts, CALL to online mains!)
function QR.Bridge:StartCallToArms(note)
    local raid = QR.State.raid
    if not raid or not QR.State:IsLeader() then return false end
    self:StopAutoTicker()
    self:BuildQueue()
    self.stage = "CALLING"
    self.callSentAt = QR.Compat.Now()

    local me = QR.Compat.GetPlayerFullName()
    local altCount, mainCount = 0, 0
    for k, m in pairs(raid.members) do
        if not QR.Compat.SamePlayer(k, me) then
            if m.status == "alt_online" and m.activeChar then
                local msg = note or string.format("活动【%s】开始开组，请立即切回大号【%s】！", raid.title, m.name)
                QR.Comm:SendWhisper(m.activeChar, "SWITCH_MAIN", { raid.id, m.key, msg }, "HIGH")
                altCount = altCount + 1
            elseif m.status == "online" or m.status == "busy" then
                QR.Comm:SendWhisper(k, "CALL", { raid.id, note or "开组时间到，准备真进组！" }, "HIGH")
                mainCount = mainCount + 1
            end
        end
    end
    QR.Compat.Print(string.format("集合号已吹响：已通知 %d 名大号待命，并向 %d 名小号发送切大号弹窗！", mainCount, altCount))
    QR.Events:Emit("LAUNCH_CHANGED")
    return true
end

function QR.Bridge:NeedsConvertToRaid()
    if QR.Compat.IsInRealRaid() then return false end
    return QR.Compat.GetNumRealGroupMembers() >= 2
end

function QR.Bridge:TryConvertToRaid()
    if QR.Compat.IsInRealRaid() then return true end
    if QR.Compat.GetNumRealGroupMembers() < 2 then
        return false, "需要至少 2 人在真实小队中才能转为团队"
    end
    local ok, err = QR.Compat.ConvertToRaid()
    if ok then
        QR.Compat.Print("已转为真实团队（ConvertToRaid），继续批量拉人！")
        self.stage = "INVITING"
        QR.Events:Emit("LAUNCH_CHANGED")
    else
        QR.Compat.PrintError("自动转团受限，请手动点击「转为团队」: " .. tostring(err))
    end
    return ok, err
end

function QR.Bridge:GetNextPendingItem()
    for i = 1, #self.queue do
        if self.queue[i].state == "pending" then return self.queue[i], i end
    end
    for i = 1, #self.queue do
        if self.queue[i].state == "retry_party" then return self.queue[i], i end
    end
    return nil, nil
end

function QR.Bridge:GetProgressCounts()
    local total = #self.queue
    local joined, sent, pending, altWait, retry, skipped = 0, 0, 0, 0, 0, 0
    for i = 1, total do
        local st = self.queue[i].state
        if st == "joined" then joined = joined + 1
        elseif st == "sent" then sent = sent + 1
        elseif st == "pending" then pending = pending + 1
        elseif st == "alt_switching" then altWait = altWait + 1
        elseif st == "retry_party" or st == "delayed" then retry = retry + 1
        else skipped = skipped + 1 end
    end
    return total, joined, sent, pending, altWait, retry, skipped
end

function QR.Bridge:InviteSingle(item, isHardwareClick)
    if not item then return false, "NO_ITEM" end
    if self:NeedsConvertToRaid() then
        self:TryConvertToRaid()
        if not QR.Compat.IsInRealRaid() and QR.Compat.GetNumRealGroupMembers() >= 5 then
            return false, "NEED_CONVERT"
        end
    end
    if QR.State.isDemoMode then
        item.state = "joined"
        item.note = "已进真团 (演示)"
        if self.stage == "IDLE" or self.stage == "CALLING" then self.stage = "INVITING" end
        QR.Events:Emit("LAUNCH_CHANGED")
        return true
    end

    local ok, err = QR.Compat.InviteUnit(item.key)
    if not ok then
        if not isHardwareClick then
            QR.State.db.settings.launchMode = "hw"
            self:StopAutoTicker()
            QR.Compat.PrintError("检测到客户端限制定时器拉人，已自动切至「模式 B：硬件连点保底」，请连续点击开组按钮！")
            QR.Events:Emit("LAUNCH_CHANGED")
        end
        return false, err
    end

    item.state = "sent"
    item.note = "已发真邀请 · 等待接组"
    self.stage = QR.Compat.IsInRealRaid() and "INVITING" or "SEEDING"
    QR.Events:Emit("LAUNCH_CHANGED")
    return true
end

function QR.Bridge:StopAutoTicker()
    if self.autoTicker and self.autoTicker.Cancel then self.autoTicker:Cancel() end
    self.autoTicker = nil
end

function QR.Bridge:OnLaunchButtonClick()
    if not QR.State.raid or not QR.State:IsLeader() then return end
    if #self.queue == 0 then self:BuildQueue() end

    if self:NeedsConvertToRaid() then
        self:TryConvertToRaid()
        return
    end

    local mode = QR.State.db.settings.launchMode or "auto"
    local nextItem = self:GetNextPendingItem()
    if not nextItem then
        QR.Compat.Print("当前所有就位大号已邀请完毕！可在真团集结后点击「一键同步小队」。")
        self.stage = "SYNCING"
        QR.Events:Emit("LAUNCH_CHANGED")
        return
    end

    self:InviteSingle(nextItem, true)
    if mode == "hw" then return end

    self:StopAutoTicker()
    self.autoTicker = QR.Compat.NewTicker(0.45, function()
        if not QR.State.raid or not QR.State:IsLeader() then self:StopAutoTicker(); return end
        if self:NeedsConvertToRaid() then self:TryConvertToRaid(); return end
        if not QR.Compat.IsInRealRaid() and not QR.State.isDemoMode then
            local _, joined, sent = self:GetProgressCounts()
            if (joined + sent) >= 4 then return end
        end
        local nxt = self:GetNextPendingItem()
        if not nxt then
            self:StopAutoTicker()
            self.stage = "SYNCING"
            QR.Events:Emit("LAUNCH_CHANGED")
            return
        end
        self:InviteSingle(nxt, false)
    end)
end

function QR.Bridge:OnRealRosterUpdate()
    if not QR.State.raid then return end
    if QR.State:IsLeader() and #self.queue > 0 then
        local inReal = self:GetRealRaidMemberSet()
        for i = 1, #self.queue do
            local item = self.queue[i]
            if inReal[item.key] and item.state ~= "joined" then
                item.state = "joined"
                item.note = "已进入真实团队"
            end
        end
        if (self.stage == "SEEDING" or self.stage == "CALLING") and self:NeedsConvertToRaid() then
            self:TryConvertToRaid()
        end
        QR.Events:Emit("LAUNCH_CHANGED")
    end
end

function QR.Bridge:OnRealPartyInviteRequest(senderName)
    if QR.Compat.IsInCombat() then return false end

    local raid = QR.State.raid
    if raid and not QR.State:IsLeader() and not QR.State.isDemoMode and QR.State.db.settings.autoAcceptFromLeader then
        if QR.Compat.SamePlayer(senderName, raid.leader) then
            local ok = QR.Compat.AcceptGroup()
            if ok then
                if StaticPopup_Hide then pcall(StaticPopup_Hide, "PARTY_INVITE") end
                local roleWord = QR.State:IsPartyMode() and "队长" or "团长"
                QR.Compat.Print(string.format("已自动接受%s [%s] 的真实组队邀请！", roleWord, QR.Compat.DisplayName(senderName)))
                return true
            end
        end
    end

    if QR.Follows and QR.State.db.settings.autoAcceptFromMutualFollow then
        if QR.Follows:IsMutualFollow(senderName) then
            local ok = QR.Compat.AcceptGroup()
            if ok then
                if StaticPopup_Hide then pcall(StaticPopup_Hide, "PARTY_INVITE") end
                QR.Compat.Print(string.format("已自动接受互关好友 [%s] 的真实组队邀请！", QR.Compat.DisplayName(senderName)))
                return true
            end
        end
    end
    return false
end

function QR.Bridge:SyncOneSubgroupStep()
    local raid = QR.State.raid
    if not raid then return "NO_RAID", "当前无虚拟活动" end
    if QR.State.isDemoMode then
        self.stage = "DONE"
        QR.Events:Emit("LAUNCH_CHANGED")
        return "DONE", "演示模式已完成小队归位"
    end
    if QR.Compat.IsInCombat() then return "BLOCKED_COMBAT", "战斗中无法调整小队，请脱战后重试" end
    if not QR.Compat.IsInRealRaid() then return "NOT_IN_RAID", "当前尚未处于真实团队中" end
    if not QR.Compat.IsRealGroupLeaderOrAssist() then return "NO_PERM", "需要真实团队团长或助理权限" end

    local maxG = QR.State:GetMaxGroups()
    local targetMap = {}
    for _, m in pairs(raid.members) do
        targetMap[QR.Compat.NormalizeName(m.key)] = math.max(1, math.min(maxG, m.group or 1))
    end

    local realMembers = {}
    local groupCounts = { 0, 0, 0, 0, 0, 0, 0, 0 }
    local totalReal = QR.Compat.GetNumRealGroupMembers()

    for i = 1, totalReal do
        local name, _, subgroup = QR.Compat.GetRaidRosterInfo(i)
        if name and subgroup then
            local key = QR.Compat.NormalizeName(name)
            realMembers[#realMembers + 1] = { index = i, key = key, name = name, subgroup = subgroup }
            groupCounts[subgroup] = (groupCounts[subgroup] or 0) + 1
        end
    end

    for i = 1, #realMembers do
        local rm = realMembers[i]
        local desired = targetMap[rm.key]
        if desired and rm.subgroup ~= desired then
            if (groupCounts[desired] or 0) < 5 then
                local ok, err = QR.Compat.SetRaidSubgroup(rm.index, desired)
                if ok then return "MOVED", string.format("移动 %s -> 第 %d 队", QR.Compat.DisplayName(rm.name), desired) end
                return "ERROR", tostring(err)
            else
                for j = 1, #realMembers do
                    local occ = realMembers[j]
                    if occ.subgroup == desired and targetMap[occ.key] ~= desired then
                        local ok, err = QR.Compat.SwapRaidSubgroup(rm.index, occ.index)
                        if ok then return "MOVED", string.format("互换 %s <-> %s", QR.Compat.DisplayName(rm.name), QR.Compat.DisplayName(occ.name)) end
                        return "ERROR", tostring(err)
                    end
                end
            end
        end
    end

    return "DONE", "所有在团成员已按虚拟排班精准归位！"
end

function QR.Bridge:StartSubgroupSync()
    if self.syncTicker and self.syncTicker.Cancel then self.syncTicker:Cancel() end
    self.syncTicker = nil
    self.syncStepsLeft = 45

    local status, detail = self:SyncOneSubgroupStep()
    if status == "DONE" then
        self.stage = "DONE"
        QR.Compat.Print(detail)
        QR.Events:Emit("LAUNCH_CHANGED")
        return true
    elseif status ~= "MOVED" then
        QR.Compat.PrintError("同步小队失败: " .. tostring(detail))
        return false
    end

    self.stage = "SYNCING"
    QR.Events:Emit("LAUNCH_CHANGED")
    self.syncTicker = QR.Compat.NewTicker(0.22, function()
        self.syncStepsLeft = self.syncStepsLeft - 1
        if self.syncStepsLeft <= 0 then
            self.syncTicker:Cancel(); self.syncTicker = nil; return
        end
        local st, msg = self:SyncOneSubgroupStep()
        if st == "DONE" then
            self.syncTicker:Cancel(); self.syncTicker = nil
            self.stage = "DONE"
            QR.Compat.Print(msg)
            QR.Events:Emit("LAUNCH_CHANGED")
        elseif st ~= "MOVED" then
            self.syncTicker:Cancel(); self.syncTicker = nil
            QR.Compat.PrintError("同步小队中断: " .. tostring(msg))
        end
    end)
    return true
end
