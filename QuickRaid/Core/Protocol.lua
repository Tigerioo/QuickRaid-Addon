local _, QR = ...

QR.Protocol = {}

QR.Protocol.PREFIX = "QRaid1"
QR.Protocol.VERSION = 2
QR.Protocol.MAX_PAYLOAD = 240 -- Safe margin under WoW's 255-byte SendAddonMessage cap

local CLASS_TO_CODE = {
    WARRIOR = "W", MAGE = "M", PRIEST = "P", ROGUE = "R",
    HUNTER = "H", WARLOCK = "K", DRUID = "D", PALADIN = "L",
    SHAMAN = "S", DEATHKNIGHT = "X", MONK = "N", UNKNOWN = "U",
}
local CODE_TO_CLASS = {}
for k, v in pairs(CLASS_TO_CODE) do CODE_TO_CLASS[v] = k end

local ROLE_TO_CODE = { TANK = "T", HEALER = "H", DPS = "D" }
local CODE_TO_ROLE = { T = "TANK", H = "HEALER", D = "DPS" }

local STATUS_TO_CODE = {
    online = "O",
    alt_online = "A",
    busy = "B",
    offline = "F",
    noaddon = "N",
    waiting = "W",
}
local CODE_TO_STATUS = {}
for k, v in pairs(STATUS_TO_CODE) do CODE_TO_STATUS[v] = k end

local function escapeField(str)
    if str == nil then return "" end
    local s = tostring(str)
    s = s:gsub("\\", "\\\\")
    s = s:gsub("|", "\\p")
    s = s:gsub(";", "\\s")
    s = s:gsub(",", "\\c")
    s = s:gsub("[\r\n]", " ")
    return s
end

local function unescapeField(str)
    if str == nil or str == "" then return "" end
    return (str:gsub("\\(.)", function(ch)
        if ch == "p" then return "|" end
        if ch == "s" then return ";" end
        if ch == "c" then return "," end
        if ch == "\\" then return "\\" end
        return ch
    end))
end

local function splitChar(str, sep)
    local out = {}
    if not str or str == "" then return out end
    local start = 1
    local len = #str
    while true do
        local pos = str:find(sep, start, true)
        if not pos then
            out[#out + 1] = str:sub(start, len)
            break
        end
        out[#out + 1] = str:sub(start, pos - 1)
        start = pos + 1
    end
    return out
end

function QR.Protocol.Split(str, sep)
    return splitChar(str, sep)
end

function QR.Protocol.Encode(msgType, fields)
    local parts = { tostring(QR.Protocol.VERSION), tostring(msgType) }
    if fields then
        for i = 1, #fields do
            parts[#parts + 1] = escapeField(fields[i])
        end
    end
    return table.concat(parts, "|")
end

function QR.Protocol.Decode(raw)
    if type(raw) ~= "string" or raw == "" then return nil end
    local parts = splitChar(raw, "|")
    local ver = tonumber(parts[1])
    if not ver or ver ~= QR.Protocol.VERSION then
        return nil
    end
    local msgType = parts[2]
    if not msgType or msgType == "" then return nil end
    local fields = {}
    for i = 3, #parts do
        fields[#fields + 1] = unescapeField(parts[i])
    end
    return msgType, fields
end

-- Compact 3-layer identity + optional map & telemetry wire format per member:
-- 1..12: key, cls, role, group, slot, status, flags, rc, alias, activeChar, activeCls, zone
-- 13..15: mapID, mapX(0..999), mapY(0..999)
-- 16..18: level, xpPct, hpPct
function QR.Protocol.EncodeMember(m)
    local flags = (m.inParty and 1 or 0)
        + (m.inInstance and 2 or 0)
        + (m.isAFK and 4 or 0)
        + (m.isAssist and 8 or 0)
        + (m.unverifiedAlt and 16 or 0)
        + (m.dead and 32 or 0)
        + (m.inCombat and 64 or 0)
    local rc = m.readyState == "ready" and "Y"
        or (m.readyState == "late" and "L"
        or (m.readyState == "declined" and "X" or ""))
    local zone = tostring(m.zone or "")
    if #zone > 30 then zone = zone:sub(1, 30) end
    local alias = tostring(m.alias or "")
    if #alias > 24 then alias = alias:sub(1, 24) end

    local parts = {
        escapeField(m.key),
        CLASS_TO_CODE[m.classFile] or "U",
        ROLE_TO_CODE[m.role] or "D",
        tostring(m.group or 1),
        tostring(m.slot or 1),
        STATUS_TO_CODE[m.status] or "W",
        tostring(flags),
        rc,
        escapeField(alias),
        escapeField(m.activeChar or ""),
        CLASS_TO_CODE[m.activeClass] or "",
        escapeField(zone),
    }
    local hasLoc = (m.mapID and m.mapID > 0 and m.mapX and m.mapY)
    local hasTelem = (m.level and m.level > 0) or (m.hpPct ~= nil)
    if hasLoc or hasTelem then
        parts[13] = hasLoc and tostring(math.floor(m.mapID)) or ""
        parts[14] = hasLoc and tostring(math.max(0, math.min(999, math.floor(m.mapX * 999 + 0.5)))) or ""
        parts[15] = hasLoc and tostring(math.max(0, math.min(999, math.floor(m.mapY * 999 + 0.5)))) or ""
    end
    if hasTelem then
        parts[16] = tostring(math.floor(m.level or 0))
        parts[17] = tostring(math.floor(m.xpPct or 0))
        parts[18] = tostring(math.floor(m.hpPct ~= nil and m.hpPct or 100))
    end
    return table.concat(parts, ",")
end

function QR.Protocol.DecodeMember(str)
    if not str or str == "" then return nil end
    local p = splitChar(str, ",")
    if #p < 6 then return nil end
    local flags = tonumber(p[7]) or 0
    local rcMap = { Y = "ready", L = "late", X = "declined" }
    local key = unescapeField(p[1])
    if key == "" then return nil end
    local activeChar = unescapeField(p[10] or "")
    if activeChar == "" then activeChar = nil end
    local activeClass = (p[11] and p[11] ~= "") and (CODE_TO_CLASS[p[11]] or "UNKNOWN") or nil
    local mapID = tonumber(p[13])
    local mapXInt = tonumber(p[14])
    local mapYInt = tonumber(p[15])
    local mapX = (mapID and mapID > 0 and mapXInt) and (mapXInt / 999) or nil
    local mapY = (mapID and mapID > 0 and mapYInt) and (mapYInt / 999) or nil
    if not mapX or not mapY then mapID = nil end
    local level = tonumber(p[16]) or 0
    local xpPct = tonumber(p[17]) or 0
    local hpPct = tonumber(p[18])

    return {
        key = key,
        name = QR.Compat.DisplayName(key),
        alias = unescapeField(p[9] or ""),
        classFile = CODE_TO_CLASS[p[2]] or "UNKNOWN",
        role = CODE_TO_ROLE[p[3]] or "DPS",
        group = tonumber(p[4]) or 1,
        slot = tonumber(p[5]) or 1,
        status = CODE_TO_STATUS[p[6]] or "waiting",
        inParty = (flags % 2) >= 1,
        inInstance = (math.floor(flags / 2) % 2) >= 1,
        isAFK = (math.floor(flags / 4) % 2) >= 1,
        isAssist = (math.floor(flags / 8) % 2) >= 1,
        unverifiedAlt = (math.floor(flags / 16) % 2) >= 1,
        dead = (math.floor(flags / 32) % 2) >= 1,
        inCombat = (math.floor(flags / 64) % 2) >= 1,
        readyState = rcMap[p[8] or ""] or nil,
        activeChar = activeChar,
        activeClass = activeClass,
        zone = unescapeField(p[12] or ""),
        mapID = mapID,
        mapX = mapX,
        mapY = mapY,
        level = level > 0 and level or nil,
        xpPct = xpPct,
        hpPct = hpPct,
        lastSeen = QR.Compat.Now(),
    }
end

-- Compact batch coordinate wire format: "key~mapID~xInt~yInt;..."
function QR.Protocol.EncodeLocBatch(entries)
    local arr = {}
    for i = 1, #(entries or {}) do
        local e = entries[i]
        if e and e.key then
            local mid = (e.mapID and e.mapID > 0) and math.floor(e.mapID) or 0
            local xi = (mid > 0 and e.mapX) and math.max(0, math.min(999, math.floor(e.mapX * 999 + 0.5))) or 0
            local yi = (mid > 0 and e.mapY) and math.max(0, math.min(999, math.floor(e.mapY * 999 + 0.5))) or 0
            arr[#arr + 1] = string.format("%s~%d~%d~%d", escapeField(e.key), mid, xi, yi)
        end
    end
    return table.concat(arr, ";")
end

function QR.Protocol.DecodeLocBatch(str)
    local out = {}
    if not str or str == "" then return out end
    local rows = splitChar(str, ";")
    for i = 1, #rows do
        local p = splitChar(rows[i], "~")
        if #p >= 4 then
            local key = unescapeField(p[1])
            local mid = tonumber(p[2]) or 0
            local xi = tonumber(p[3]) or 0
            local yi = tonumber(p[4]) or 0
            if key ~= "" then
                out[#out + 1] = {
                    key = key,
                    mapID = mid > 0 and mid or nil,
                    mapX = mid > 0 and (xi / 999) or nil,
                    mapY = mid > 0 and (yi / 999) or nil,
                }
            end
        end
    end
    return out
end

function QR.Protocol.EncodeMemberList(membersMap)
    local arr = {}
    for _, m in pairs(membersMap) do
        arr[#arr + 1] = QR.Protocol.EncodeMember(m)
    end
    return table.concat(arr, ";")
end

function QR.Protocol.DecodeMemberList(str)
    local members = {}
    if not str or str == "" then return members end
    local entries = splitChar(str, ";")
    for i = 1, #entries do
        local m = QR.Protocol.DecodeMember(entries[i])
        if m then members[m.key] = m end
    end
    return members
end

-- Packet Chunking & Out-of-Order Reassembly
local nextMsgSeq = 0

function QR.Protocol.Packetize(encoded)
    if #encoded <= QR.Protocol.MAX_PAYLOAD - 2 then
        return { "S|" .. encoded }
    end
    nextMsgSeq = (nextMsgSeq % 9999) + 1
    local msgId = tostring(nextMsgSeq)
    local chunkSize = QR.Protocol.MAX_PAYLOAD - 18
    local total = math.ceil(#encoded / chunkSize)
    local packets = {}
    for i = 1, total do
        local sIdx = (i - 1) * chunkSize + 1
        local eIdx = math.min(i * chunkSize, #encoded)
        packets[i] = string.format("M|%s|%d|%d|%s", msgId, i, total, encoded:sub(sIdx, eIdx))
    end
    return packets
end

QR.Protocol._reassembly = {}

function QR.Protocol.ResetReassembly()
    QR.Protocol._reassembly = {}
end

function QR.Protocol.FeedPacket(sender, packet)
    if type(packet) ~= "string" or #packet < 3 then return nil end
    local kind = packet:sub(1, 2)
    if kind == "S|" then
        return packet:sub(3)
    elseif kind == "M|" then
        local msgId, seqStr, totalStr, rest = packet:match("^M|([^|]+)|(%d+)|(%d+)|(.*)$")
        local seq = tonumber(seqStr)
        local total = tonumber(totalStr)
        if not msgId or not seq or not total or total < 1 or seq < 1 or seq > total then
            return nil
        end
        local now = QR.Compat.Now()
        for k, entry in pairs(QR.Protocol._reassembly) do
            if (now - entry.ts) > 15 then
                QR.Protocol._reassembly[k] = nil
            end
        end
        local key = tostring(sender) .. "#" .. msgId
        local entry = QR.Protocol._reassembly[key]
        if not entry or entry.total ~= total then
            entry = { total = total, count = 0, parts = {}, ts = now }
            QR.Protocol._reassembly[key] = entry
        end
        if not entry.parts[seq] then
            entry.parts[seq] = rest
            entry.count = entry.count + 1
            entry.ts = now
        end
        if entry.count == entry.total then
            QR.Protocol._reassembly[key] = nil
            return table.concat(entry.parts, "")
        end
    end
    return nil
end
