-- 数据层汉化：内置数据库里的 NPC 名 / 区域名 / 配方名 / 任务名换成客户端中文
-- 只在语言为 zhCN 时生效；切换成别的语言后保持原样。
local _, ns = ...

local locale = ns.locale or (GetLocale and GetLocale())
if locale ~= "zhCN" then return end

-- 只认带汉字的返回值：英文客户端的同名条目不能覆盖插件自带的名字。
local function HasCJK(text)
	return type(text) == "string" and text:find("[\228-\233][\128-\191][\128-\191]") ~= nil
end

local function CreatureName(id)
	local api = C_CreatureInfo and C_CreatureInfo.GetCreatureInfo
	if not api then return nil end
	local ok, info = pcall(api, id)
	if not ok or type(info) ~= "table" then return nil end
	if HasCJK(info.name) then return info.name end
	return nil
end

local function SpellName(id)
	local api = C_Spell and C_Spell.GetSpellName
	if not api then return nil end
	local ok, name = pcall(api, id)
	if ok and type(name) == "string" and name ~= "" then return name end
	return nil
end

local zones = ns.zhZone or {}
local zhNpc = ns.NpcNamesZh or {}

-- NPC 名与所在区域；顺手留一份「英文名 -> 中文名」给任务起点用
local nameToZh = {}
if ns.Npcs then
	for id, npc in pairs(ns.Npcs) do
		local enName = npc[1]
		local name = zhNpc[id] or CreatureName(id)
		if name then
			npc[1] = name
			if type(enName) == "string" then nameToZh[enName] = name end
		end
		for i = 3, #npc do
			local loc = npc[i]
			local zone = type(loc) == "table" and loc[1]
			if type(zone) == "string" then loc[1] = zones[zone] or zone end
		end
	end
end

-- 配方名：数据表里是英文抓的，按法术 ID 换成客户端中文
if ns.RecipeNames then
	for id in pairs(ns.RecipeNames) do
		local name = SpellName(id)
		if name then ns.RecipeNames[id] = name end
	end
end

-- 世界 / 容器掉落来源名：内置的是英文（Battered Chest / Message in a Bottle …）。
-- 这些串只用于显示和排序，不当键比较，所以直接换掉。
local containerZh = ns.ContainerNamesZh
if containerZh and ns.OtherDrops then
	for _, rows in pairs(ns.OtherDrops) do
		for _, row in ipairs(rows) do
			local name = row.name
			local zh = type(name) == "string" and containerZh[name]
			if zh then row.name = zh end
		end
	end
end

-- 任务标题与任务起点：内置是英文，先按表换，再用 NPC 中文名覆盖起点名
local zhQuest = ns.QuestNamesZh or {}
if ns.Quests then
	for id, quest in pairs(ns.Quests) do
		local zh = zhQuest[id]
		if zh then quest[1] = zh end
	end
end

if ns.QuestMeta then
	for id, meta in pairs(ns.QuestMeta) do
		if type(meta) == "table" then
			if zhQuest[id] then meta.name = zhQuest[id] end
			if meta.starts then
				for _, start in ipairs(meta.starts) do
					if start.name then
						-- 先在替换前的英文名里找中文，找不到保持原样
						local zh = nameToZh[start.name]
						if zh then start.name = zh end
					end
					local loc = start.location
					if type(loc) == "table" and type(loc.zone) == "string" then
						loc.zone = zones[loc.zone] or loc.zone
					end
				end
			end
		end
	end
end

-- 内置数据修正（只动明显错标的，不改生成文件）：
-- 有些「图纸」本身是工程学制造出来的（地精/侏儒工程学专精的配方），
-- 例如 plans 10713 = Plans: Inlaid Mithril Cylinder 由工程学 12895 产出，
-- 而 11454 是「使用这张图纸」的锻造配方。上游爬虫把「制造图纸」那条配方的
-- 训练师错挂到了「使用图纸」的配方上，于是来源里冒出工程学训练师。
-- 这两条配方的专业（锻造 164 / 炼金 171）本身是对的，只清掉错挂的训练师，
-- 并标注图纸的真实来路：图纸可交易，拍卖行能买，也能请工程师代做。
ns.PlanMadeNotes = {
	[11454] = "这张图纸是侏儒工程学制造出来的产物，本身可交易：可在拍卖行购买，或请会工程学的玩家代做。",
	[11456] = "这张图纸是地精工程学制造出来的产物，本身可交易：可在拍卖行购买，或请会工程学的玩家代做。",
}
if ns.Trainers then
	for spell in pairs(ns.PlanMadeNotes) do ns.Trainers[spell] = nil end
end

-- 采集助手（上游 2.11.0）：区域 / 节点 / 材料名换成中文。
-- 有 mapID 的区域本来就取 C_Map 的中文名，这里兜的是没有 mapID 的那一批；
-- 草药与矿脉节点没有客户端 API 可查，材料在首次读取前也拿不到名字，只能走对照表。
local gatherData = ns.GatheringData
local gatherZh = ns.GatheringNamesZh
if gatherData and gatherZh then
	if gatherData.zones then
		for _, zone in pairs(gatherData.zones) do
			local zh = type(zone[1]) == "string" and zones[zone[1]]
			if zh then zone[1] = zh end
		end
	end
	if gatherData.nodes and gatherZh.nodes then
		for _, node in pairs(gatherData.nodes) do
			local zh = type(node[1]) == "string" and gatherZh.nodes[node[1]]
			if zh then node[1] = zh end
		end
	end
	if gatherData.materials and gatherZh.materials then
		for _, list in pairs(gatherData.materials) do
			for _, mat in pairs(list) do
				local zh = type(mat[1]) == "string" and gatherZh.materials[mat[1]]
				if zh then mat[1] = zh end
			end
		end
	end
end

-- 上游 2.11.0 新增的三条任务：对照表来自 cmangos 数据，还没有这几条，先按原意补上。
-- （NpcNamesZh / QuestNamesZh 由 _tools/fr_build_npcnames.py 生成，手改会被覆盖，所以写在这里。）
local extraQuests = {
	[4083] = "幽灵圣杯",
	[86927] = "私运火酒",
	[95769] = "穿针引线",
}
for id, name in pairs(extraQuests) do
	if ns.Quests and ns.Quests[id] then ns.Quests[id][1] = name end
	if ns.QuestMeta and ns.QuestMeta[id] then ns.QuestMeta[id].name = name end
end

-- 采集页剥皮来源的示例生物名（GatheringData.skinningCreatureNames）也是英文抓的，
-- 这张表没有客户端展示路径，按 id 问 C_CreatureInfo 换成中文，查不到就保留英文。
if gatherData and gatherData.skinningCreatureNames then
	for id in pairs(gatherData.skinningCreatureNames) do
		local zhName = CreatureName(id)
		if zhName then gatherData.skinningCreatureNames[id] = zhName end
	end
end

-- 上游 2.13.0 新增的声望要求：阵营名优先用客户端 C_Reputation 的中文名（中文客户端一定能取到），
-- 取不到时再退回下面这张对照表（名称取自 1.60.1 中文客户端）。
local factionZh = {
	[59] = "瑟银兄弟会",
	[92] = "吉尔吉斯半人马",
	[93] = "玛格拉姆半人马",
	[270] = "赞达拉部族",
	[529] = "银色黎明",
	[576] = "木喉要塞",
	[609] = "塞纳里奥议会",
	[749] = "海达希亚水元素",
	[2586] = "艾泽拉斯贸易局",
	[2587] = "杜隆塔尔补给后勤部",
	[2740] = "肯瑞托",
	[2747] = "树皮地洞",
	[2758] = "夜爪德鲁伊",
	[2765] = "海加尔守护者",
	[2787] = "大地之环",
}
if ns.ReputationFactionNames then
	for id in pairs(ns.ReputationFactionNames) do
		local apiName
		if C_Reputation and type(C_Reputation.GetFactionDataByID) == "function" then
			local ok, info = pcall(C_Reputation.GetFactionDataByID, id)
			if ok and type(info) == "table" and HasCJK(info.name) then apiName = info.name end
		end
		local zh = apiName or factionZh[id]
		if zh then ns.ReputationFactionNames[id] = zh end
	end
end
