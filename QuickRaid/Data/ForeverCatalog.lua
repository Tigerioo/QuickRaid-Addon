local _, QR = ...

-- Authoritative WoW Forever (_forever_ / Interface 16001) Raid & World Boss Catalog
-- Source: Official WoW Forever launch schedule + DungeonsForever live addon data.
-- To add future Forever raids, simply append one entry below.
QR.Catalogs = QR.Catalogs or {}

QR.Catalogs.forever = {
    flavor = "forever",
    label = "无限服",
    sizes = { 10, 20, 40 },
    defaultSize = 20,
    demoSize = 20,
    defaultDemoTitle = "海加尔峰",
    maxGroupsLabel = "1-8 队",
    defaultIndex = 2, -- 海加尔峰 (20人)
    raids = {
        { id = "the_deeps",             name = "深穴",             short = "深穴",       size = 10, category = "raid", released = true, tag = "10人" },
        { id = "mount_hyjal_peak",      name = "海加尔峰",         short = "海加尔峰",   size = 20, category = "raid", released = true, tag = "20人" },
        { id = "onyxia_lair",           name = "奥妮克希亚的巢穴", short = "奥妮克希亚", size = 40, category = "raid", released = true, tag = "40人" },
        { id = "upper_blackrock_spire", name = "黑石塔上层",       short = "黑石塔上层", size = 10, category = "raid", released = true, tag = "10人" },
        { id = "world_boss_forever",    name = "世界首领",         short = "世界首领",   size = 40, category = "boss", released = true, tag = "40人" },
    },
    upcoming = {},
}
