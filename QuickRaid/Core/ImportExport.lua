local _, QR = ...

-- Safe Pure-Lua Import / Export Bridge (ZERO loadstring!)
-- Supports:
--   1. QRT1:...        -> Permanent Team Unique Code
--   2. QRVP2:...       -> QuickRaid v2 Multi-Run JSON (with memberAlias & knownAlts!)
--   3. TRG_DATA_V1:... -> Legacy QuickRaid Mini-Program Base64 JSON / Safe Lua Table
--   4. Plain-Text      -> Standalone schedule lines ("3 铁血老陈 坦克 老王")
QR.ImportExport = {}

local MAX_IMPORT_LEN = 140000

-- ==================== SAFE PURE-LUA JSON PARSER ====================
function QR.ImportExport.ParseJSON(str)
    if type(str) ~= "string" then return nil, "输入不是字符串" end
    if #str > MAX_IMPORT_LEN then return nil, "JSON 数据过长" end

    local pos = 1
    local len = #str
    local valueCount = 0

    local function skipWS()
        while pos <= len do
            local b = str:byte(pos)
            if b == 32 or b == 9 or b == 10 or b == 13 then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        pos = pos + 1 -- skip opening "
        local out = {}
        while pos <= len do
            local ch = str:sub(pos, pos)
            pos = pos + 1
            if ch == '"' then
                return table.concat(out)
            elseif ch == "\\" then
                local esc = str:sub(pos, pos)
                pos = pos + 1
                if esc == '"' or esc == "\\" or esc == "/" then out[#out + 1] = esc
                elseif esc == "n" then out[#out + 1] = "\n"
                elseif esc == "r" then out[#out + 1] = "\r"
                elseif esc == "t" then out[#out + 1] = "\t"
                elseif esc == "u" then
                    local hex = str:sub(pos, pos + 3)
                    local code = tonumber(hex, 16)
                    if not code then error("无效 unicode 转义") end
                    pos = pos + 4
                    if code < 128 then
                        out[#out + 1] = string.char(code)
                    elseif code < 2048 then
                        out[#out + 1] = string.char(192 + math.floor(code / 64), 128 + (code % 64))
                    else
                        out[#out + 1] = string.char(
                            224 + math.floor(code / 4096),
                            128 + (math.floor(code / 64) % 64),
                            128 + (code % 64)
                        )
                    end
                else
                    out[#out + 1] = esc
                end
            else
                out[#out + 1] = ch
            end
        end
        error("JSON 字符串未闭合")
    end

    local function parseNumber()
        local numStr = str:sub(pos):match("^%-?%d+%.?%d*[eE]?[+%-]?%d*")
        local n = tonumber(numStr)
        if not n then error("无效数字 @" .. pos) end
        pos = pos + #numStr
        return n
    end

    local function parseArray(depth)
        if depth > 12 then error("JSON 嵌套过深") end
        pos = pos + 1
        local arr = {}
        skipWS()
        if str:sub(pos, pos) == "]" then pos = pos + 1; return arr end
        while pos <= len do
            skipWS()
            arr[#arr + 1] = parseValue(depth + 1)
            skipWS()
            local ch = str:sub(pos, pos)
            if ch == "]" then pos = pos + 1; return arr end
            if ch ~= "," then error("JSON 数组缺少逗号 @" .. pos) end
            pos = pos + 1
        end
        error("JSON 数组未闭合")
    end

    local function parseObject(depth)
        if depth > 12 then error("JSON 嵌套过深") end
        pos = pos + 1
        local obj = {}
        skipWS()
        if str:sub(pos, pos) == "}" then pos = pos + 1; return obj end
        while pos <= len do
            skipWS()
            if str:sub(pos, pos) ~= '"' then error("JSON 键必须是字符串 @" .. pos) end
            local k = parseString()
            skipWS()
            if str:sub(pos, pos) ~= ":" then error("JSON 缺少冒号 @" .. pos) end
            pos = pos + 1
            skipWS()
            obj[k] = parseValue(depth + 1)
            skipWS()
            local ch = str:sub(pos, pos)
            if ch == "}" then pos = pos + 1; return obj end
            if ch ~= "," then error("JSON 对象缺少逗号 @" .. pos) end
            pos = pos + 1
        end
        error("JSON 对象未闭合")
    end

    parseValue = function(depth)
        valueCount = valueCount + 1
        if valueCount > 8000 then error("JSON 字段数超限") end
        skipWS()
        local ch = str:sub(pos, pos)
        if ch == '"' then return parseString()
        elseif ch == "{" then return parseObject(depth)
        elseif ch == "[" then return parseArray(depth)
        elseif ch == "t" and str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif ch == "f" and str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif ch == "n" and str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else return parseNumber() end
    end

    local ok, res = pcall(parseValue, 1)
    if not ok then return nil, tostring(res) end
    return res
end

-- ==================== COMPACT JSON ENCODER ====================
local function jsonEscape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    return '"' .. s .. '"'
end

function QR.ImportExport.EncodeJSON(val, depth)
    depth = depth or 1
    if depth > 10 then return "null" end
    local t = type(val)
    if t == "nil" then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then return tostring(val)
    elseif t == "string" then return jsonEscape(val)
    elseif t == "table" then
        -- Detect array vs object
        local isArr = true
        local maxIdx = 0
        local count = 0
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
                isArr = false
                break
            end
            if k > maxIdx then maxIdx = k end
        end
        if isArr and count == maxIdx then
            local parts = {}
            for i = 1, maxIdx do
                parts[i] = QR.ImportExport.EncodeJSON(val[i], depth + 1)
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, v in pairs(val) do
                if type(k) == "string" then
                    parts[#parts + 1] = jsonEscape(k) .. ":" .. QR.ImportExport.EncodeJSON(v, depth + 1)
                end
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

-- ==================== NORMALIZE IMPORTED RUNS ====================

local function inferCapacity(rawCap, slotCount)
    local c = tonumber(rawCap)
    if c and QR.VALID_SIZES[c] then return c end
    if (slotCount or 0) <= 10 then return 10
    elseif (slotCount or 0) <= 20 then return 20
    elseif (slotCount or 0) <= 25 then return 25
    else return 40 end
end

-- Convert QRVP2 JSON into unified multi-run structure
function QR.ImportExport.ParseQRVP2(encoded)
    local jsonStr, bErr = QR.Compat.Base64Decode(encoded)
    if not jsonStr then return nil, "QRVP2 Base64 解码失败: " .. tostring(bErr) end
    local doc, jErr = QR.ImportExport.ParseJSON(jsonStr)
    if not doc or type(doc) ~= "table" then
        return nil, "QRVP2 JSON 解析失败: " .. tostring(jErr)
    end
    if type(doc.runs) ~= "table" or #doc.runs == 0 then
        return nil, "QRVP2 缺少 runs 车次数组"
    end

    local runs = {}
    for rIdx, run in ipairs(doc.runs) do
        if type(run) == "table" then
            local cap = inferCapacity(run.capacity, run.slots and #run.slots or 0)
            local maxG = QR.VALID_SIZES[cap] or 8
            local slotsOut = {}
            if type(run.slots) == "table" then
                for sIdx, s in ipairs(run.slots) do
                    if type(s) == "table" then
                        local ch = type(s.character) == "table" and s.character or s
                        local rawName = ch.name or s.name
                        if type(rawName) == "string" and rawName ~= "" then
                            local realm = ch.realm or s.realm or ""
                            local fullKey = (realm ~= "" and not rawName:find("-", 1, true))
                                and (rawName .. "-" .. realm)
                                or QR.Compat.NormalizeName(rawName)
                            local seat = tonumber(s.seatIndex) or (sIdx - 1)
                            local group = tonumber(s.group) or (math.floor(seat / 5) + 1)
                            local slot = tonumber(s.slot) or ((seat % 5) + 1)
                            group = math.max(1, math.min(maxG, group))
                            slot = math.max(1, math.min(5, slot))

                            local alts = {}
                            if type(s.knownAlts) == "table" then
                                for _, a in ipairs(s.knownAlts) do
                                    if type(a) == "string" and a ~= "" then
                                        local ak = (realm ~= "" and not a:find("-", 1, true))
                                            and (a .. "-" .. realm)
                                            or QR.Compat.NormalizeName(a)
                                        alts[#alts + 1] = ak
                                    end
                                end
                            end

                            slotsOut[#slotsOut + 1] = {
                                key = fullKey,
                                name = QR.Compat.DisplayName(fullKey),
                                alias = s.memberAlias or s.alias or "",
                                classFile = QR.Compat.NormalizeClass(ch.classCode or s.class or s.classFile),
                                role = QR.Compat.NormalizeRole(s.role),
                                group = group,
                                slot = slot,
                                knownAlts = alts,
                            }
                        end
                    end
                end
            end

            local startTime = run.startTime or "22:00"
            if type(run.startsAt) == "string" then
                local hhmm = run.startsAt:match("T(%d%d:%d%d)")
                if hhmm then startTime = hhmm end
            end

            runs[#runs + 1] = {
                runKey = run.runKey or ("run_" .. rIdx),
                title = run.title or (doc.activityName and (doc.activityName .. " · 第" .. rIdx .. "车")) or ("第" .. rIdx .. "车"),
                startTime = startTime,
                size = cap,
                slots = slotsOut,
            }
        end
    end

    return {
        kind = "ACTIVITY",
        format = "QRVP2",
        activityId = doc.activityId or ("QR_" .. QR.Compat.Epoch()),
        activityName = doc.activityName or "QuickRaid 活动",
        publicationNumber = tonumber(doc.publicationNumber) or 1,
        teamId = doc.teamId,
        runs = runs,
    }
end

-- Backward-compatible parser for legacy QuickRaid mini-program `TRG_DATA_V1:<base64-json>`
function QR.ImportExport.ParseLegacyTRG(encoded)
    local rawStr, bErr = QR.Compat.Base64Decode(encoded)
    if not rawStr then return nil, "TRG_DATA_V1 Base64 解码失败: " .. tostring(bErr) end
    local doc, jErr = QR.ImportExport.ParseJSON(rawStr)
    if not doc or type(doc) ~= "table" then
        return nil, "TRG_DATA_V1 内容不是有效 JSON: " .. tostring(jErr)
    end

    local runs = {}
    local function addRunFromParticipants(title, startTime, participants)
        if type(participants) ~= "table" then return end
        local cap = inferCapacity(doc.capacity, #participants)
        local maxG = QR.VALID_SIZES[cap] or 5
        local slotsOut = {}
        for i, p in ipairs(participants) do
            if type(p) == "table" and type(p.name) == "string" and p.name ~= "" then
                local posNum = tonumber(p.position) or i
                local g = math.max(1, math.min(maxG, math.floor((posNum - 1) / 5) + 1))
                local s = math.max(1, math.min(5, ((posNum - 1) % 5) + 1))
                local key = QR.Compat.NormalizeName(p.name)
                slotsOut[#slotsOut + 1] = {
                    key = key,
                    name = QR.Compat.DisplayName(key),
                    alias = p.alias or p.memberName or "",
                    classFile = QR.Compat.NormalizeClass(p.class),
                    role = QR.Compat.NormalizeRole(p.role),
                    group = g,
                    slot = s,
                    knownAlts = {},
                }
            end
        end
        runs[#runs + 1] = {
            runKey = "trg_" .. (#runs + 1),
            title = title or doc.eventName or "QuickRaid 排班",
            startTime = startTime or "20:00",
            size = cap,
            slots = slotsOut,
        }
    end

    if type(doc.participants) == "table" and #doc.participants > 0 then
        addRunFromParticipants(doc.eventName, "20:00", doc.participants)
    end
    if type(doc.schedule) == "table" then
        for day, dayData in pairs(doc.schedule) do
            if type(dayData) == "table" then
                for slotName, slotData in pairs(dayData) do
                    if type(slotData) == "table" and type(slotData.trains) == "table" then
                        for _, train in ipairs(slotData.trains) do
                            local tTitle = string.format("%s (%s %s %d车)", doc.eventName or "活动", tostring(day), tostring(slotName), tonumber(train.trainNumber) or 1)
                            addRunFromParticipants(tTitle, "20:00", train.participants)
                        end
                    end
                end
            end
        end
    end

    if #runs == 0 then
        return nil, "TRG_DATA_V1 中未找到有效车次或成员"
    end

    return {
        kind = "ACTIVITY",
        format = "TRG_DATA_V1",
        activityId = doc.eventId or ("TRG_" .. QR.Compat.Epoch()),
        activityName = doc.eventName or "QuickRaid 导入活动",
        publicationNumber = 1,
        runs = runs,
    }
end

-- Unified auto-detecting entry point for Paste Box!
function QR.ImportExport.ParseAny(rawText)
    local trimmed = QR.Compat.Trim(rawText or "")
    if trimmed == "" then return nil, "请先粘贴导入字符串或名单" end
    if #trimmed > MAX_IMPORT_LEN then return nil, "导入文本超出最大长度限制" end

    if trimmed:sub(1, 5) == "QRA1:" then
        local actInfo, err = QR.State:DecodeActivityCode(trimmed)
        if not actInfo then return nil, err end
        return { kind = "ACTIVITY_CODE", raw = trimmed, activity = actInfo }
    elseif trimmed:sub(1, 5) == "QRT1:" then
        local teamInfo, err = QR.Identity:DecodeTeamCode(trimmed)
        if not teamInfo then return nil, err end
        return { kind = "TEAM_CODE", raw = trimmed, team = teamInfo }
    elseif trimmed:sub(1, 5) == "QRF1:" then
        return { kind = "FOLLOW_CARD", raw = trimmed }
    elseif trimmed:sub(1, 6) == "QRVP2:" then
        return QR.ImportExport.ParseQRVP2(trimmed:sub(7))
    elseif trimmed:sub(1, 12) == "TRG_DATA_V1:" then
        return QR.ImportExport.ParseLegacyTRG(trimmed:sub(13))
    else
        return { kind = "PLAIN_TEXT", raw = trimmed }
    end
end

-- Export current raid as standard QRVP2 string
function QR.ImportExport.ExportCurrentRaidQRVP2()
    local raid = QR.State.raid
    if not raid then return nil, "当前没有活跃的虚拟团队" end
    local slots = {}
    for _, m in pairs(raid.members) do
        local seatIdx = ((m.group or 1) - 1) * 5 + ((m.slot or 1) - 1)
        slots[#slots + 1] = {
            seatIndex = seatIdx,
            group = m.group or 1,
            slot = m.slot or 1,
            memberAlias = m.alias or "",
            role = m.role or "DPS",
            character = {
                name = QR.Compat.DisplayName(m.key),
                realm = QR.Compat.GetOwnRealm(),
                classCode = (m.classFile or "UNKNOWN"):lower(),
            },
            knownAlts = m.knownAlts or {},
        }
    end
    table.sort(slots, function(a, b) return a.seatIndex < b.seatIndex end)

    local payload = {
        protocol = "QRVP",
        schemaVersion = 2,
        activityId = raid.id,
        activityName = raid.title,
        publicationNumber = raid.rev or 1,
        teamId = raid.teamId,
        runs = {
            {
                runKey = raid.runKey or "run_1",
                title = raid.title,
                startTime = raid.startTime or "22:00",
                capacity = raid.size or 40,
                slots = slots,
            },
        },
    }
    local jsonStr = QR.ImportExport.EncodeJSON(payload)
    return "QRVP2:" .. QR.Compat.Base64Encode(jsonStr, true)
end
