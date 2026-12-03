local ADDON_NAME, QR = ...

QR.Name = ADDON_NAME or "QuickRaid"
QR.Version = "1.0.0"
QR.Compat = {}
QR.Events = {}

-- Lightweight internal pub/sub event bus
local listeners = {}

function QR.Events:On(event, fn)
    if not listeners[event] then
        listeners[event] = {}
    end
    listeners[event][#listeners[event] + 1] = fn
end

function QR.Events:Emit(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            QR.Compat.PrintError("事件回调异常 [" .. tostring(event) .. "]: " .. tostring(err))
        end
    end
end

-- Full WoW Forever (60) + Titan (WotLK/38002) class palette
QR.CLASS_COLORS = {
    WARRIOR     = { r = 0.78, g = 0.61, b = 0.43, hex = "FFC69B6D", label = "战士" },
    MAGE        = { r = 0.25, g = 0.78, b = 0.92, hex = "FF3FC7EB", label = "法师" },
    PRIEST      = { r = 1.00, g = 1.00, b = 1.00, hex = "FFFFFFFF", label = "牧师" },
    ROGUE       = { r = 1.00, g = 0.96, b = 0.41, hex = "FFFFF468", label = "盗贼" },
    HUNTER      = { r = 0.67, g = 0.83, b = 0.45, hex = "FFAAD372", label = "猎人" },
    WARLOCK     = { r = 0.58, g = 0.51, b = 0.79, hex = "FF9B8CF2", label = "术士" },
    DRUID       = { r = 1.00, g = 0.49, b = 0.04, hex = "FFFF7C0A", label = "德鲁伊" },
    PALADIN     = { r = 0.96, g = 0.55, b = 0.73, hex = "FFF48CBA", label = "圣骑士" },
    SHAMAN      = { r = 0.18, g = 0.55, b = 1.00, hex = "FF2D8CFF", label = "萨满" },
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23, hex = "FFC41E3A", label = "死亡骑士" },
    MONK        = { r = 0.00, g = 1.00, b = 0.60, hex = "FF00FF98", label = "武僧" },
    UNKNOWN     = { r = 0.68, g = 0.72, b = 0.78, hex = "FFAEB8C7", label = "未知" },
}

-- Normalize English/Chinese/QuickRaid class codes into standard WoW classFile
local CLASS_ALIAS = {
    WARRIOR = "WARRIOR", ZS = "WARRIOR", ["战士"] = "WARRIOR",
    MAGE = "MAGE", FS = "MAGE", ["法师"] = "MAGE",
    PRIEST = "PRIEST", MS = "PRIEST", ["牧师"] = "PRIEST",
    ROGUE = "ROGUE", DZ = "ROGUE", ["盗贼"] = "ROGUE", ["潜行者"] = "ROGUE",
    HUNTER = "HUNTER", LR = "HUNTER", ["猎人"] = "HUNTER",
    WARLOCK = "WARLOCK", SS = "WARLOCK", ["术士"] = "WARLOCK",
    DRUID = "DRUID", XD = "DRUID", ["德鲁伊"] = "DRUID", ["小德"] = "DRUID",
    PALADIN = "PALADIN", QS = "PALADIN", ["圣骑士"] = "PALADIN", ["骑士"] = "PALADIN",
    SHAMAN = "SHAMAN", SM = "SHAMAN", ["萨满"] = "SHAMAN", ["萨满祭司"] = "SHAMAN",
    DEATHKNIGHT = "DEATHKNIGHT", DK = "DEATHKNIGHT", DEATH_KNIGHT = "DEATHKNIGHT", ["死亡骑士"] = "DEATHKNIGHT", ["死骑"] = "DEATHKNIGHT",
    MONK = "MONK", ["武僧"] = "MONK",
}

function QR.Compat.NormalizeClass(raw)
    if type(raw) ~= "string" or raw == "" then return "UNKNOWN" end
    local up = raw:upper():gsub("%s+", "")
    return CLASS_ALIAS[up] or CLASS_ALIAS[raw] or "UNKNOWN"
end

function QR.Compat.NormalizeRole(raw)
    if type(raw) ~= "string" or raw == "" then return "DPS" end
    local up = raw:upper()
    if up == "TANK" or up == "T" or raw:find("坦") or raw:find("防") then return "TANK" end
    if up == "HEALER" or up == "HEAL" or up == "H" or up == "N" or raw:find("治") or raw:find("奶") then return "HEALER" end
    return "DPS"
end

QR.ROLES = {
    TANK   = { label = "坦克", short = "T", color = { 0.43, 0.71, 1.00 }, hex = "FF6EB5FF" },
    HEALER = { label = "治疗", short = "N", color = { 0.36, 0.88, 0.52 }, hex = "FF5CE085" },
    DPS    = { label = "输出", short = "D", color = { 1.00, 0.48, 0.45 }, hex = "FFFF7B72" },
}

-- 5 (Virtual Party) / 10 / 20 / 25 / 40 unified sizes
QR.VALID_SIZES = { [5] = 1, [10] = 2, [20] = 4, [25] = 5, [40] = 8 }
QR.SIZE_LIST = { 5, 10, 20, 25, 40 }

function QR.Compat.GetClassColor(classFile)
    if classFile and QR.CLASS_COLORS[classFile] then
        return QR.CLASS_COLORS[classFile]
    end
    return QR.CLASS_COLORS.UNKNOWN
end

function QR.Compat.ColorizeName(name, classFile)
    local c = QR.Compat.GetClassColor(classFile)
    return "|c" .. c.hex .. tostring(name or "?") .. "|r"
end

function QR.Compat.Print(msg)
    local text = "|cFFFFD100[QuickRaid]|r " .. tostring(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    elseif print then
        print(text)
    end
end

function QR.Compat.PrintError(msg)
    QR.Compat.Print("|cFFFF5555" .. tostring(msg) .. "|r")
end

function QR.Compat.Now()
    if GetTime then return GetTime() end
    return os.time()
end

function QR.Compat.Epoch()
    if GetServerTime then return GetServerTime() end
    return os.time()
end

function QR.Compat.Trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function QR.Compat.GetOwnRealm()
    if GetNormalizedRealmName then
        local r = GetNormalizedRealmName()
        if r and r ~= "" then return r end
    end
    if GetRealmName then
        local r = GetRealmName()
        if r and r ~= "" then return (r:gsub("[%s%-]", "")) end
    end
    return ""
end

function QR.Compat.NormalizeName(name)
    name = QR.Compat.Trim(name)
    if name == "" then return "" end
    if not name:find("-", 1, true) then
        local realm = QR.Compat.GetOwnRealm()
        if realm ~= "" then
            return name .. "-" .. realm
        end
    end
    return name
end

function QR.Compat.ShortName(fullName)
    if type(fullName) ~= "string" then return "" end
    local ownRealm = QR.Compat.GetOwnRealm()
    local base, realm = fullName:match("^([^%-]+)%-(.+)$")
    if base and realm then
        if ownRealm ~= "" and realm == ownRealm then
            return base
        end
        return fullName
    end
    return fullName
end

function QR.Compat.DisplayName(fullName)
    if type(fullName) ~= "string" then return "" end
    local base = fullName:match("^([^%-]+)")
    return base or fullName
end

function QR.Compat.SamePlayer(a, b)
    if not a or not b then return false end
    local na = QR.Compat.NormalizeName(a)
    local nb = QR.Compat.NormalizeName(b)
    if na == nb then return true end
    local sa = a:match("^([^%-]+)") or a
    local sb = b:match("^([^%-]+)") or b
    if (not a:find("-", 1, true) or not b:find("-", 1, true)) and sa == sb then
        return true
    end
    return false
end

function QR.Compat.GetPlayerFullName()
    if UnitFullName then
        local name, realm = UnitFullName("player")
        if name and name ~= "" then
            realm = (realm and realm ~= "") and realm or QR.Compat.GetOwnRealm()
            if realm ~= "" then return name .. "-" .. realm end
            return name
        end
    end
    if UnitName then
        local name = UnitName("player")
        if name and name ~= "" then return QR.Compat.NormalizeName(name) end
    end
    return "Player"
end

function QR.Compat.GetPlayerClass()
    if UnitClass then
        local _, classFile = UnitClass("player")
        if classFile and QR.CLASS_COLORS[classFile] then
            return classFile
        end
    end
    return "UNKNOWN"
end

function QR.Compat.GuessDefaultRole(classFile)
    if UnitGroupRolesAssigned then
        local r = UnitGroupRolesAssigned("player")
        if r == "TANK" or r == "HEALER" or r == "DAMAGER" then
            return r == "DAMAGER" and "DPS" or r
        end
    end
    if classFile == "PRIEST" then return "HEALER" end
    if classFile == "WARRIOR" or classFile == "DEATHKNIGHT" then return "TANK" end
    return "DPS"
end

function QR.Compat.GetPlayerZone()
    if GetRealZoneText then
        local z = GetRealZoneText()
        if z and z ~= "" then return z end
    end
    if GetZoneText then
        local z = GetZoneText()
        if z and z ~= "" then return z end
    end
    return "艾泽拉斯"
end

function QR.Compat.IsInCombat()
    return InCombatLockdown and InCombatLockdown() or false
end

function QR.Compat.IsPlayerAFK()
    if UnitIsAFK then
        local ok, afk = pcall(UnitIsAFK, "player")
        if ok then return afk and true or false end
    end
    return false
end

function QR.Compat.IsInRestrictedInstance()
    if IsInInstance then
        local inInst, instType = IsInInstance()
        if inInst and (instType == "party" or instType == "raid" or instType == "pvp" or instType == "arena") then
            return true, instType
        end
    end
    return false, "none"
end

function QR.Compat.IsInRealRaid()
    return IsInRaid and IsInRaid() or false
end

function QR.Compat.IsInRealPartyOnly()
    if not IsInGroup then return false end
    return IsInGroup() and not QR.Compat.IsInRealRaid()
end

function QR.Compat.GetNumRealGroupMembers()
    if GetNumGroupMembers then return GetNumGroupMembers() or 0 end
    return 0
end

function QR.Compat.IsRealGroupLeader()
    if UnitIsGroupLeader then return UnitIsGroupLeader("player") and true or false end
    return false
end

function QR.Compat.IsRealGroupLeaderOrAssist()
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    if UnitIsGroupAssistant and UnitIsGroupAssistant("player") then return true end
    return false
end

-- Pure Lua 5.1 Base64 & Base64url (no bitlib required, works on all WoW clients)
local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_URL_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local B64_REV = {}
for i = 1, 64 do
    B64_REV[B64_CHARS:sub(i, i)] = i - 1
    B64_REV[B64_URL_CHARS:sub(i, i)] = i - 1
end

function QR.Compat.Base64Encode(str, urlSafe)
    if type(str) ~= "string" or str == "" then return "" end
    local alpha = urlSafe and B64_URL_CHARS or B64_CHARS
    local out = {}
    local len = #str
    for i = 1, len, 3 do
        local a = str:byte(i) or 0
        local b = str:byte(i + 1) or 0
        local c = str:byte(i + 2) or 0
        local n = a * 65536 + b * 256 + c
        local c1 = math.floor(n / 262144) % 64 + 1
        local c2 = math.floor(n / 4096) % 64 + 1
        local c3 = math.floor(n / 64) % 64 + 1
        local c4 = (n % 64) + 1
        out[#out + 1] = alpha:sub(c1, c1)
        out[#out + 1] = alpha:sub(c2, c2)
        if i + 1 <= len then
            out[#out + 1] = alpha:sub(c3, c3)
        elseif not urlSafe then
            out[#out + 1] = "="
        end
        if i + 2 <= len then
            out[#out + 1] = alpha:sub(c4, c4)
        elseif not urlSafe then
            out[#out + 1] = "="
        end
    end
    return table.concat(out)
end

function QR.Compat.Base64Decode(encoded)
    if type(encoded) ~= "string" then return nil, "not a string" end
    local clean = encoded:gsub("%s+", ""):gsub("=+$", "")
    if clean == "" then return "" end
    if not clean:match("^[A-Za-z0-9%+/%-_]+$") then
        return nil, "非法 Base64 字符"
    end
    local out = {}
    local len = #clean
    local i = 1
    while i <= len do
        local v1 = B64_REV[clean:sub(i, i)]
        local v2 = B64_REV[clean:sub(i + 1, i + 1)]
        if not v1 or not v2 then return nil, "Base64 长度损坏" end
        local v3 = (i + 2 <= len) and B64_REV[clean:sub(i + 2, i + 2)] or nil
        local v4 = (i + 3 <= len) and B64_REV[clean:sub(i + 3, i + 3)] or nil

        local n = v1 * 262144 + v2 * 4096 + (v3 or 0) * 64 + (v4 or 0)
        out[#out + 1] = string.char(math.floor(n / 65536) % 256)
        if v3 then
            out[#out + 1] = string.char(math.floor(n / 256) % 256)
        end
        if v4 then
            out[#out + 1] = string.char(n % 256)
        end
        i = i + 4
    end
    return table.concat(out)
end

-- Simple deterministic 6-char hex digest (djb2) for tamper/typo detection
function QR.Compat.ShortHash(str)
    local h = 5381
    for i = 1, #str do
        h = (h * 33 + str:byte(i)) % 16777216
    end
    return string.format("%06X", h)
end

-- Modern Forever (16001) + Titan (38002) API Wrappers
function QR.Compat.RegisterAddonPrefix(prefix)
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        return C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    elseif RegisterAddonMessagePrefix then
        return RegisterAddonMessagePrefix(prefix)
    end
    return false
end

function QR.Compat.SendAddonMessage(prefix, payload, chatType, target)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        local okCall, res = pcall(C_ChatInfo.SendAddonMessage, prefix, payload, chatType, target)
        if not okCall then return false, false, res end
        if type(res) == "number" then
            local lockdownCode = (Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.AddOnMessageLockdown) or 11
            if res == 0 then return true, false, res end
            return false, (res == lockdownCode), res
        end
        return (res ~= false), false, res
    elseif SendAddonMessage then
        local okCall, res = pcall(SendAddonMessage, prefix, payload, chatType, target)
        return okCall and (res ~= false), false, res
    end
    return false, false, "NO_API"
end

function QR.Compat.SendChatWhisper(target, text)
    if not target or target == "" or not text or text == "" then return false end
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        return pcall(C_ChatInfo.SendChatMessage, text, "WHISPER", nil, target)
    elseif SendChatMessage then
        return pcall(SendChatMessage, text, "WHISPER", nil, target)
    end
    return false
end

function QR.Compat.OpenWhisperInput(target)
    if not target or target == "" then return end
    if ChatFrame_SendTell then
        pcall(ChatFrame_SendTell, target)
    else
        QR.Compat.Print("请密语目标：/w " .. target .. " ")
    end
end

function QR.Compat.AddChatFilter(event, fn)
    if ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter then
        ChatFrameUtil.AddMessageEventFilter(event, fn)
    elseif ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter(event, fn)
    end
end

function QR.Compat.InviteUnit(name)
    if not name or name == "" then return false, "EMPTY" end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        return pcall(C_PartyInfo.InviteUnit, name)
    elseif InviteUnit then
        return pcall(InviteUnit, name)
    end
    return false, "NO_API"
end

function QR.Compat.ConvertToRaid()
    if C_PartyInfo and C_PartyInfo.ConvertToRaid then
        local ok, err = pcall(C_PartyInfo.ConvertToRaid)
        if ok and C_PartyInfo.ConfirmConvertToRaid then
            pcall(C_PartyInfo.ConfirmConvertToRaid)
        end
        return ok, err
    elseif ConvertToRaid then
        return pcall(ConvertToRaid)
    end
    return false, "NO_API"
end

function QR.Compat.LeaveParty()
    if C_PartyInfo and C_PartyInfo.LeaveParty then
        return pcall(C_PartyInfo.LeaveParty)
    elseif LeaveParty then
        return pcall(LeaveParty)
    end
    return false, "NO_API"
end

function QR.Compat.AcceptGroup()
    if AcceptGroup then return pcall(AcceptGroup) end
    return false, "NO_API"
end

function QR.Compat.SetRaidSubgroup(index, subgroup)
    if QR.Compat.IsInCombat() then return false, "IN_COMBAT" end
    if SetRaidSubgroup then return pcall(SetRaidSubgroup, index, subgroup) end
    return false, "NO_API"
end

function QR.Compat.SwapRaidSubgroup(index1, index2)
    if QR.Compat.IsInCombat() then return false, "IN_COMBAT" end
    if SwapRaidSubgroup then return pcall(SwapRaidSubgroup, index1, index2) end
    return false, "NO_API"
end

function QR.Compat.GetRaidRosterInfo(index)
    if GetRaidRosterInfo then return GetRaidRosterInfo(index) end
    return nil
end

function QR.Compat.IsGuildOrFriend(name)
    local short = QR.Compat.ShortName(name)
    if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        local n = C_FriendList.GetNumFriends() or 0
        for i = 1, n do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info and info.name and QR.Compat.SamePlayer(info.name, name) then return true end
        end
    end
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        local n = GetNumGuildMembers() or 0
        for i = 1, n do
            local gName = GetGuildRosterInfo(i)
            if gName and (QR.Compat.SamePlayer(gName, name) or QR.Compat.ShortName(gName) == short) then
                return true
            end
        end
    end
    return false
end

function QR.Compat.After(delay, fn)
    if C_Timer and C_Timer.After then return C_Timer.After(delay, fn) end
    return nil
end

function QR.Compat.NewTicker(interval, fn)
    if C_Timer and C_Timer.NewTicker then return C_Timer.NewTicker(interval, fn) end
    return nil
end

function QR.Compat.PlaySound(soundName)
    if not PlaySound or not SOUNDKIT then return end
    local id = SOUNDKIT[soundName]
    if id then pcall(PlaySound, id) end
end

function QR.Compat.GetBuildInfoString()
    if GetBuildInfo then
        local version, build, dateStr, tocVersion = GetBuildInfo()
        return string.format("客户端 %s (Build %s, Interface=%s, %s)", tostring(version), tostring(build), tostring(tocVersion), tostring(dateStr))
    end
    return "Mock Environment"
end

function QR.Compat.GetClientFlavor()
    if GetBuildInfo then
        local _, _, _, toc = GetBuildInfo()
        toc = tonumber(toc) or 0
        if toc >= 30000 and toc < 40000 then
            return "titan"
        end
        if toc >= 10000 and toc < 20000 then
            return "forever"
        end
    end
    if WOW_PROJECT_ID and WOW_PROJECT_WRATH_CLASSIC and WOW_PROJECT_ID == WOW_PROJECT_WRATH_CLASSIC then
        return "titan"
    end
    return "forever"
end

function QR.Compat.IsTitanClient()
    return QR.Compat.GetClientFlavor() == "titan"
end

function QR.Compat.GetClientCatalog()
    local flavor = QR.Compat.GetClientFlavor()
    if QR.Catalogs and QR.Catalogs[flavor] then
        return QR.Catalogs[flavor]
    end
    return QR.Catalogs and QR.Catalogs.forever or {
        flavor = "forever", label = "无限服", sizes = { 10, 20, 40 },
        defaultSize = 20, demoSize = 20, defaultDemoTitle = "海加尔峰",
        maxGroupsLabel = "1-8 队", defaultIndex = 1, raids = {}, upcoming = {},
    }
end

function QR.Compat.GetClientLabel()
    return QR.Compat.GetClientCatalog().label
end

function QR.Compat.GetClientSizes()
    return QR.Compat.GetClientCatalog().sizes
end

function QR.Compat.GetDefaultRaidSize()
    return QR.Compat.GetClientCatalog().defaultSize
end

function QR.Compat.GetDefaultDemoSize()
    return QR.Compat.GetClientCatalog().demoSize
end

function QR.Compat.GetDefaultDemoTitle()
    return QR.Compat.GetClientCatalog().defaultDemoTitle
end

function QR.Compat.GetMaxGroupRangeLabel()
    return QR.Compat.GetClientCatalog().maxGroupsLabel
end

function QR.Compat.HasUpcomingPresets()
    local cat = QR.Compat.GetClientCatalog()
    return cat.upcoming ~= nil and #cat.upcoming > 0
end

-- Reads authoritative raids directly from Data/ForeverCatalog.lua or Data/TitanCatalog.lua
function QR.Compat.GetRaidPresets(showUpcoming)
    local cat = QR.Compat.GetClientCatalog()
    if showUpcoming and cat.upcoming and #cat.upcoming > 0 then
        return cat.upcoming, 1
    end
    return cat.raids or {}, cat.defaultIndex or 1
end

function QR.Compat.IsSameFactionUnit(unit)
    if not unit or not UnitFactionGroup then return true end
    local f1 = UnitFactionGroup("player")
    local f2 = UnitFactionGroup(unit)
    if f1 and f2 and f1 ~= "" and f2 ~= "" and f1 ~= f2 then
        return false
    end
    return true
end

-- ==================== WORLD MAP POSITION HELPERS (NON-COMBAT, TAINT-SAFE) ====================

local mapNameCache = {}

function QR.Compat.GetMapName(mapID)
    if not mapID or mapID <= 0 then return nil end
    if mapNameCache[mapID] then return mapNameCache[mapID] end
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and info and info.name then
            mapNameCache[mapID] = info.name
            return info.name
        end
    end
    return nil
end

function QR.Compat.GetPlayerMapPosition()
    -- Blizzard restricts coordinates inside instances; respect this cleanly
    if select(1, QR.Compat.IsInRestrictedInstance()) then
        return nil, nil, nil
    end
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
        return nil, nil, nil
    end
    local okMap, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not okMap or type(mapID) ~= "number" or mapID <= 0 then
        return nil, nil, nil
    end
    local okPos, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not okPos or not pos or not pos.GetXY then
        return mapID, nil, nil
    end
    local okXY, x, y = pcall(pos.GetXY, pos)
    if not okXY or type(x) ~= "number" or type(y) ~= "number" then
        return mapID, nil, nil
    end
    if x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then
        return mapID, nil, nil
    end
    return mapID, x, y
end

-- Translates a normalized position (x, y) on fromMapID onto targetMapID (e.g. zone -> continent map)
function QR.Compat.TranslateMapPosition(fromMapID, x, y, targetMapID)
    if type(fromMapID) ~= "number" or type(targetMapID) ~= "number" then return nil, nil end
    if type(x) ~= "number" or type(y) ~= "number" then return nil, nil end
    if fromMapID <= 0 or targetMapID <= 0 then return nil, nil end
    if fromMapID == targetMapID then
        return x, y
    end
    if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil, nil
    end
    local ok1, continentID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, fromMapID, CreateVector2D(x, y))
    if not ok1 or not continentID or not worldPos then
        return nil, nil
    end
    local ok2, _, targetPos = pcall(C_Map.GetMapPosFromWorldPos, continentID, worldPos, targetMapID)
    if not ok2 or not targetPos or not targetPos.GetXY then
        return nil, nil
    end
    local ok3, tx, ty = pcall(targetPos.GetXY, targetPos)
    if not ok3 or type(tx) ~= "number" or type(ty) ~= "number" then
        return nil, nil
    end
    if tx < 0 or tx > 1 or ty < 0 or ty > 1 then
        return nil, nil
    end
    return tx, ty
end

function QR.Compat.IsWorldMapShown()
    if WorldMapFrame and WorldMapFrame.IsShown then
        local ok, shown = pcall(WorldMapFrame.IsShown, WorldMapFrame)
        if ok then return shown and true or false end
    end
    return false
end

-- Safe non-combat / Secret-Value-proof player telemetry (level, xp%, hp%, dead, inCombat)
function QR.Compat.GetPlayerTelemetry()
    local level = (UnitLevel and UnitLevel("player")) or 1
    local xpPct = 0
    if UnitXP and UnitXPMax then
        local ok1, xp = pcall(UnitXP, "player")
        local ok2, maxXp = pcall(UnitXPMax, "player")
        if ok1 and ok2 and type(xp) == "number" and type(maxXp) == "number" and maxXp > 0 then
            xpPct = math.max(0, math.min(100, math.floor((xp / maxXp) * 100 + 0.5)))
        end
    end
    local dead = (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false
    local inCombat = QR.Compat.IsInCombat()
    local hpPct = 100
    if dead then
        hpPct = 0
    elseif UnitHealth and UnitHealthMax then
        local okH, hp = pcall(UnitHealth, "player")
        local okM, maxHp = pcall(UnitHealthMax, "player")
        local isSec = issecretvalue and ((okH and issecretvalue(hp)) or (okM and issecretvalue(maxHp)))
        if not isSec and okH and okM and type(hp) == "number" and type(maxHp) == "number" and maxHp > 0 then
            local okCalc, pct = pcall(function() return math.floor((hp / maxHp) * 100 + 0.5) end)
            if okCalc and type(pct) == "number" then
                hpPct = math.max(0, math.min(100, pct))
            else
                hpPct = -1
            end
        else
            hpPct = -1
        end
    end
    return level, xpPct, hpPct, dead, inCombat
end
