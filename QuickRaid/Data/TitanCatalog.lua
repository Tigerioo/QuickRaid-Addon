local _, QR = ...

-- Authoritative WoW Titan Reforged (_classic_titan_ / Interface 38002) Raid & World Boss Catalog
-- Source: Live MeetingHorn v4.2.5 + BiaoGe (BG.IsTitan) + Official 11-Phase Reforged Roadmap.
-- All Titan Reforged raids are 80-level 25-man; World Bosses are 40-man.
-- When a new phase opens (e.g. P6 Ulduar), move its entry from `upcoming` to the top of `raids`.
QR.Catalogs = QR.Catalogs or {}

QR.Catalogs.titan = {
    flavor = "titan",
    label = "时光服",
    sizes = { 25, 40 },
    defaultSize = 25,
    demoSize = 25,
    defaultDemoTitle = "太阳之井高地",
    maxGroupsLabel = "1-5 队",
    defaultIndex = 1, -- P5 太阳之井高地 (25人)
    -- Currently released phases (P5 -> P1 newest first) + World Boss
    raids = {
        { id = "sunwell_plateau",       name = "太阳之井高地",   short = "太阳井",     size = 25, phase = "P5", category = "raid", released = true, tag = "P5·25" },
        { id = "zul_aman",              name = "祖阿曼",         short = "祖阿曼",     size = 25, phase = "P5", category = "raid", released = true, tag = "P5·25" },
        { id = "trial_of_the_crusader", name = "十字军的试炼",   short = "十字军试炼", size = 25, phase = "P4", category = "raid", released = true, tag = "P4·25" },
        { id = "zul_gurub",             name = "祖尔格拉布",     short = "祖尔格拉布", size = 25, phase = "P4", category = "raid", released = true, tag = "P4·25" },
        { id = "vault_of_archavon",     name = "阿尔卡冯的宝库", short = "阿尔卡冯",   size = 25, phase = "P4", category = "raid", released = true, tag = "P4·25" },
        { id = "naxxramas",             name = "纳克萨玛斯",     short = "纳克萨玛斯", size = 25, phase = "P3", category = "raid", released = true, tag = "P3·25" },
        { id = "obsidian_sanctum",      name = "黑曜石圣殿",     short = "黑曜石圣殿", size = 25, phase = "P3", category = "raid", released = true, tag = "P3·25" },
        { id = "eye_of_eternity",       name = "永恒之眼",       short = "永恒之眼",   size = 25, phase = "P3", category = "raid", released = true, tag = "P3·25" },
        { id = "serpentshrine_cavern",  name = "毒蛇神殿",       short = "毒蛇神殿",   size = 25, phase = "P2", category = "raid", released = true, tag = "P2·25" },
        { id = "the_eye",               name = "风暴要塞",       short = "风暴要塞",   size = 25, phase = "P2", category = "raid", released = true, tag = "P2·25" },
        { id = "molten_core",           name = "熔火之心",       short = "熔火之心",   size = 25, phase = "P1", category = "raid", released = true, tag = "P1·25" },
        { id = "world_boss_titan",      name = "世界首领",       short = "世界首领",   size = 40, phase = "世界", category = "boss", released = true, tag = "40人" },
    },
    -- Upcoming phases (P6-P11), folded behind "后续阶段 P6-P11" toggle
    upcoming = {
        { id = "ulduar",           name = "奥杜尔",           short = "奥杜尔",     size = 25, phase = "P6",  category = "raid", released = false, tag = "P6·25" },
        { id = "karazhan",         name = "卡拉赞",           short = "卡拉赞",     size = 25, phase = "P7",  category = "raid", released = false, tag = "P7·25" },
        { id = "gruul_lair",       name = "格鲁尔的巢穴",     short = "格鲁尔",     size = 25, phase = "P7",  category = "raid", released = false, tag = "P7·25" },
        { id = "magtheridon_lair", name = "玛瑟里顿的巢穴",   short = "玛瑟里顿",   size = 25, phase = "P7",  category = "raid", released = false, tag = "P7·25" },
        { id = "blackwing_lair",   name = "黑翼之巢",         short = "黑翼之巢",   size = 25, phase = "P8",  category = "raid", released = false, tag = "P8·25" },
        { id = "ruins_of_aq",      name = "安其拉废墟",       short = "安其拉废墟", size = 25, phase = "P8",  category = "raid", released = false, tag = "P8·25" },
        { id = "onyxia_lair",      name = "奥妮克希亚的巢穴", short = "奥妮克希亚", size = 25, phase = "P8",  category = "raid", released = false, tag = "P8·25" },
        { id = "temple_of_aq",     name = "安其拉神殿",       short = "安其拉神殿", size = 25, phase = "P9",  category = "raid", released = false, tag = "P9·25" },
        { id = "nightmare_dragons",name = "梦魇之龙",         short = "梦魇之龙",   size = 25, phase = "P9",  category = "raid", released = false, tag = "P9·25" },
        { id = "icecrown_citadel", name = "冰冠堡垒",         short = "冰冠堡垒",   size = 25, phase = "P10", category = "raid", released = false, tag = "P10·25" },
        { id = "ruby_sanctum",     name = "红玉圣殿",         short = "红玉圣殿",   size = 25, phase = "P10", category = "raid", released = false, tag = "P10·25" },
        { id = "black_temple",     name = "黑暗神殿",         short = "黑暗神殿",   size = 25, phase = "P11", category = "raid", released = false, tag = "P11·25" },
        { id = "hyjal_summit",     name = "海加尔山之战",     short = "海加尔山",   size = 25, phase = "P11", category = "raid", released = false, tag = "P11·25" },
    },
}
