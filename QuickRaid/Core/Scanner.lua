local _, QR = ...

-- RL Idle Roster Auto-Discovery Scanner (挂机自动巡检引擎)
-- Gently probes unconnected members on the activity roster (and their knownAlts!)
-- with strict rate-limiting and silent offline error suppression so RL can AFK
-- and watch roster members light up automatically as soon as they log online!
QR.Scanner = {
    enabled = true,
    intervalSec = 75,
    lastScanAt = 0,
    lastProbeCount = 0,
    ticker = nil,
}

function QR.Scanner:Init()
    self.enabled = QR.State.db.settings.autoScanEnabled ~= false
    self.ticker = QR.Compat.NewTicker(15, function()
        self:Tick()
    end)
end

function QR.Scanner:SetEnabled(val)
    self.enabled = val and true or false
    if QR.State.db and QR.State.db.settings then
        QR.State.db.settings.autoScanEnabled = self.enabled
    end
    if self.enabled then
        self:ScanNow()
    end
    QR.Events:Emit("STATE_CHANGED", "SCANNER")
end

function QR.Scanner:Tick()
    if not self.enabled then return end
    if not QR.State.raid or not QR.State:IsLeader() or QR.State.isDemoMode then return end
    if QR.Compat.IsInCombat() or QR.Comm.isLockedDown then return end
    local now = QR.Compat.Now()
    if (now - self.lastScanAt) < self.intervalSec then return end
    self:ScanNow()
end

-- Run one safe low-rate discovery pass for unconnected members (main + up to 2 knownAlts each)
function QR.Scanner:ScanNow()
    local raid = QR.State.raid
    if not raid or not QR.State:IsLeader() then return 0 end
    if QR.State.isDemoMode then
        self.lastScanAt = QR.Compat.Now()
        self.lastProbeCount = 0
        return 0
    end
    if QR.Compat.IsInCombat() or QR.Comm.isLockedDown then return 0 end

    local me = QR.Compat.GetPlayerFullName()
    local total, online, busy = QR.State:GetMemberCount()
    local leaderMember = QR.State:GetMyMember()
    local leaderClass = leaderMember and leaderMember.classFile or "WARRIOR"
    local team = raid.teamId and QR.State.db.ownedTeams[raid.teamId] or QR.Identity:GetActiveOwnedTeam()
    local teamId = team and team.teamId or (raid.teamId or "")
    local teamName = team and team.teamName or ""

    local probes = 0
    local maxProbesPerRound = 45 -- Safe upper bound to respect Blizzard throttle

    for key, m in pairs(raid.members) do
        if probes >= maxProbesPerRound then break end
        if not QR.Compat.SamePlayer(key, me)
            and (m.status == "waiting" or m.status == "offline") then
            -- 1. Probe scheduled main character
            QR.Comm:SendWhisper(key, "INV", {
                raid.id,
                raid.title,
                tostring(raid.size),
                raid.startTime,
                tostring(m.group or 1),
                tostring(total),
                tostring(online + busy),
                leaderClass,
                teamId,
                teamName,
                m.key,
                m.alias or "",
            }, "BULK", true) -- isProbeOnly=true -> silently suppress offline red text
            probes = probes + 1

            -- 2. Also probe up to 2 known alts (default-enabled for RL addressing!)
            local alts = {}
            local seen = { [key] = true }
            if type(m.knownAlts) == "table" then
                for i = 1, #m.knownAlts do
                    local ak = QR.Compat.NormalizeName(m.knownAlts[i])
                    if ak ~= "" and not seen[ak] then
                        seen[ak] = true
                        alts[#alts + 1] = ak
                    end
                end
            end
            local dirAlts = QR.Identity:GetKnownAltsForMain(teamId, key)
            for i = 1, #dirAlts do
                if not seen[dirAlts[i]] then
                    seen[dirAlts[i]] = true
                    alts[#alts + 1] = dirAlts[i]
                end
            end

            for i = 1, math.min(2, #alts) do
                if probes >= maxProbesPerRound then break end
                QR.Comm:SendWhisper(alts[i], "INV", {
                    raid.id,
                    raid.title,
                    tostring(raid.size),
                    raid.startTime,
                    tostring(m.group or 1),
                    tostring(total),
                    tostring(online + busy),
                    leaderClass,
                    teamId,
                    teamName,
                    m.key, -- Tells the alt which scheduled main slot they are being invited for!
                    m.alias or "",
                }, "BULK", true)
                probes = probes + 1
            end
        end
    end

    self.lastScanAt = QR.Compat.Now()
    self.lastProbeCount = probes
    QR.Events:Emit("STATE_CHANGED", "SCAN_PASS")
    return probes
end
