-- Automated LuaJIT Test Suite for QuickRaid v1.0 (Forever 16001 & Titan 38002 Mock Harness)
-- Run with: luajit tests/run_tests.lua

local SCRIPT_DIR = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
local ADDON_DIR = SCRIPT_DIR .. "/../QuickRaid"
local passed, failed = 0, 0

local function assertEq(actual, expected, label)
    if actual ~= expected then
        error(string.format("[FAIL] %s: expected=%s, actual=%s", label, tostring(expected), tostring(actual)), 2)
    end
end

local function assertTrue(cond, label)
    if not cond then
        error("[FAIL] " .. tostring(label), 2)
    end
end

local function runTest(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print(string.format("  [PASS] %s", name))
    else
        failed = failed + 1
        print(string.format("  [FAIL] %s\n         %s", name, tostring(err)))
    end
end

local function createMockWoW(playerName, realmName, classFile, sharedDB, tocVersion)
    tocVersion = tocVersion or 16001
    local now = 1000.0
    local epoch = 1790000000
    local timers, tickers, addonPackets, chatWhispers, invitedUnits = {}, {}, {}, {}, {}
    local chatFilters, slashCommands, eventFrames, logs, menuModifiers = {}, {}, {}, {}, {}

    local state = {
        inRaid = false,
        inParty = false,
        inCombat = false,
        isLeader = true,
        realRoster = {},
        acceptCalled = 0,
        convertCalled = 0,
        leaveCalled = 0,
        lockdownMode = false,
        blockNonHwInvite = false,
        isHwContext = true,
        target = nil,
        playerMapID = 1423,
        playerX = 0.52,
        playerY = 0.48,
        viewedMapID = 1423,
        inInstance = false,
        level = 48,
        xp = 7800,
        xpMax = 10000,
        hp = 4200,
        hpMax = 5000,
        dead = false,
        secretHP = false,
    }

    local function makeWidget(kind, globalName, parent)
        local w = {
            _kind = kind, _name = globalName, _parent = parent,
            _shown = true, _enabled = true, _scripts = {}, _text = "", _checked = false, _w = 200, _h = 24,
        }
        function w:SetSize(width, height) self._w, self._h = width, height end
        function w:SetWidth(width) self._w = width end
        function w:SetHeight(height) self._h = height end
        function w:GetWidth() return self._w end
        function w:GetHeight() return self._h end
        function w:SetPoint() end
        function w:ClearAllPoints() end
        function w:GetPoint() return "TOPLEFT", nil, "TOPLEFT", 18, -120 end
        function w:GetCenter() return 500, 500 end
        function w:GetEffectiveScale() return 1.0 end
        function w:SetAllPoints() end
        function w:SetScale() end
        function w:SetFrameStrata() end
        function w:SetFrameLevel(lv) self._level = lv end
        function w:GetFrameLevel() return self._level or 10 end
        function w:SetClampedToScreen() end
        function w:SetMovable() end
        function w:EnableMouse() end
        function w:EnableMouseWheel() end
        function w:RegisterForDrag() end
        function w:RegisterForClicks() end
        function w:StartMoving() end
        function w:StopMovingOrSizing() end
        function w:SetBackdrop() end
        function w:SetBackdropColor() end
        function w:SetBackdropBorderColor() end
        function w:SetColorTexture() end
        function w:SetTexture() end
        function w:SetVertexColor() end
        function w:Raise() end
        function w:SetText(t) self._text = tostring(t or "") end
        function w:GetText() return self._text end
        function w:SetTextColor() end
        function w:SetJustifyH() end
        function w:SetJustifyV() end
        function w:SetWordWrap() end
        function w:SetAutoFocus() end
        function w:SetMultiLine() end
        function w:SetFontObject() end
        function w:SetTextInsets() end
        function w:SetFocus() end
        function w:ClearFocus() end
        function w:HighlightText() end
        function w:SetChecked(v) self._checked = v and true or false end
        function w:GetChecked() return self._checked end
        function w:IsEnabled() return self._enabled end
        function w:Show()
            local was = self._shown
            self._shown = true
            if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
            if not was and self._hooks and self._hooks.OnShow then
                for _, h in ipairs(self._hooks.OnShow) do h(self) end
            end
        end
        function w:Hide()
            local was = self._shown
            self._shown = false
            if was and self._scripts.OnHide then self._scripts.OnHide(self) end
            if was and self._hooks and self._hooks.OnHide then
                for _, h in ipairs(self._hooks.OnHide) do h(self) end
            end
        end
        function w:SetShown(v)
            if v then self:Show() else self:Hide() end
        end
        function w:IsShown() return self._shown end
        function w:IsMouseOver() return false end
        function w:RegisterEvent(ev)
            self._events = self._events or {}
            self._events[ev] = true
            eventFrames[self] = true
        end
        function w:SetScript(ev, fn) self._scripts[ev] = fn end
        function w:HookScript(ev, fn)
            self._hooks = self._hooks or {}
            self._hooks[ev] = self._hooks[ev] or {}
            table.insert(self._hooks[ev], fn)
        end
        function w:Click(btn)
            if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
        end
        function w:CreateFontString() return makeWidget("FontString", nil, self) end
        function w:CreateTexture()
            local t = makeWidget("Texture", nil, self)
            function t:AddMaskTexture() end
            return t
        end
        function w:CreateMaskTexture() return makeWidget("MaskTexture", nil, self) end
        return w
    end

    local env = setmetatable({}, { __index = _G })
    env.UIParent = makeWidget("Frame", "UIParent", nil)
    env.Minimap = makeWidget("Frame", "Minimap", env.UIParent)
    env.UISpecialFrames = {}
    env.SlashCmdList = slashCommands
    env.SOUNDKIT = { READY_CHECK = 1, IG_PLAYER_INVITE = 2, RAID_WARNING = 3 }
    env.Enum = { SendAddonMessageResult = { Success = 0, AddOnMessageLockdown = 11 } }
    env.ERR_CHAT_PLAYER_NOT_FOUND_S = "未找到名为\"%s\"的在线玩家。"
    env.QuickRaidDB = sharedDB

    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) logs[#logs + 1] = msg end }
    env.GameTooltip = { SetOwner = function() end, AddLine = function() end, AddDoubleLine = function() end, Show = function() end, Hide = function() end }
    env.StaticPopup_Hide = function() end
    env.CreateFrame = function(kind, gName, parent)
        local f = makeWidget(kind, gName, parent)
        if gName then env[gName] = f end
        return f
    end
    env.GetTime = function() return now end
    env.GetServerTime = function() return epoch end
    env.GetNormalizedRealmName = function() return realmName end
    env.GetRealmName = function() return realmName end
    env.UnitFullName = function(u)
        if u == "target" and state.target then return state.target.name, state.target.realm end
        return playerName, realmName
    end
    env.UnitName = function(u)
        if u == "player" then return playerName, realmName end
        return nil
    end
    env.UnitClass = function(u)
        if u == "target" and state.target then return state.target.classFile or "MAGE", state.target.classFile or "MAGE" end
        return classFile, classFile
    end
    env.UnitExists = function(u) return u == "target" and state.target ~= nil end
    env.UnitIsPlayer = function(u) return u == "target" and state.target and state.target.isPlayer or false end
    env.UnitFactionGroup = function(u)
        if u == "target" and state.target then return state.target.faction or "Alliance" end
        return "Alliance"
    end
    env.GetRealZoneText = function() return "东瘟疫之地" end
    env.InCombatLockdown = function() return state.inCombat end
    env.UnitIsAFK = function() return false end
    env.UnitLevel = function() return state.level end
    env.UnitXP = function() return state.xp end
    env.UnitXPMax = function() return state.xpMax end
    env.UnitHealth = function() return state.secretHP and "SECRET" or state.hp end
    env.UnitHealthMax = function() return state.hpMax end
    env.UnitIsDeadOrGhost = function() return state.dead end
    env.issecretvalue = function(v) return v == "SECRET" end
    env.IsInInstance = function() return state.inInstance, state.inInstance and "party" or "none" end

    env.CreateVector2D = function(x, y)
        return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
    end
    env.hooksecurefunc = function(tbl, methodName, hookFn)
        local orig = tbl[methodName]
        tbl[methodName] = function(...)
            local res = orig and orig(...) or nil
            hookFn(...)
            return res
        end
    end
    local MAP_NAMES = { [1415] = "东部王国", [1423] = "东瘟疫之地", [1453] = "暴风城", [1422] = "西瘟疫之地" }
    env.C_Map = {
        GetBestMapForUnit = function() return state.playerMapID end,
        GetPlayerMapPosition = function(mapID)
            if state.inInstance or not mapID then return nil end
            return env.CreateVector2D(state.playerX, state.playerY)
        end,
        GetMapInfo = function(mapID) return MAP_NAMES[mapID] and { name = MAP_NAMES[mapID] } or nil end,
        GetWorldPosFromMapPos = function(mapID, vec)
            if mapID == 1423 then return 0, env.CreateVector2D(vec.x * 100 + 200, vec.y * 100 + 100) end
            if mapID == 1453 then return 0, env.CreateVector2D(vec.x * 100 + 50, vec.y * 100 + 300) end
            return nil, nil
        end,
        GetMapPosFromWorldPos = function(cont, worldPos, targetMapID)
            if cont == 0 and targetMapID == 1415 and worldPos then
                return 1415, env.CreateVector2D(worldPos.x / 500, worldPos.y / 500)
            end
            return nil, nil
        end,
    }
    local mapCanvas = makeWidget("Frame", "MockWorldMapCanvas", nil)
    mapCanvas:SetSize(1000, 668)
    local wmFrame = makeWidget("Frame", "WorldMapFrame", env.UIParent)
    wmFrame._shown = false
    wmFrame.ScrollContainer = { Child = mapCanvas }
    function wmFrame:GetCanvas() return mapCanvas end
    function wmFrame:GetCanvasScale() return 1.0 end
    function wmFrame:GetMapID() return state.viewedMapID end
    function wmFrame:SetMapID(id) state.viewedMapID = id; if self.OnMapChanged then self:OnMapChanged() end end
    function wmFrame:OnMapChanged() end
    env.WorldMapFrame = wmFrame
    env.IsInRaid = function() return state.inRaid end
    env.IsInGroup = function() return state.inRaid or state.inParty end
    env.GetNumGroupMembers = function() return #state.realRoster end
    env.UnitIsGroupLeader = function() return state.isLeader end
    env.UnitIsGroupAssistant = function() return false end
    env.GetBuildInfo = function() return tocVersion >= 30000 and "3.80.2" or "1.60.1", "65432", "Dec 2026", tocVersion end
    env.PlaySound = function() end

    env.Menu = {
        ModifyMenu = function(tag, fn)
            menuModifiers[tag] = menuModifiers[tag] or {}
            table.insert(menuModifiers[tag], fn)
        end,
    }
    env.C_Timer = {
        After = function(delay, fn) timers[#timers + 1] = { fireAt = now + delay, fn = fn, cancelled = false } end,
        NewTicker = function(interval, fn)
            local t = { interval = interval, nextAt = now + interval, fn = fn, cancelled = false }
            function t:Cancel() self.cancelled = true end
            tickers[#tickers + 1] = t
            return t
        end,
    }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, payload, chatType, target)
            assertTrue(#payload <= 255, "Addon packet <= 255 bytes (got " .. #payload .. ")")
            if state.lockdownMode then return 11 end
            addonPackets[#addonPackets + 1] = { prefix = prefix, payload = payload, chatType = chatType, target = target }
            return 0
        end,
        SendChatMessage = function(text, chatType, _, target)
            chatWhispers[#chatWhispers + 1] = { text = text, chatType = chatType, target = target }
        end,
    }
    env.ChatFrameUtil = {
        AddMessageEventFilter = function(ev, fn)
            chatFilters[ev] = chatFilters[ev] or {}
            table.insert(chatFilters[ev], fn)
        end,
    }
    env.C_PartyInfo = {
        InviteUnit = function(name)
            if state.blockNonHwInvite and not state.isHwContext then
                error("ADDON_ACTION_BLOCKED: Hardware event required")
            end
            invitedUnits[#invitedUnits + 1] = name
        end,
        ConvertToRaid = function()
            state.convertCalled = state.convertCalled + 1
            state.inRaid = true
            state.inParty = false
        end,
        LeaveParty = function()
            state.leaveCalled = state.leaveCalled + 1
            state.inParty = false
            state.inRaid = false
            state.realRoster = {}
        end,
    }
    env.AcceptGroup = function() state.acceptCalled = state.acceptCalled + 1 end
    env.GetRaidRosterInfo = function(idx)
        local m = state.realRoster[idx]
        if not m then return nil end
        return m.name, 0, m.subgroup
    end
    env.SetRaidSubgroup = function(idx, subgroup)
        local count = 0
        for i = 1, #state.realRoster do
            if state.realRoster[i].subgroup == subgroup then count = count + 1 end
        end
        assertTrue(count < 5, "SetRaidSubgroup target group must have <5 players")
        state.realRoster[idx].subgroup = subgroup
    end
    env.SwapRaidSubgroup = function(a, b)
        state.realRoster[a].subgroup, state.realRoster[b].subgroup = state.realRoster[b].subgroup, state.realRoster[a].subgroup
    end

    -- Load all Lua files in TOC order
    local QR = {}
    local tocFile = assert(io.open(ADDON_DIR .. "/QuickRaid.toc", "r"))
    local luaFiles = {}
    for line in tocFile:lines() do
        local clean = line:gsub("\r", "")
        if clean ~= "" and not clean:match("^##") and not clean:match("^#") then
            luaFiles[#luaFiles + 1] = clean:gsub("\\", "/")
        end
    end
    tocFile:close()

    for _, relPath in ipairs(luaFiles) do
        local chunk, loadErr = loadfile(ADDON_DIR .. "/" .. relPath)
        assert(chunk, "Load error in " .. relPath .. ": " .. tostring(loadErr))
        setfenv(chunk, env)
        chunk("QuickRaid", QR)
    end

    local function fireEvent(ev, ...)
        for frame in pairs(eventFrames) do
            if frame._events and frame._events[ev] and frame._scripts.OnEvent then
                frame._scripts.OnEvent(frame, ev, ...)
            end
        end
    end

    local function advanceTime(dt)
        local targetT = now + dt
        while now < targetT do
            now = math.min(targetT, now + 0.1)
            epoch = epoch + 0.1
            local prevHw = state.isHwContext
            state.isHwContext = false
            for i = 1, #timers do
                local t = timers[i]
                if not t.cancelled and t.fireAt <= now then
                    t.cancelled = true
                    t.fn()
                end
            end
            for i = 1, #tickers do
                local tk = tickers[i]
                if not tk.cancelled and tk.nextAt <= now then
                    tk.nextAt = tk.nextAt + tk.interval
                    tk.fn()
                end
            end
            state.isHwContext = prevHw
        end
    end

    local function drainPackets()
        local out = addonPackets
        addonPackets = {}
        return out
    end

    fireEvent("ADDON_LOADED", "QuickRaid")
    fireEvent("PLAYER_LOGIN")

    return {
        QR = QR, env = env, state = state,
        fireEvent = fireEvent, advanceTime = advanceTime, drainPackets = drainPackets,
        chatWhispers = chatWhispers, invitedUnits = invitedUnits, chatFilters = chatFilters,
        slashCommands = slashCommands, menuModifiers = menuModifiers, luaFileCount = #luaFiles,
        getFullName = function() return playerName .. "-" .. realmName end,
    }
end

local function routeBetween(clients)
    for round = 1, 4 do
        local moved = false
        for _, sender in ipairs(clients) do
            local pkts = sender.drainPackets()
            if #pkts > 0 then
                moved = true
                for _, pkt in ipairs(pkts) do
                    for _, recv in ipairs(clients) do
                        if recv.QR.Compat.SamePlayer(pkt.target, recv.getFullName()) then
                            recv.fireEvent("CHAT_MSG_ADDON", pkt.prefix, pkt.payload, pkt.chatType, sender.getFullName())
                        end
                    end
                end
            end
        end
        if not moved then break end
    end
end

print("=== QuickRaid v1.0.0 自动化测试套件 (LuaJIT / Forever 16001 + Titan 38002 Mock) ===")

runTest("1. TOC 全量加载 (21文件) 与双版本数据表/统一单HUD/关注面板/地图图层无报错初始化", function()
    local c = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    assertEq(c.luaFileCount, 21, "TOC lists 21 Lua files (unified v1.0 architecture)")
    assertTrue(c.QR.Catalogs.forever ~= nil and c.QR.Catalogs.titan ~= nil, "Both isolated catalog files loaded")
    assertTrue(c.QR.Follows ~= nil, "Follows engine initialized")
    assertTrue(c.QR.Squad == nil, "Obsolete split Squad module fully removed")
    assertTrue(c.QR.UI.WorldMapPins.layer ~= nil, "WorldMapPins layer initialized")
    assertTrue(c.QR.UI.FollowsPanel.container ~= nil, "FollowsPanel embedded in ManagerFrame")
    assertTrue(c.QR._booted, "Booted")
    assertTrue(c.QR.UI.RaidHUD.frame ~= nil, "Unified Adaptive RaidHUD initialized")
    assertTrue(c.QR.UI.Manager.frame ~= nil, "ManagerFrame")
    assertTrue(c.QR.UI.Launch.container ~= nil, "LaunchPanel embedded in ManagerFrame")
    assertTrue(c.QR.UI.Dialogs.switchMainDialog ~= nil, "SwitchMainDialog")
    assertTrue(c.QR.UI.Dialogs.copyDialog ~= nil, "CopyCodeDialog")
    assertTrue(c.QR.UI.ContextMenu.registered == true, "ContextMenu")
end)

runTest("2. Base64url + 三层身份协议编解码与 40人分包重组 <=255字节", function()
    local c = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local orig = "QuickRaid 虚拟组队 | 测试中文 & 12345!"
    local enc = c.QR.Compat.Base64Encode(orig, true)
    assertEq(c.QR.Compat.Base64Decode(enc), orig, "Base64url roundtrip")

    local P = c.QR.Protocol
    local members = {}
    for i = 1, 40 do
        local key = "团员" .. i .. "-无尽之海"
        members[key] = {
            key = key, name = "团员" .. i, alias = "昵称" .. i, classFile = "DEATHKNIGHT", role = "DPS",
            group = math.ceil(i / 5), slot = ((i - 1) % 5) + 1,
            status = (i % 5 == 0) and "alt_online" or "online",
            activeChar = (i % 5 == 0) and ("小号" .. i .. "-无尽之海") or nil,
            activeClass = (i % 5 == 0) and "DRUID" or nil,
            zone = "东瘟疫 · 采药",
        }
    end
    local snap = P.Encode("SNAP", { "QR1", "3", "熔火之心", "40", "22:00", "陌上猛虎-无尽之海", "T123", P.EncodeMemberList(members) })
    local pkts = P.Packetize(snap)
    assertTrue(#pkts >= 4, "Split into >=4 packets")
    for i = 1, #pkts do assertTrue(#pkts[i] <= 245, "Packet <= 245 bytes") end
    local rec = nil
    for i = #pkts, 1, -1 do rec = P.FeedPacket("陌上猛虎-无尽之海", pkts[i]) end
    assertEq(rec, snap, "Out-of-order reassembly exact match")
    local _, f = P.Decode(rec)
    local dec = P.DecodeMemberList(f[8])
    assertEq(dec["团员5-无尽之海"].status, "alt_online", "Preserved alt_online status")
    assertEq(dec["团员5-无尽之海"].activeChar, "小号5-无尽之海", "Preserved activeChar")
    assertEq(dec["团员5-无尽之海"].alias, "昵称5", "Preserved member alias")
end)

runTest("3. 永久团队码 (QRT1) 一次绑定 -> 团员换小号登录自动反向报到 + 点亮大号席位", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local team = rl.QR.Identity:CreateOwnedTeam("猛虎固定团")
    local code = rl.QR.Identity:ExportTeamCode(team.teamId)
    assertTrue(code:sub(1, 5) == "QRT1:", "Starts with QRT1:")

    -- Member first logs in on MAIN character and pastes permanent team code ONCE!
    local memberSharedDB = {}
    local memMain = createMockWoW("铁血老陈", "无尽之海", "WARRIOR", memberSharedDB)
    local okJoin = memMain.QR.Identity:JoinTeamByCode(code, "老王")
    assertTrue(okJoin, "Member bound permanent team code")
    routeBetween({ rl, memMain })
    assertTrue(memMain.QR.Identity.teamHelloAcked[team.teamId] ~= nil, "Anchor welcomed member")

    -- Next day: RL imports/opens a 25-man raid listing 铁血老陈 in Group 1
    rl.QR.State:CreateRaid("奥杜尔25人", 25, "22:00")
    rl.QR.State.raid.members["铁血老陈-无尽之海"] = {
        key = "铁血老陈-无尽之海", name = "铁血老陈", alias = "老王", classFile = "WARRIOR", role = "TANK",
        group = 1, slot = 2, status = "waiting", zone = "等待上线", lastSeen = rl.env.GetTime(),
    }

    -- Member logs in on a BRAND NEW ALT (采药小德) using the SAME WoW account (shared QuickRaidDB)!
    local memAlt = createMockWoW("采药小德", "无尽之海", "DRUID", memberSharedDB)
    -- Wait 2 seconds after login -> AutoHelloOnLogin fires automatically!
    memAlt.advanceTime(2.0)
    routeBetween({ rl, memAlt })
    rl.advanceTime(0.5)
    routeBetween({ rl, memAlt })

    -- RL immediately sees 铁血老陈 lit up as ALT_ONLINE playing 采药小德!
    local m = rl.QR.State.raid.members["铁血老陈-无尽之海"]
    assertEq(m.status, "alt_online", "Main slot lit up as alt_online automatically!")
    assertEq(m.activeChar, "采药小德-无尽之海", "Active alt char recognized!")
    assertEq(m.unverifiedAlt, false, "Verified via permanent team code + account chars!")
    -- And the alt's client automatically received the raid snapshot and popped up RaidHUD!
    assertTrue(memAlt.QR.State.raid ~= nil, "Alt client received active raid snapshot")
    assertTrue(memAlt.QR.UI.RaidHUD.frame:IsShown(), "Alt client shows top-left RaidHUD")
    assertEq(memAlt.QR.State:GetMyMember().key, "铁血老陈-无尽之海", "Alt sees own scheduled main slot")
end)

runTest("4. QuickRaid 新版 QRVP2 多车排班导入 + 挂机巡检发现已知小号", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local altClient = createMockWoW("火法小刀", "无尽之海", "MAGE")

    -- Build a multi-run QRVP2 payload (Run 1: 25-man, Run 2: 40-man) with knownAlts!
    local jsonPayload = rl.QR.ImportExport.EncodeJSON({
        protocol = "QRVP", schemaVersion = 2,
        activityId = "ACT_99", activityName = "周五双车", publicationNumber = 3,
        runs = {
            {
                runKey = "car1", title = "周五1车·奥杜尔", startTime = "20:00", capacity = 25,
                slots = {
                    { seatIndex = 0, role = "TANK", memberAlias = "小刀", character = { name = "暗影刀锋", realm = "无尽之海", classCode = "rogue" }, knownAlts = { "火法小刀" } },
                },
            },
            {
                runKey = "car2", title = "周六2车·熔火之心", startTime = "22:00", capacity = 40,
                slots = {
                    { seatIndex = 5, role = "HEALER", memberAlias = "奶爸", character = { name = "圣光奶爸", realm = "无尽之海", classCode = "paladin" }, knownAlts = {} },
                },
            },
        },
    })
    local parsed, err = rl.QR.ImportExport.ParseAny("QRVP2:" .. rl.QR.Compat.Base64Encode(jsonPayload, true))
    assertTrue(parsed ~= nil, "QRVP2 parsed: " .. tostring(err))
    assertEq(#parsed.runs, 2, "2 runs parsed")

    -- Load Run 1 -> Scanner automatically probes main + knownAlt ("火法小刀")!
    assertTrue(rl.QR.State:LoadImportedActivity(parsed, 1), "Run 1 activated")
    rl.advanceTime(0.6)
    routeBetween({ rl, altClient })

    -- Alt received the scanner's virtual invite directly on 火法小刀!
    assertTrue(altClient.QR.State.incomingInvite ~= nil, "Known alt discovered by idle scanner!")
    assertEq(altClient.QR.State.incomingInvite.scheduledChar, "暗影刀锋-无尽之海", "Invite specifies scheduled main")

    -- Alt accepts -> RL slot flips to alt_online!
    altClient.QR.State:RespondToIncomingInvite(true, false)
    routeBetween({ rl, altClient })
    assertEq(rl.QR.State.raid.members["暗影刀锋-无尽之海"].status, "alt_online", "RL sees known alt online")

    -- Switch to Run 2 (40-man)!
    assertTrue(rl.QR.State:ActivateImportedRun(2), "Switched to Run 2")
    assertEq(rl.QR.State.raid.size, 40, "Run 2 is 40-man")
end)

runTest("5. 兼容旧版 QuickRaid 小程序 TRG_DATA_V1 排班导入", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local legacyJson = '{"eventId":"EV1","eventName":"老小程序25人团","participants":[{"name":"狂暴战","class":"warrior","spec":"fury","role":"DPS","position":1},{"name":"神牧","class":"priest","spec":"holy","role":"HEALER","position":6}]}'
    local str = "TRG_DATA_V1:" .. rl.QR.Compat.Base64Encode(legacyJson, false)
    local parsed, err = rl.QR.ImportExport.ParseAny(str)
    assertTrue(parsed ~= nil, "Legacy TRG_DATA_V1 parsed: " .. tostring(err))
    assertTrue(rl.QR.State:LoadImportedActivity(parsed, 1), "Legacy run loaded")
    assertEq(rl.QR.State.raid.members["狂暴战-无尽之海"].group, 1, "Position 1 -> Group 1")
    assertEq(rl.QR.State.raid.members["神牧-无尽之海"].group, 2, "Position 6 -> Group 2")
end)

runTest("6. 两段式开团：吹响集合号催小号切大号 -> 大号落地变绿 -> 满2人转团 -> 自动接组", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local memDB = {}
    local altClient = createMockWoW("采药小德", "无尽之海", "DRUID", memDB)

    local team = rl.QR.Identity:CreateOwnedTeam("猛虎固定团")
    local code = rl.QR.Identity:ExportTeamCode(team.teamId)
    altClient.QR.Identity:JoinTeamByCode(code, "老王")
    routeBetween({ rl, altClient })

    rl.QR.State:CreateRaid("奥杜尔25人", 25, "22:00")
    rl.QR.State.raid.members["铁血老陈-无尽之海"] = {
        key = "铁血老陈-无尽之海", name = "铁血老陈", alias = "老王", classFile = "WARRIOR", role = "TANK",
        group = 1, slot = 2, status = "alt_online", activeChar = "采药小德-无尽之海", activeClass = "DRUID",
        zone = "东瘟疫", lastSeen = rl.env.GetTime(),
    }
    rl.QR.State:SendSnapshotTo("采药小德-无尽之海")
    rl.advanceTime(0.5)
    routeBetween({ rl, altClient })

    -- RL triggers Call-to-Arms -> altClient receives SWITCH_MAIN modal directly on 采药小德!
    rl.QR.Bridge:StartCallToArms("开组了！")
    rl.advanceTime(0.3)
    routeBetween({ rl, altClient })
    assertTrue(altClient.QR.UI.Dialogs.switchMainDialog:IsShown(), "Online alt received Switch-to-Main alert modal!")
    assertEq(rl.QR.Bridge:FindQueueItem("铁血老陈-无尽之海").state, "alt_switching", "Queue shows alt_switching")

    -- Player relogs onto scheduled MAIN (铁血老陈)!
    local mainClient = createMockWoW("铁血老陈", "无尽之海", "WARRIOR", memDB)
    mainClient.advanceTime(2.0)
    routeBetween({ rl, mainClient })

    -- RL queue flips to pending automatically & hardware click invites main!
    assertEq(rl.QR.State.raid.members["铁血老陈-无尽之海"].status, "online", "Main is now online")
    assertEq(rl.QR.Bridge:FindQueueItem("铁血老陈-无尽之海").state, "pending", "Queue automatically ready to invite!")

    rl.state.isHwContext = true
    rl.QR.Bridge:OnLaunchButtonClick()
    assertEq(#rl.invitedUnits, 1, "RL invited main char")
    assertEq(rl.invitedUnits[1], "铁血老陈-无尽之海", "Invited scheduled MAIN, not the alt!")

    -- Main auto-accepts RL's real invite!
    mainClient.fireEvent("PARTY_INVITE_REQUEST", "陌上猛虎-无尽之海")
    assertEq(mainClient.state.acceptCalled, 1, "Main auto-accepted real raid invite")

    -- 2nd player joins -> ConvertToRaid fires!
    rl.state.inParty = true
    rl.state.realRoster = {
        { name = "陌上猛虎-无尽之海", subgroup = 1 },
        { name = "铁血老陈-无尽之海", subgroup = 1 },
    }
    rl.fireEvent("GROUP_ROSTER_UPDATE")
    assertEq(rl.state.convertCalled, 1, "ConvertToRaid fired at 2 members")
end)

runTest("7. 陌生未登记小号防冒充保护 + 团长一键核实入库", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.Identity:CreateOwnedTeam("猛虎固定团")
    rl.QR.State:CreateRaid("熔火之心", 40, "22:00")
    rl.QR.State.raid.members["大佬战士-无尽之海"] = {
        key = "大佬战士-无尽之海", name = "大佬战士", alias = "大佬", classFile = "WARRIOR", role = "TANK",
        group = 1, slot = 2, status = "waiting", zone = "等待上线", lastSeen = rl.env.GetTime(),
    }

    -- Unverified alt (no team joinKey, not in knownAlts) claims to be 大佬战士
    rl.QR.State:HandleMemberHello("陌生小号-无尽之海", {
        verifiedTeam = false, scheduledChar = "大佬战士-无尽之海", activeClass = "MAGE", zone = "暴风城",
    })
    local m = rl.QR.State.raid.members["大佬战士-无尽之海"]
    assertEq(m.status, "alt_online", "Marked alt_online")
    assertEq(m.unverifiedAlt, true, "Flagged unverifiedAlt=true for RL review!")

    -- RL clicks confirm -> permanently saved to team directory!
    rl.QR.State:ConfirmUnverifiedAlt("大佬战士-无尽之海")
    assertEq(m.unverifiedAlt, false, "Cleared unverifiedAlt flag")
    local resolved = rl.QR.Identity:FindMainByAltInDirectory(rl.QR.State.raid.teamId, "陌生小号-无尽之海")
    assertEq(resolved, "大佬战士-无尽之海", "Saved alt permanently into RL team directory")
end)

runTest("8. 10 / 20 / 25 / 40 四档规模切换与缩容保护", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.State:CreateRaid("黑石塔", 10, "20:00")
    assertEq(rl.QR.State:GetMaxGroups(), 2, "10-man = 2 groups")
    assertTrue(rl.QR.State:UpdateMeta("奥杜尔", 25, "21:00"), "Switch to 25-man")
    assertEq(rl.QR.State:GetMaxGroups(), 5, "25-man = 5 groups")
    rl.QR.State:AddPlaceholder("五队牧师", 5, "HEALER", "PRIEST", false)
    assertTrue(rl.QR.State:UpdateMeta("黑石塔", 10, "21:00"), "Shrink 25 -> 10 relocates group 5")
    local _, p = rl.QR.State:FindMember("五队牧师")
    assertTrue(p.group >= 1 and p.group <= 2, "Relocated into 1..2")
end)

runTest("9. 5秒无插件回执 -> 转无插件占位 + 密语通知", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.State:CreateRaid("祖尔格拉布", 20, "21:30")
    rl.QR.State:SendVirtualInvite("路人猎手", 4)
    rl.advanceTime(5.5)
    assertTrue(rl.QR.State.pendingInvites["路人猎手-无尽之海"].noAddon == true, "Flagged noAddon after 5s")
    assertTrue(rl.QR.State:ConvertPendingToPlaceholder("路人猎手-无尽之海"), "Converted")
    assertEq(#rl.chatWhispers, 1, "Whispered placeholder")
end)

runTest("10. 离线系统红字精准过滤与副本通信锁容错", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.Comm:TrackOutboundWhisper("掉线法神-无尽之海", true)
    local filterFn = rl.chatFilters["CHAT_MSG_SYSTEM"][1]
    assertTrue(filterFn(nil, "CHAT_MSG_SYSTEM", '未找到名为"掉线法神"的在线玩家。') == true, "Swallowed known probe offline error")
    assertTrue(filterFn(nil, "CHAT_MSG_SYSTEM", '未找到名为"无关玩家"的在线玩家。') == false, "Preserved unrelated system msg")

    rl.state.lockdownMode = true
    rl.QR.Comm:SendWhisper("测试玩家-无尽之海", "HB", { "QR1", "1", "副本", "0", "1", "0" }, "NORMAL")
    assertTrue(rl.QR.Comm.isLockedDown == true, "Detected AddOnMessageLockdown")
end)

runTest("11. Step 4 真实团队小队归位算法（含满员互换与路人）", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.State:CreateRaid("奥杜尔25人", 25, "22:00")
    for i = 1, 4 do rl.QR.State.raid.members["T" .. i .. "-无尽之海"] = { key = "T" .. i .. "-无尽之海", name = "T" .. i, classFile = "WARRIOR", role = "TANK", group = 1, slot = i + 1, status = "online" } end
    for i = 1, 5 do rl.QR.State.raid.members["M" .. i .. "-无尽之海"] = { key = "M" .. i .. "-无尽之海", name = "M" .. i, classFile = "ROGUE", role = "DPS", group = 2, slot = i, status = "online" } end
    rl.state.inRaid = true
    rl.state.realRoster = {
        { name = "陌上猛虎-无尽之海", subgroup = 1 },
        { name = "M1-无尽之海", subgroup = 1 }, { name = "M2-无尽之海", subgroup = 1 },
        { name = "M3-无尽之海", subgroup = 1 }, { name = "M4-无尽之海", subgroup = 1 },
        { name = "T1-无尽之海", subgroup = 2 }, { name = "T2-无尽之海", subgroup = 2 },
        { name = "路人甲-无尽之海", subgroup = 2 }, { name = "T3-无尽之海", subgroup = 2 },
        { name = "T4-无尽之海", subgroup = 2 }, { name = "M5-无尽之海", subgroup = 3 },
    }
    local steps = 0
    while steps < 30 do
        local st = rl.QR.Bridge:SyncOneSubgroupStep()
        if st == "DONE" then break end
        assertEq(st, "MOVED", "Clean move/swap")
        steps = steps + 1
    end
    local byName = {}
    for _, rm in ipairs(rl.state.realRoster) do byName[rm.name] = rm.subgroup end
    for k, m in pairs(rl.QR.State.raid.members) do assertEq(byName[k], m.group, "Matched " .. k) end
end)

runTest("12. 右键玩家头像/血条菜单（默认建 5 人虚拟小队 + 关注选项 + 过滤NPC/敌对阵营）", function()
    local c = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local function fakeRoot()
        local items = {}
        local r = { items = items }
        function r:CreateDivider() items[#items + 1] = { kind = "div" } end
        function r:CreateTitle(t) items[#items + 1] = { kind = "title", text = t } end
        function r:CreateButton(t, cb) local sub = fakeRoot(); items[#items + 1] = { kind = "btn", text = t, cb = cb, sub = sub }; return sub end
        return r
    end
    c.state.target = { name = "拍卖师", realm = "无尽之海", isPlayer = false, faction = "Alliance" }
    local r1 = fakeRoot()
    c.menuModifiers["MENU_UNIT_PLAYER"][1](nil, r1, { unit = "target", name = "拍卖师" })
    assertEq(#r1.items, 0, "NPC skipped")

    c.state.target = { name = "部落战神", realm = "无尽之海", isPlayer = true, faction = "Horde" }
    local rHorde = fakeRoot()
    c.menuModifiers["MENU_UNIT_PLAYER"][1](nil, rHorde, { unit = "target", name = "部落战神" })
    assertEq(#rHorde.items, 0, "Opposite faction (Horde) skipped")

    c.state.target = { name = "红尘听雨", realm = "无尽之海", isPlayer = true, faction = "Alliance" }
    local r2 = fakeRoot()
    c.menuModifiers["MENU_UNIT_PLAYER"][1](nil, r2, { unit = "target", name = "红尘听雨", server = "无尽之海" })
    local btn, flwBtn = nil, nil
    for _, it in ipairs(r2.items) do
        if it.kind == "btn" and it.text:find("虚拟小队邀请", 1, true) then btn = it end
        if it.kind == "btn" and it.text:find("关注该玩家", 1, true) then flwBtn = it end
    end
    assertTrue(btn ~= nil, "Right-click virtual party invite button present")
    assertTrue(flwBtn ~= nil, "Right-click Follow button present")
    btn.cb()
    assertTrue(c.QR.State.raid ~= nil and c.QR.State.pendingInvites["红尘听雨-无尽之海"] ~= nil, "Auto-created & invited")
    assertEq(c.QR.State.raid.title, "虚拟小队", "Auto-created group uses 5-man 虚拟小队 (no Ulduar!)")
    assertEq(c.QR.State.raid.size, 5, "Right-click before raid starts a 5-man virtual party!")
    assertTrue(c.QR.State:IsPartyMode(), "IsPartyMode() is true")
    flwBtn.cb()
    assertTrue(c.QR.Follows:IsFollowing("红尘听雨-无尽之海"), "Follow action saved contact")
end)

runTest("13. /qr 斜杠命令全覆盖（party + follows + demo 5/20/25/popup/call/alt + map + diag）", function()
    local c = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    local cmd = c.slashCommands["QUICKRAID"]
    cmd("party")
    assertEq(c.QR.State.raid.size, 5, "/qr party creates 5-man virtual party")
    assertTrue(c.QR.UI.RaidHUD.frame:IsShown(), "Adaptive Party HUD visible")
    cmd("follows")
    assertEq(c.QR.UI.Manager.activeTab, "follows", "/qr follows opens Follows tab")
    cmd("demo 5")
    assertEq(c.QR.State.raid.size, 5, "/qr demo 5 loads 5-man demo party")
    cmd("demo 25")
    assertEq(c.QR.State.raid.size, 25, "demo 25")
    assertTrue(c.QR.UI.RaidHUD.frame:IsShown(), "HUD visible")
    cmd("demo alt")
    assertTrue(c.QR.UI.Dialogs.switchMainDialog:IsShown(), "demo alt switch modal shown")
    cmd("team")
    assertEq(c.QR.UI.Manager.activeTab, "advanced", "team maps to advanced tab")
    assertEq(c.QR.UI.Manager.advancedSub, "team", "advanced team subtab selected")
    cmd("import")
    assertEq(c.QR.UI.Manager.activeTab, "advanced", "import maps to advanced tab")
    assertEq(c.QR.UI.Manager.advancedSub, "import", "advanced import subtab selected")
    cmd("map")
    assertEq(c.QR.State.db.settings.showWorldMapPins, false, "/qr map toggled pins off")
    cmd("map")
    assertEq(c.QR.State.db.settings.showWorldMapPins, true, "/qr map toggled pins back on")
    cmd("diag")
    cmd("disband")
    assertTrue(c.QR.State.raid == nil, "disbanded")
end)

runTest("14. 第一阶段轻场景：团长生成活动码 (QRA1) -> 大号/小号贴码自助落座 -> 小号切大号自动认亲", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.State:CreateRaid("熔火之心", 25, "22:00")
    local actCode, err = rl.QR.State:ExportActivityCode()
    assertTrue(actCode ~= nil and actCode:sub(1, 5) == "QRA1:", "Generated QRA1 activity code: " .. tostring(err))
    assertTrue(#actCode < 120, "Activity code is compact single-line (" .. #actCode .. " chars)")

    -- Member A joins directly on Main as HEALER -> auto-seated in last group (Group 5)!
    local memHeal = createMockWoW("神圣赞美诗", "无尽之海", "PRIEST")
    memHeal.QR.UI.Manager:Show("raid")
    local okA = memHeal.QR.State:JoinRaidByCode(actCode, "HEALER", "", "诗诗")
    assertTrue(okA, "Healer sent JOIN_CODE")
    routeBetween({ rl, memHeal })
    rl.advanceTime(0.4)
    routeBetween({ rl, memHeal })

    local mHeal = rl.QR.State.raid.members["神圣赞美诗-无尽之海"]
    assertTrue(mHeal ~= nil, "Healer added automatically without RL clicking accept")
    assertEq(mHeal.group, 5, "Healer smart-seated in Group 5")
    assertEq(mHeal.alias, "诗诗", "Alias preserved")
    assertTrue(memHeal.QR.State.raid.pendingJoin == false, "Healer join confirmed")
    assertTrue(not memHeal.QR.UI.Manager.frame:IsShown(), "ManagerFrame auto-closed on confirmed join")
    assertTrue(memHeal.QR.UI.RaidHUD.frame:IsShown(), "Top-left RaidHUD auto-opened!")

    -- Member B joins while playing ALT (采药小德) specifying scheduled Main (铁血老陈, TANK) -> Group 1!
    local memBDB = {}
    local memBAlt = createMockWoW("采药小德", "无尽之海", "DRUID", memBDB)
    local okB = memBAlt.QR.State:JoinRaidByCode(actCode, "TANK", "铁血老陈", "老王")
    assertTrue(okB, "Alt sent JOIN_CODE with scheduled main")
    routeBetween({ rl, memBAlt, memHeal })
    rl.advanceTime(0.4)
    routeBetween({ rl, memBAlt, memHeal })

    local mTank = rl.QR.State.raid.members["铁血老陈-无尽之海"]
    assertTrue(mTank ~= nil, "Scheduled main slot created for alt joiner")
    assertEq(mTank.group, 1, "Tank smart-seated in Group 1")
    assertEq(mTank.status, "alt_online", "RL sees Tank playing alt 采药小德")
    assertEq(mTank.activeChar, "采药小德-无尽之海", "Active char is alt")
    assertEq(mTank.unverifiedAlt, false, "Verified via activity joinKey!")

    -- Later at 21:55, Member B logs off alt and logs onto MAIN (铁血老陈) -> auto-reconnects & flips to online!
    local memBMain = createMockWoW("铁血老陈", "无尽之海", "WARRIOR", memBDB)
    memBMain.advanceTime(2.0)
    routeBetween({ rl, memBMain })
    assertEq(rl.QR.State.raid.members["铁血老陈-无尽之海"].status, "online", "Main auto-verified via joinKey & flipped to online!")
end)

runTest("15. 活动码异常容错：团长暂离自动重连 + 活动已结束返回 JOIN_ERR 清理", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.QR.State:CreateRaid("黑石塔", 10, "21:00")
    local actCode = rl.QR.State:ExportActivityCode()

    -- Member joins while RL is momentarily unreachable (packets dropped)
    local mem = createMockWoW("奥爆小雪", "无尽之海", "MAGE")
    mem.QR.State:JoinRaidByCode(actCode, "DPS", "", "小雪")
    mem.drainPackets() -- simulate RL offline during first attempt
    assertTrue(mem.QR.State.raid.pendingJoin == true, "Stays in pendingJoin waiting state")

    -- 40s later ticker auto-retries -> RL is online now -> succeeds!
    mem.advanceTime(41.0)
    routeBetween({ rl, mem })
    rl.advanceTime(0.4)
    routeBetween({ rl, mem })
    assertTrue(mem.QR.State.raid.pendingJoin == false, "Auto-retry connected when RL returned!")
    assertTrue(rl.QR.State.raid.members["奥爆小雪-无尽之海"] ~= nil, "Member joined after retry")

    -- Test JOIN_ERR when another player pastes an ended activity code
    rl.QR.State:DisbandRaid()
    local lateMem = createMockWoW("迟到猎人", "无尽之海", "HUNTER")
    lateMem.QR.State:JoinRaidByCode(actCode, "DPS", "", "迟到")
    routeBetween({ rl, lateMem })
    assertTrue(lateMem.QR.State.raid == nil, "Ended activity code receives JOIN_ERR and cleans up local state")
end)

runTest("16. 世界大地图虚拟团员定位：增量上报 + 团长打包同步 + 大陆跨区投影 + 进真团自动隐藏 + Demo点位", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    rl.state.playerMapID, rl.state.playerX, rl.state.playerY = 1423, 0.40, 0.45
    rl.QR.State:CreateRaid("奥杜尔25人", 25, "22:00")
    local actCode = rl.QR.State:ExportActivityCode()

    local m1 = createMockWoW("盾墙大熊", "无尽之海", "WARRIOR")
    m1.state.playerMapID, m1.state.playerX, m1.state.playerY = 1423, 0.62, 0.38
    local m2 = createMockWoW("采药小德", "无尽之海", "DRUID")
    m2.state.playerMapID, m2.state.playerX, m2.state.playerY = 1453, 0.55, 0.60

    m1.QR.State:JoinRaidByCode(actCode, "TANK", "", "老熊")
    m2.QR.State:JoinRaidByCode(actCode, "TANK", "熊坦阿木", "阿木")
    routeBetween({ rl, m1, m2 })
    rl.advanceTime(0.4)
    routeBetween({ rl, m1, m2 })

    -- Members report locations via 10s ticker -> RL batches via LOCB
    m1.advanceTime(10.5)
    m2.advanceTime(10.5)
    routeBetween({ rl, m1, m2 })
    rl.advanceTime(10.5)
    routeBetween({ rl, m1, m2 })

    -- Open World Map on zone 1423 (Eastern Plaguelands): m1 sees RL (not self)
    m1.state.viewedMapID = 1423
    m1.env.WorldMapFrame:Show()
    assertEq(#m1.QR.UI.WorldMapPins.visiblePins, 1, "Zone 1423 shows RL pin (excluding self & Stormwind alt)")

    -- Switch World Map to Continent 1415 (Eastern Kingdoms): m1 sees BOTH RL (1423) AND alt m2 (1453)!
    m1.env.WorldMapFrame:SetMapID(1415)
    assertEq(#m1.QR.UI.WorldMapPins.visiblePins, 2, "Continent map projects teammates across different zones!")

    -- Stationary idle check: next 10s without moving sends 0 LOC packets!
    m1.drainPackets()
    m1.advanceTime(10.5)
    assertEq(#m1.drainPackets(), 0, "Stationary player sends 0 redundant LOC packets")

    -- Entering real raid auto-hides virtual map pins so zero overlap with Blizzard's native raid dots!
    m1.state.inRaid = true
    m1.QR.UI.WorldMapPins:Refresh()
    assertEq(#m1.QR.UI.WorldMapPins.visiblePins, 0, "Virtual map pins auto-hidden inside real raid")
    assertTrue(not m1.QR.UI.WorldMapPins.layer:IsShown(), "World map pin layer hidden inside real raid")

    -- Demo mode populates realistic map pins immediately around current zone!
    local demoC = createMockWoW("演示玩家", "无尽之海", "MAGE")
    demoC.state.playerMapID, demoC.state.viewedMapID = 1423, 1423
    demoC.QR.State:LoadDemoRaid(25)
    demoC.env.WorldMapFrame:Show()
    assertTrue(#demoC.QR.UI.WorldMapPins.visiblePins >= 15, "Demo 25 renders 15+ teammate pins on World Map")
end)

runTest("17. 单窗口互斥与纯角色视角分离：HUD/Manager互斥 + 内嵌开组页签 + 弹窗互斥 + 团员零团长控件", function()
    local rl = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    -- Empty home screen: compact 620px, RL tabs hidden, 1-click raid preset auto-sets size!
    rl.QR.UI.Manager:Show()
    assertEq(rl.QR.UI.Manager.frame:GetWidth(), 620, "Empty Home uses compact 620px window")
    assertTrue(not rl.QR.UI.Manager.frame._rlTabs.raid:IsShown(), "RL tabs hidden on empty Home screen")
    -- Clicking preset #1 on Forever (深穴) automatically sets size=10 without any manual size picker!
    rl.QR.UI.Manager.frame._raidPresetBtns[1]:Click()
    assertEq(rl.QR.UI.Manager.selectedRaidName, "深穴", "Preset #1 selects 深穴")
    assertEq(rl.QR.UI.Manager.createSize, 10, "深穴 automatically locks raid size to 10")
    -- Clicking preset #2 on Forever (海加尔峰) automatically sets size=20!
    rl.QR.UI.Manager.frame._raidPresetBtns[2]:Click()
    assertEq(rl.QR.UI.Manager.selectedRaidName, "海加尔峰", "Preset #2 selects 海加尔峰")
    assertEq(rl.QR.UI.Manager.createSize, 20, "海加尔峰 automatically locks raid size to 20")
    -- Clicking preset #3 on Forever (奥妮克希亚的巢穴) automatically sets size=40!
    rl.QR.UI.Manager.frame._raidPresetBtns[3]:Click()
    assertEq(rl.QR.UI.Manager.selectedRaidName, "奥妮克希亚的巢穴", "Preset #3 selects 奥妮克希亚的巢穴")
    assertEq(rl.QR.UI.Manager.createSize, 40, "奥妮克希亚 automatically locks raid size to 40")

    -- RL creates 25-man raid -> Manager shows RL 3-step tabs, top-left HUD stays hidden while Manager is open!
    rl.QR.State:CreateRaid("奥杜尔25人", 25, "22:00")
    assertEq(rl.QR.UI.Manager.frame:GetWidth(), 884, "RL workspace uses 884px")
    assertTrue(rl.QR.UI.Manager.frame._rlTabs.raid:IsShown(), "RL Tab 1 shown")
    assertTrue(rl.QR.UI.Manager.frame._rlTabs.launch:IsShown(), "RL Tab 2 shown")
    assertTrue(not rl.QR.UI.RaidHUD.frame:IsShown(), "HUD auto-hidden while Manager is open (never 2 grids!)")

    -- Opening Launch switches inside SAME single window (no separate QuickRaidLaunchFrame!)
    rl.QR.UI.Launch:Show()
    assertEq(rl.QR.UI.Manager.activeTab, "launch", "Launch console opens inline inside Manager Tab 2")
    assertTrue(rl.env.QuickRaidLaunchFrame == nil, "No separate stacked Launch window exists")
    assertTrue(rl.env.QuickRaidHardwareInviteBtn ~= nil, "Global hardware macro button still preserved")

    -- Closing Manager automatically restores top-left RaidHUD!
    rl.QR.UI.Manager.frame:Hide()
    assertTrue(rl.QR.UI.RaidHUD.frame:IsShown(), "Closing Manager automatically restores top-left HUD")

    -- Modal Dialog Mutex: opening Call dialog auto-hides Invite dialog!
    rl.QR.UI.Dialogs:ShowInvite({ leader = "A", raidId = "R1", title = "T", size = 25, startTime = "22:00", subgroup = 1, memberCount = 5, onlineCount = 5 })
    assertTrue(rl.QR.UI.Dialogs.inviteDialog:IsShown(), "Invite dialog shown")
    rl.QR.UI.Dialogs:ShowSwitchMain({ leader = "A", raidTitle = "T", scheduledChar = "大熊", note = "切号" })
    assertTrue(rl.QR.UI.Dialogs.switchMainDialog:IsShown(), "Switch-main dialog shown")
    assertTrue(not rl.QR.UI.Dialogs.inviteDialog:IsShown(), "Previous modal auto-closed (strict modal mutex)")

    -- Member joins via code -> opening Manager shows PURE Member view (796px, zero RL tabs, zero launch tab!)
    local actCode = rl.QR.State:ExportActivityCode()
    local mem = createMockWoW("圣光奶爸", "无尽之海", "PALADIN")
    mem.QR.State:JoinRaidByCode(actCode, "HEALER", "", "奶爸")
    routeBetween({ rl, mem })
    rl.advanceTime(0.4)
    routeBetween({ rl, mem })

    mem.QR.UI.Manager:Show("launch") -- Member attempting to open launch falls back cleanly to raid!
    assertEq(mem.QR.UI.Manager.activeTab, "raid", "Member cannot enter RL launch tab")
    assertEq(mem.QR.UI.Manager.frame:GetWidth(), 796, "Member view uses clean 796px layout")
    assertTrue(not mem.QR.UI.Manager.frame._rlTabs.raid:IsShown(), "Member sees zero RL top tabs")
    assertTrue(not mem.QR.UI.Manager.frame._rlSide:IsShown(), "Member sees zero RL sidebar controls")
    assertTrue(mem.QR.UI.Manager.frame._memberSide:IsShown(), "Member sees pure Member sidebar")
    assertTrue(not mem.QR.UI.RaidHUD.frame:IsShown(), "Member HUD auto-hidden while Manager is open")
end)

runTest("18. 统一 5 人虚拟小队 -> 统一 /q 聊天/坐标/升级/阵亡求救 -> 无损升级为团本 (全员留 1 队) + Secret防崩", function()
    local leader = createMockWoW("陌上猛虎", "无尽之海", "ROGUE")
    leader.QR.Identity:SetAlias("猛虎")
    leader.QR.State:CreateParty("日常五人组")
    assertTrue(leader.QR.State:IsPartyMode(), "Created 5-man virtual party")
    local code = leader.QR.State:ExportActivityCode()
    assertTrue(code and code:sub(1, 5) == "QRA1:", "5-man virtual party uses unified QRA1 code!")

    local b = createMockWoW("熊坦阿木", "无尽之海", "DRUID")
    local c = createMockWoW("奥爆小雪", "无尽之海", "MAGE")
    b.state.level, b.state.xp, b.state.xpMax = 47, 8200, 10000
    b.state.playerMapID, b.state.playerX, b.state.playerY = 1423, 0.32, 0.48
    c.state.level, c.state.hp, c.state.hpMax = 52, 3000, 4000
    assertTrue(b.QR.State:JoinRaidByCode(code, "TANK", "", "阿木"), "B joined 5-man party")
    assertTrue(c.QR.State:JoinRaidByCode(code, "DPS", "", "小雪"), "C joined 5-man party")
    routeBetween({ leader, b, c })
    leader.advanceTime(0.4)
    routeBetween({ leader, b, c })

    assertEq(b.QR.State:GetMemberCount(), 3, "B sees 3 party members")
    assertTrue(b.QR.State:IsPartyMode(), "B is in 5-man party mode")
    assertTrue(b.QR.UI.RaidHUD.frame._partyBox:IsShown(), "Unified RaidHUD renders Party view when size==5")

    -- /q chat with item link & /q pos coordinates relayed via leader to ALL party members!
    b.slashCommands["QUICKRAIDCHAT"]("出紫装啦 [克罗之刃]！")
    b.slashCommands["QUICKRAIDCHAT"]("pos")
    routeBetween({ leader, b, c })
    local foundChat, foundPos = false, false
    for _, entry in ipairs(c.QR.State.chatLog) do
        if entry.text:find("克罗之刃", 1, true) then foundChat = true end
        if entry.text:find("32.0, 48.0", 1, true) then foundPos = true end
    end
    assertTrue(foundChat, "C received relayed /q party chat message")
    assertTrue(foundPos, "C received relayed /q pos exact coordinates")

    -- Level up celebration + Death SOS coordinates!
    b.state.level = 48
    b.fireEvent("PLAYER_LEVEL_UP", 48)
    b.state.dead = true
    b.fireEvent("PLAYER_DEAD")
    routeBetween({ leader, b, c })
    leader.advanceTime(0.5); b.advanceTime(0.5)
    routeBetween({ leader, b, c })
    local sawLvl, sawDead = false, false
    for _, entry in ipairs(c.QR.State.chatLog) do
        if entry.isEvent and entry.text:find("Lv.48", 1, true) then sawLvl = true end
        if entry.isEvent and entry.text:find("32.0, 48.0", 1, true) then sawDead = true end
    end
    assertTrue(sawLvl, "Level-up celebration relayed to party")
    assertTrue(sawDead, "Death SOS with exact coordinates relayed to party")
    assertTrue(leader.QR.State.raid.members["熊坦阿木-无尽之海"].dead == true, "Dead SOS flag synced onto member")

    -- 1-click real 5-man party invite WITHOUT ConvertToRaid!
    local invCnt = leader.QR.State:InviteOnlinePartyToRealGroup()
    assertEq(invCnt, 2, "1-click invited 2 online party members into real 5-man party")
    assertEq(leader.state.convertCalled, 0, "Real 5-man party invite does NOT call ConvertToRaid")

    -- Seamless Upgrade: 5-man Virtual Party -> 20-man 海加尔峰 Raid (all members stay in Group 1!)
    assertTrue(leader.QR.State:UpgradePartyToRaid("海加尔峰", 20, "20:00"), "Upgraded party to 20-man raid")
    leader.advanceTime(0.5)
    routeBetween({ leader, b, c })
    assertEq(leader.QR.State.raid.size, 20, "Leader upgraded to 20-man")
    assertEq(b.QR.State.raid.size, 20, "Teammate B auto-upgraded to 20-man via SNAP")
    assertEq(b.QR.State.raid.title, "海加尔峰", "Teammate B sees upgraded raid title")
    assertEq(b.QR.State:GetMemberCount(), 3, "All 3 original members preserved in Group 1!")
    assertTrue(not b.QR.State:IsPartyMode(), "B smoothly transitioned out of party mode into raid mode")
    assertTrue(b.QR.UI.RaidHUD.frame._grid:IsShown(), "Unified RaidHUD automatically switched to multi-column raid grid!")

    -- Unified /q chat STILL works seamlessly after upgrading to 20-man raid!
    c.slashCommands["QUICKRAIDCHAT"]("开团啦大家合剂带齐！")
    routeBetween({ leader, b, c })
    local sawRaidChat = false
    for _, entry in ipairs(b.QR.State.chatLog) do
        if entry.text:find("合剂带齐", 1, true) then sawRaidChat = true end
    end
    assertTrue(sawRaidChat, "Unified /q chat works seamlessly inside 20-man virtual raid too!")

    -- WoW 12.x Secret Value HP resilience check (zero Lua error!)
    c.state.inCombat = true
    c.state.secretHP = true
    local _, _, hpPct = c.QR.Compat.GetPlayerTelemetry()
    assertEq(hpPct, -1, "Secret HP gracefully returns -1 without throwing Lua error")
end)

runTest("19. 关注 (Follows) 跨小号在线感知 + QRF1名片 + 1键拉进虚拟队 + 可选自动入队 + Demo5 大地图点位", function()
    local aDB, bDB = {}, {}
    local a = createMockWoW("陌上猛虎", "无尽之海", "ROGUE", aDB)
    local b = createMockWoW("熊坦阿木", "无尽之海", "DRUID", bDB)
    a.QR.Identity:SetAlias("猛虎")
    b.QR.Identity:SetAlias("阿木")

    -- A follows B -> B sees inbound follower -> B follows back via QRF1 card -> Mutual!
    assertTrue(a.QR.Follows:FollowPlayer("熊坦阿木", "阿木", "DRUID"), "A followed B")
    routeBetween({ a, b })
    assertTrue(b.QR.Follows.inboundFollowers["陌上猛虎-无尽之海"] ~= nil, "B notified of inbound follower A")

    local cardA = a.QR.Follows:ExportMyCard()
    assertTrue(cardA:sub(1, 5) == "QRF1:", "Exported QRF1 follow contact card")
    assertTrue(b.QR.Follows:FollowByCard(cardA), "B followed A back via QRF1 card")
    routeBetween({ a, b })
    assertTrue(a.QR.Follows:IsMutualFollow("熊坦阿木-无尽之海"), "A <-> B is now mutual!")
    assertTrue(b.QR.Follows:IsMutualFollow("陌上猛虎-无尽之海"), "B <-> A is now mutual!")

    -- B logs onto an ALT (采药小德) under same account -> 1.5s login probe lights up B in A's Follows list!
    local bAlt = createMockWoW("采药小德", "无尽之海", "DRUID", bDB)
    bAlt.state.level = 36
    bAlt.advanceTime(2.0)
    routeBetween({ a, bAlt })
    local _, recInA = a.QR.Follows:FindByChar("熊坦阿木-无尽之海")
    assertTrue(recInA ~= nil and recInA.online == true, "A sees B light up online in Follows list")
    assertEq(recInA.activeChar, "采药小德-无尽之海", "A sees B's currently logged-in alt!")
    assertEq(recInA.level, 36, "A sees B's alt level!")

    -- Default behavior (autoJoinMutualFollow == false): A clicks [拉进虚拟队] -> B's alt gets Invite dialog (NOT forced!)
    assertEq(bAlt.QR.State.db.settings.autoJoinMutualFollow, false, "autoJoinMutualFollow defaults to false (non-intrusive)")
    assertTrue(a.QR.Follows:InviteFollowedToVirtualGroup(recInA.key), "A invited followed B into virtual party")
    routeBetween({ a, bAlt })
    assertTrue(a.QR.State:IsPartyMode(), "Inviting from Follows auto-created 5-man virtual party")
    assertTrue(bAlt.QR.UI.Dialogs.inviteDialog:IsShown(), "With default off, mutual follow sees polite invite popup")
    bAlt.QR.State:RespondToIncomingInvite(false, false)
    routeBetween({ a, bAlt })

    -- When user enables autoJoinMutualFollow = true -> inviting mutual follow joins smoothly!
    bAlt.QR.State.db.settings.autoJoinMutualFollow = true
    assertTrue(a.QR.Follows:InviteFollowedToVirtualGroup(recInA.key), "A re-invited mutual follow")
    routeBetween({ a, bAlt })
    assertTrue(bAlt.QR.State.raid ~= nil and bAlt.QR.State:IsPartyMode(), "With toggle ON, mutual follow auto-joined 5-man party!")

    -- Mutual follow optional real party invite auto-accept
    bAlt.QR.State.db.settings.autoAcceptFromMutualFollow = true
    bAlt.QR.State:LeaveRaid()
    bAlt.fireEvent("PARTY_INVITE_REQUEST", "陌上猛虎-无尽之海")
    assertEq(bAlt.state.acceptCalled, 1, "Mutual follow real party invite auto-accepted when toggle enabled")

    -- /qr demo 5 World Map pins + single-window HUD <-> Manager mutex!
    local demoC = createMockWoW("演示队长", "无尽之海", "WARRIOR")
    demoC.state.playerMapID, demoC.state.viewedMapID = 1423, 1423
    demoC.slashCommands["QUICKRAID"]("demo 5")
    assertTrue(demoC.QR.State:IsPartyMode(), "Demo 5 loaded as 5-man party")
    assertTrue(demoC.QR.UI.RaidHUD.frame:IsShown(), "Party HUD visible")
    demoC.env.WorldMapFrame:Show()
    assertEq(#demoC.QR.UI.WorldMapPins.visiblePins, 4, "Demo 5 displays 4 teammate pins (incl. dead SOS pin!) on World Map")
    demoC.QR.UI.Manager:Show()
    assertTrue(not demoC.QR.UI.RaidHUD.frame:IsShown(), "Opening Manager auto-hides Party HUD")
    assertTrue(demoC.QR.UI.Manager.frame._partyView:IsShown(), "Manager opens directly into 5-man Party View")
    demoC.QR.UI.Manager.frame:Hide()
    assertTrue(demoC.QR.UI.RaidHUD.frame:IsShown(), "Closing Manager restores Party HUD")
end)

runTest("20. 版本自动识别与权威数据表隔离：无限服 (16001) vs 泰坦时光服 (38002 P1-P5 & P6-P11折叠)", function()
    -- WoW Forever (Interface 16001)
    local fv = createMockWoW("无限猛虎", "无尽之海", "ROGUE", nil, 16001)
    assertEq(fv.QR.Compat.GetClientFlavor(), "forever", "16001 detected as forever")
    assertEq(fv.QR.Compat.GetClientLabel(), "无限服", "Forever label")
    assertEq(#fv.QR.Compat.GetClientSizes(), 3, "Forever has 3 sizes (10/20/40)")
    assertTrue(fv.QR.UI.Manager.frame._sizeSwitchBtns[25] == nil, "Forever UI has NO 25-man button")
    assertTrue(not fv.QR.UI.Manager.frame._btnUpcomingPresets:IsShown(), "Forever has no upcoming toggle")
    local fvPresets = fv.QR.Compat.GetRaidPresets(false)
    assertEq(#fvPresets, 5, "Forever has exact 5 official raids/world boss (深穴/海加尔峰/奥妮克希亚/黑石塔上层/世界首领)")
    assertEq(fv.QR.UI.Manager.selectedRaidName, "海加尔峰", "Forever default raid is 海加尔峰")
    assertEq(fv.QR.UI.Manager.createSize, 20, "Forever default raid size is 20")
    fv.QR.State:LoadDemoRaid()
    assertEq(fv.QR.State.raid.size, 20, "Forever default demo is 20-man")
    assertTrue(fv.QR.State.raid.title:find("海加尔峰", 1, true) ~= nil, "Forever demo uses 海加尔峰")
    for _, m in pairs(fv.QR.State.raid.members) do
        assertTrue(m.classFile ~= "DEATHKNIGHT", "Forever demo contains ZERO Death Knights")
    end

    -- WoW Titan Reforged (Interface 38002)
    local tt = createMockWoW("时光猛虎", "泰坦之握", "DEATHKNIGHT", nil, 38002)
    assertEq(tt.QR.Compat.GetClientFlavor(), "titan", "38002 detected as titan")
    assertEq(tt.QR.Compat.GetClientLabel(), "时光服", "Titan label")
    assertEq(#tt.QR.Compat.GetClientSizes(), 2, "Titan has 2 sizes (25/40)")
    assertTrue(tt.QR.UI.Manager.frame._sizeSwitchBtns[20] == nil, "Titan UI has NO 20-man button")
    assertTrue(tt.QR.UI.Manager.frame._sizeSwitchBtns[25] ~= nil, "Titan UI has 25-man button")
    assertTrue(tt.QR.UI.Manager.frame._btnUpcomingPresets:IsShown(), "Titan shows P6-P11 upcoming toggle")
    local ttReleased = tt.QR.Compat.GetRaidPresets(false)
    assertEq(#ttReleased, 12, "Titan default view shows exact 11 P1-P5 raids + World Boss")
    assertEq(tt.QR.UI.Manager.selectedRaidName, "太阳之井高地", "Titan default raid is P5 太阳之井高地")
    assertEq(tt.QR.UI.Manager.createSize, 25, "Titan default raid size is 25")

    -- Click upcoming toggle -> reveals P6-P11 (13 raids) starting with 奥杜尔!
    tt.QR.UI.Manager.frame._btnUpcomingPresets:Click()
    assertEq(tt.QR.UI.Manager.showUpcomingPresets, true, "Switched to upcoming P6-P11")
    assertEq(tt.QR.UI.Manager.selectedRaidName, "奥杜尔", "First upcoming P6 raid is 奥杜尔")
    assertEq(tt.QR.UI.Manager.createSize, 25, "Upcoming 奥杜尔 is 25-man")

    tt.QR.State:LoadDemoRaid()
    assertEq(tt.QR.State.raid.size, 25, "Titan default demo is 25-man")
    assertTrue(tt.QR.State.raid.title:find("太阳之井", 1, true) ~= nil, "Titan demo uses P5 太阳之井高地")
end)

print(string.format("\n测试完成：%d 通过，%d 失败", passed, failed))
if failed > 0 then os.exit(1) end
