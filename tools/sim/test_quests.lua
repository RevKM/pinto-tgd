-- Quest packs, rolling, completion and rerolls.
local H = require("harness")
local wow = require("wow")

local world = wow.world({ seed = 17 })
local client = world:client(wow.full("Kiri"))
client.online = true
local env = client:makeEnv()
env.PintoTGD_DB = {}
local files = {}
for _, f in ipairs(H.tocFiles()) do
  if f ~= "Main.lua" then files[#files + 1] = f end
end
local ns = H.load(files, {}, env)
local Store, Pieces, Time, Util, Quests, Pack, Blocks, Roster, Log =
  ns.Store, ns.Pieces, ns.Time, ns.Util, ns.Quests, ns.Pack, ns.Blocks, ns.Roster, ns.Log
ns.People.Init()
ns.Formula.Init()
Pack.Init()

local GO = Time.dayOfDate(ns.Build.goLive)
local full = wow.full
ns.me = full("Kiri")
-- the test tools are tested whatever this build has: a beta build has none
ns.Build.testTools = true

local NAMES = { "Kiri", "Thorn", "Bram", "Ash", "Wren", "Moss", "Fern", "Rook", "Nox", "Pip" }
local function setup(today)
  world.time = Time.dayStart(today) + 7200
  Store.pieces = {}
  Roster.members = {}
  for i, n in ipairs(NAMES) do
    Roster.members[full(n)] = { name = full(n), rankIndex = i == 1 and 0 or 2, level = 30 + i, online = true, note = "" }
  end
  Roster.loaded = true
  ns.Events.Fire("PINTO_ROSTER")
  Store.NoteJoins((function()
    local list = {}
    for _, n in ipairs(NAMES) do list[#list + 1] = { name = full(n), day = GO, how = Pieces.JOIN.founding } end
    return list
  end)(), today)
  env.PintoTGD_DB.chars = { [full("Kiri")] = { level = 35, slots = {}, prof = { { id = 9, skill = 120 } },
    cook = 50, aid = 0, fish = 0, guild = Store.slotKey() } }
  env.PintoTGD_DB.log = {}
  env.PintoTGD_DB.eaten = {}
  ns.Release.LoadEmbedded()
  ns.Events.Fire("PINTO_DATA_CHANGED", nil, "test")
end
env.UnitLevel = function() return 35 end

H.test("the embedded quest pack decodes and this version supports every template", function()
  setup(GO + 2)
  local pack = Pack.Get(Pack.Newest())
  H.ok(pack, "no pack")
  H.eq(#pack.ids, 41)
  for _, id in ipairs(pack.ids) do
    H.ok(pack.templates[id].supported, "template " .. id .. " uses an unknown block")
  end
  H.ok(pack.finalBosses["Edwin VanCleef"])
  H.ok(pack.finalBosses[2755], "Archmage Arugal, by encounter id")
  H.ok(Blocks.IsFinalBoss(2755, "Erzmagier Arugal"), "by id, whatever the client's language calls him")
  H.ok(Blocks.IsFinalBoss(2747, "Edwin VanCleef"), "by English name where the id isn't known")
  H.eq(Blocks.IsFinalBoss(2753, "Fenrus the Devourer"), false)
end)

H.test("during calibration every quest comes from the calibration set", function()
  setup(GO + 2)
  Quests.Ensure()
  local wp = Quests.Piece()
  local set = wp and wp.sets[Util.nameId(ns.me)]
  H.ok(set, "no quest set was rolled")
  H.eq(#set.quests, 5)
  local pack = Pack.Get(set.pack)
  local seen = {}
  for _, q in ipairs(set.quests) do
    H.eq(pack.templates[q.t].set, "calibration")
    H.ok(not seen[q.t], "the same template twice")
    seen[q.t] = true
  end
end)

H.test("after calibration: 3 from set 1, 1 from set 2, and a set 1 spare", function()
  local today = GO + 14
  setup(today)
  for d = GO, today do
    Store.SetHistory(d, { H = 5000, W = 3000, Q = 0, G = 0, P = 0, T = 0, K = 0, N = 8, fv = 1, data = 5 })
  end
  Quests.Ensure()
  local wp = Quests.Piece()
  local set = wp.sets[Util.nameId(ns.me)]
  local pack = Pack.Get(set.pack)
  local sets = {}
  for i, q in ipairs(set.quests) do sets[i] = pack.templates[q.t].set end
  H.eq(sets[1], 1); H.eq(sets[2], 1); H.eq(sets[3], 1); H.eq(sets[4], 2); H.eq(sets[5], 1)
  -- nobody is named twice, and never this player
  local named = {}
  for _, q in ipairs(set.quests) do
    for _, id in ipairs(q.named) do
      H.ok(id ~= Util.nameId(ns.me), "named themselves")
      H.ok(not named[id], "named the same guildie twice")
      named[id] = true
    end
  end
  -- text has names filled in
  for _, mine in ipairs(Quests.Mine()) do
    H.ok(not mine.text:find("{", 1, true), mine.text)
  end
end)

H.test("a dungeon run with 2 guildies completes the quest, once", function()
  local today = GO + 2
  setup(today)
  -- a set with "Run a dungeon with at least 2 guildies." (id 8) in slot 1
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 8, worth = 2, named = {} }, { t = 1, worth = 1, named = {} }, { t = 7, worth = 2, named = {} },
      { t = 11, worth = 3, named = {} }, { t = 10, worth = 3, named = {} } } })
  local s = Log.Session(Pieces.ACT.dungeon, 36)
  s.members = { [full("Thorn")] = true, [full("Bram")] = true }
  s.final = true
  s.finalMembers = { [full("Thorn")] = true, [full("Bram")] = true }
  s.bosses = 6
  Quests.Check()
  local wp = Quests.Piece()
  local rec = wp.done[Pieces.doneKey(Util.nameId(ns.me), 1)]
  H.ok(rec, "the dungeon quest didn't complete")
  H.eq(#rec.members, 2)
  H.eq(rec.inst, 36)
  H.eq(wp.done[Pieces.doneKey(Util.nameId(ns.me), 2)], nil, "the turn-in quest completed without turn-ins")
  -- feeding counts it; the eating queue has it
  local uneaten = Quests.Uneaten()
  H.eq(#uneaten, 1)
  H.eq(uneaten[1].worth, 2)
  Quests.MarkEaten(uneaten[1])
  H.eq(#Quests.Uneaten(), 0)
end)

H.test("a dungeon without the final boss and with one guildie doesn't count", function()
  local today = GO + 2
  setup(today)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 8, worth = 2, named = {} }, { t = 1, worth = 1, named = {} }, { t = 7, worth = 2, named = {} },
      { t = 11, worth = 3, named = {} }, { t = 10, worth = 3, named = {} } } })
  local s = Log.Session(Pieces.ACT.dungeon, 36)
  s.members = { [full("Thorn")] = true }
  s.bosses = 1
  Quests.Check()
  H.eq(Quests.Piece().done[Pieces.doneKey(Util.nameId(ns.me), 1)], nil)
  H.eq(Quests.progress[1][1].have, 0)
end)

-- Quill joined the guild 3 days ago; everyone else founded it.
local function addNewMember(today)
  Roster.members[full("Quill")] = { name = full("Quill"), rankIndex = 4, level = 20, online = true, note = "" }
  Store.NoteJoins({ { name = full("Quill"), day = today - 3, how = Pieces.JOIN.message } }, today)
  ns.Events.Fire("PINTO_DATA_CHANGED", nil, "test")
end

H.test("a new guild member in the group earns an unnamed quest one surprise haunch", function()
  local today = GO + 9
  setup(today)
  addNewMember(today)
  local week = Time.week(today)
  local me = Util.nameId(ns.me)
  local thorn, quill, bram = Util.nameId(full("Thorn")), Util.nameId(full("Quill")), Util.nameId(full("Bram"))
  -- 1: party up for quests (names nobody), 2: a quest with Thorn (named), 3: a quest with
  -- a new member (asks for one already), 4: fish with a guildie (names nobody)
  Store.SetQuestSet(week, ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 1, worth = 1, named = {} }, { t = 5, worth = 2, named = { thorn } }, { t = 9, worth = 2, named = {} },
      { t = 3, worth = 1, named = {} }, { t = 10, worth = 3, named = {} } } })
  local now = Time.now()
  for slot, members in ipairs({ { bram, quill }, { thorn, quill }, { quill }, { bram } }) do
    Store.AddCompletion(week, { char = me, slot = slot, time = now, members = members, inst = 0, bosses = 0 }, 1)
  end
  local wp = Quests.Piece(week)
  local function rec(slot) return wp.done[Pieces.doneKey(me, slot)] end
  H.eq(Quests.BonusOf(wp, rec(1)), 1, "a quest that names nobody, with a new member along")
  H.eq(Quests.BonusOf(wp, rec(2)), 0, "a quest that names a guildie already gets its extra haunch")
  H.eq(Quests.BonusOf(wp, rec(3)), 0, "a quest that asks for a new member already counts them")
  H.eq(Quests.BonusOf(wp, rec(4)), 0, "nobody new in the group")
  H.eq(Quests.EarnedOf(wp, rec(1)), 2)
  H.eq(Quests.GuildHaunches(), 2 + 2 + 2 + 1)
  local bonus = {}
  for _, e in ipairs(Quests.Uneaten()) do bonus[e.slot] = e.bonus end
  H.eq(bonus[1], 1)
  H.eq(bonus[2], 0)
  -- a member stops being new after 30 days
  H.eq(Quests.BonusOf(wp, { char = me, slot = 1, time = Time.dayStart(today + 30), members = { quill } }), 0)
end)

H.test("turn-ins: a group quest needs the game's mark, and the reworked one 2 guildies", function()
  local G = ns.Blocks.goals
  local one = { [full("Thorn")] = true }
  local two = { [full("Thorn")] = true, [full("Bram")] = true }
  local ctx = { log = { turnins = { { quest = 1, group = true, guildies = one }, { quest = 2, group = false, guildies = two } } } }
  H.eq((G.turnins(ctx, { count = 1, group = true })), true)
  H.eq((G.turnins(ctx, { count = 1, group = true, guildies = 2 })), false)
  ctx.log.turnins[3] = { quest = 3, group = true, guildies = two }
  local done, _, _, ev = G.turnins(ctx, { count = 1, group = true, guildies = 2 })
  H.ok(done)
  H.ok(ev and ev.members[full("Bram")], "the guildies who took part are the evidence")
end)

H.test("a build's wake-up day moves the end of the calibration", function()
  local saved = ns.Build.wakeUp
  ns.Build.wakeUp = nil
  setup(GO + 8)
  H.eq(ns.Health.WakeDay(), GO + 7)
  local _, _, before = ns.Health.Shape(GO + 8)
  H.eq(before, "long", "7 days after go-live, with too few players")
  ns.Build.wakeUp = Time.dateOfDay(GO + 10)
  H.eq(ns.Health.WakeDay(), GO + 10)
  H.eq(ns.Health.CalibrationWeekEnd(), Time.dayStart(GO + 10))
  local _, _, state = ns.Health.Shape(GO + 8)
  H.eq(state, "calibration", "still the calibration week until the wake-up day")
  ns.Build.wakeUp = saved
end)

H.test("crafting quests: 3 crafted gifts, then a group with each", function()
  local today = GO + 2
  setup(today)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 211, worth = 3, named = {} }, { t = 1, worth = 1, named = {} }, { t = 7, worth = 2, named = {} },
      { t = 11, worth = 3, named = {} }, { t = 10, worth = 3, named = {} } } })
  for _, n in ipairs({ "Thorn", "Bram", "Ash" }) do
    Log.AddTrade("out", full(n), Pieces.TRADE.crafted, 2580, 1, {})
  end
  Quests.Check()
  H.eq(Quests.Piece().done[Pieces.doneKey(Util.nameId(ns.me), 1)], nil, "done before grouping")
  H.eq(Quests.progress[1][1].have, 3)
  for _, n in ipairs({ "Thorn", "Bram", "Ash" }) do
    local s = Log.Session(Pieces.ACT.quest, 0)
    s.members = { [full(n)] = true }
    Log.CloseSession()
  end
  Quests.Check()
  H.ok(Quests.Piece().done[Pieces.doneKey(Util.nameId(ns.me), 1)], "not done after grouping with all 3")
end)

-- The set of template ids a roll gave.
local function rolled(week)
  local set = Quests.Roll(week)
  local ids = {}
  for _, q in ipairs(set and set.quests or {}) do ids[q.t] = true end
  return ids
end

local function afterCalibration()
  local today = GO + 14
  setup(today)
  for d = GO, today do
    Store.SetHistory(d, { H = 5000, W = 3000, Q = 0, G = 0, P = 0, T = 0, K = 0, N = 8, fv = 1, data = 5 })
  end
  return Time.week(today)
end

local function rollsOf(week, id, times)
  local n = 0
  for _ = 1, times do
    if rolled(week)[id] then n = n + 1 end
  end
  return n
end

H.test("new quests: who can get them", function()
  local week = afterCalibration()
  local ctx = Quests.Context(ns.me, week)
  local function need(...) return Blocks.CheckNeed(ctx, { ... }) end
  -- the dance and cheering quests read English emote texts: English clients only
  env.GetLocale = function() return "deDE" end
  H.eq(need("locale", "en"), false)
  H.eq(rollsOf(week, 114, 40), 0, "never on a German client")
  H.eq(rollsOf(week, 115, 40), 0, "never on a German client")
  env.GetLocale = function() return "enUS" end
  H.eq(need("locale", "en"), true)
  H.ok(rollsOf(week, 114, 40) > 0, "rolled on an English client")
  H.ok(rollsOf(week, 115, 40) > 0, "rolled on an English client")
  -- the camp quest: Cooking for the campfire, and a profession at 20 for a camp feature,
  -- or Cooking at 140 for Cookie's Feast
  local skills = ctx.skills
  for _, case in ipairs({
    { { cook = 1, aid = 0, fish = 0 }, false, "Cooking alone" },
    { { cook = 1, aid = 0, fish = 0, [7] = 20 }, true, "Cooking and Mining at 20" },
    { { cook = 1, aid = 0, fish = 0, [9] = 19 }, false, "Tailoring below 20" },
    { { cook = 0, aid = 0, fish = 0, [9] = 300 }, false, "no Cooking" },
    { { cook = 5, aid = 0, fish = 20 }, true, "Fishing at 20" },
    { { cook = 5, aid = 20, fish = 0 }, true, "First Aid at 20" },
    { { cook = 140, aid = 0, fish = 0 }, true, "Cooking at 140" },
  }) do
    ctx.skills = case[1]
    H.eq(need("camper"), case[2], case[3])
  end
  ctx.skills = skills
  -- the guild bank quest: for crafters who've opened the guild bank
  H.eq(need("bank"), false)
  env.PintoTGD_DB.bankSeen = true
  H.eq(need("bank"), true)
  -- the invite quest: for those who can invite
  env.CanGuildInvite = nil
  H.eq(need("can_invite"), false, "a client without the call: nobody")
  env.CanGuildInvite = function() return false end
  H.eq(need("can_invite"), false)
  env.CanGuildInvite = function() return true end
  H.eq(need("can_invite"), true)
end)

H.test("the invite quest: about one week in four, and never two weeks running", function()
  local week = afterCalibration()
  -- rare: the same answer all week, and true about one week in 4
  local yes = 0
  for w = week, week + 399 do
    local ctx = Quests.Context(ns.me, w)
    local a = Blocks.CheckNeed(ctx, { "rare", 4 })
    H.eq(Blocks.CheckNeed(ctx, { "rare", 4 }), a, "the same answer all week")
    if a then yes = yes + 1 end
  end
  H.ok(yes > 60 and yes < 140, "rare 4 held in " .. yes .. " weeks of 400")
  -- in a week it can come, officers can roll it; not the week after it came
  env.CanGuildInvite = function() return true end
  local rare = Blocks.needs.rare
  Blocks.needs.rare = function() return true end
  H.ok(rollsOf(week, 113, 40) > 0, "officers roll it")
  local ctx = Quests.Context(ns.me, week)
  H.eq(Blocks.CheckNeed(ctx, { "not_last_week", 113 }), true)
  Store.SetQuestSet(week - 1, ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 101, worth = 1, named = {} }, { t = 102, worth = 1, named = {} }, { t = 113, worth = 2, named = {} },
      { t = 201, worth = 2, named = {} }, { t = 104, worth = 2, named = {} } } })
  H.eq(Blocks.CheckNeed(ctx, { "not_last_week", 113 }), false)
  H.eq(rollsOf(week, 113, 40), 0, "not the week after it came")
  Blocks.needs.rare = rare
  env.CanGuildInvite = function() return false end
end)

H.test("new quests: an invite, a dance with 3, a camp and the guild bank finish them", function()
  local today = GO + 2
  setup(today)
  local me = Util.nameId(ns.me)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 113, worth = 2, named = {} }, { t = 114, worth = 2, named = {} }, { t = 213, worth = 2, named = {} },
      { t = 214, worth = 1, named = {} }, { t = 1, worth = 1, named = {} } } })
  local function done(slot) return Quests.Piece().done[Pieces.doneKey(me, slot)] ~= nil end
  Quests.Check()
  for slot = 1, 4 do H.eq(done(slot), false, "slot " .. slot .. " done too soon") end
  Log.AddMoment("invite")
  Log.AddMoment("dance", { [full("Thorn")] = true, [full("Bram")] = true })
  Log.AddMoment("camp", { [full("Thorn")] = true })
  Log.AddMoment("deposit", nil, 1)
  Quests.Check()
  H.eq(done(1), true, "invited someone new")
  H.eq(done(2), false, "a dance with 2 isn't enough")
  H.eq(done(3), true, "a camp for Thorn")
  H.eq(done(4), true, "something put in the guild bank")
  Log.AddMoment("dance", { [full("Thorn")] = true, [full("Bram")] = true, [full("Ash")] = true })
  Quests.Check()
  H.eq(done(2), true, "a dance with 3")
end)

H.test("cheering together with 3 guildies finishes the cheering quest, and dancing doesn't", function()
  local today = GO + 2
  setup(today)
  local me = Util.nameId(ns.me)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 115, worth = 2, named = {} }, { t = 101, worth = 1, named = {} }, { t = 102, worth = 1, named = {} },
      { t = 201, worth = 2, named = {} }, { t = 1, worth = 1, named = {} } } })
  local function done(slot) return Quests.Piece().done[Pieces.doneKey(me, slot)] ~= nil end
  local three = { [full("Thorn")] = true, [full("Bram")] = true, [full("Ash")] = true }
  Log.AddMoment("dance", three)
  Log.AddMoment("jolly", { [full("Thorn")] = true, [full("Bram")] = true })
  Quests.Check()
  H.eq(done(1), false, "a dance, and cheering with 2")
  Log.AddMoment("jolly", three)
  Quests.Check()
  H.eq(done(1), true, "cheering with 3")
end)

H.test("an upgrade is gear for a slot: food an older build tagged as gear isn't one", function()
  local today = GO + 2
  setup(today)
  local ctx = Quests.Context(ns.me, Time.week(today))
  ctx.vars = {}
  Log.AddTrade("out", full("Thorn"), Pieces.TRADE.crafted, 1082, 7,
    { gear = true, food = true, equipLoc = "INVTYPE_NON_EQUIP_IGNORE", ilvl = 15 })
  H.eq((Blocks.goals.give(ctx, { kind = "crafted", upgrade = true })), false, "food is no upgrade")
  Log.AddTrade("out", full("Thorn"), Pieces.TRADE.crafted, 2000, 1, { gear = true, equipLoc = "INVTYPE_FEET", ilvl = 20 })
  H.eq((Blocks.goals.give(ctx, { kind = "crafted", upgrade = true })), true, "boots Thorn isn't known to wear better than")
end)

H.test("the reroll swaps one quest for the spare, once a week", function()
  local today = GO + 2
  setup(today)
  Quests.Ensure()
  local wp = Quests.Piece()
  local set = wp.sets[Util.nameId(ns.me)]
  H.ok(Quests.CanReroll())
  H.ok(Quests.Reroll(3))
  H.eq(Quests.Effective(wp, Util.nameId(ns.me), 3), set.quests[5])
  H.ok(not Quests.CanReroll())
  H.eq(Quests.Reroll(2), false)
end)

H.test("test builds: quests rolled from an older pack follow the newest, and the reroll comes back", function()
  setup(GO + 2)
  local week = Quests.Week()
  local me = Util.nameId(ns.me)
  local newest = Pack.Newest()
  local pack = Pack.Get(newest)
  local old = {}
  for i = 1, 5 do old[i] = { t = pack.ids[i], worth = 9, named = {} } end
  -- this account's quests from the older pack, rerolled once, one of them finished
  Store.SetQuestSet(week, ns.me, { created = 5000, author = ns.Player.AccountId(), pack = newest - 1, quests = old })
  Store.SetReroll(week, ns.me, 2, 6000)
  Store.AddCompletion(week, { char = me, slot = 1, time = 6100, members = {}, inst = 0, bosses = 0 }, 1)
  -- another account's quests stay as they are
  local thorn = Util.nameId(full("Thorn"))
  Store.SetQuestSet(week, full("Thorn"), { created = 5000, author = 77, pack = newest - 1, quests = Util.copy(old) })
  Store.SetReroll(week, full("Thorn"), 4, 6000)
  H.ok(not Quests.CanReroll())
  ns.Build.test = false
  H.eq(Quests.UpgradeToNewestPack(week), false, "release builds never change rolled quests")
  ns.Build.test = true
  H.ok(Quests.UpgradeToNewestPack(week))
  local wp = Quests.Piece(week)
  local set = wp.sets[me]
  H.eq(set.pack, newest)
  H.eq(set.created, 4999, "a second earlier, so the merge keeps it everywhere")
  for i = 1, 5 do
    H.eq(set.quests[i].t, pack.ids[i])
    H.eq(set.quests[i].worth, pack.templates[pack.ids[i]].worth)
  end
  H.ok(Quests.CanReroll(), "the reroll should be back")
  H.eq(Quests.Effective(wp, me, 2), set.quests[2])
  H.ok(wp.done[Pieces.doneKey(me, 1)], "a finished quest stays finished")
  H.eq(wp.sets[thorn].pack, newest - 1)
  H.ok(wp.rerolls[thorn], "another account's reroll stays")
  H.eq(Quests.UpgradeToNewestPack(week), false, "nothing left to upgrade")
  -- the upgraded set wins the merge against the one it replaced
  local id = Pieces.id("w", week)
  local delta = Pieces.new(id)
  delta.sets[me] = { created = 5000, author = ns.Player.AccountId(), pack = newest - 1, quests = Util.copy(old) }
  Store.merge(id, delta, "remote")
  H.eq(Quests.Piece(week).sets[me].pack, newest)
end)

H.test("test tools: the weekly reroll can be given back", function()
  setup(GO + 2)
  Quests.Ensure()
  local wp = Quests.Piece()
  local me = Util.nameId(ns.me)
  local set = wp.sets[me]
  H.eq(Quests.TestGiveRerollBack(), false, "no reroll used yet")
  H.ok(Quests.Reroll(3))
  ns.Build.testTools = false
  H.eq(Quests.TestGiveRerollBack(), false, "beta and release builds never give it back")
  ns.Build.testTools = true
  H.ok(Quests.TestGiveRerollBack())
  H.ok(Quests.CanReroll())
  H.eq(Quests.Effective(wp, me, 3), set.quests[3], "the quest it swapped away is back")
  H.ok(Quests.Reroll(1), "and the reroll can be used again")
end)

-- How many of a set's 4 quests name a guildie, and whether its spare does.
local function namedIn(set)
  local n = 0
  for s = 1, 4 do
    if #set.quests[s].named > 0 then n = n + 1 end
  end
  return n, #set.quests[5].named > 0
end

H.test("1 or 2 of the 4 quests name a guildie, and the spare keeps a reroll at 1 or 2", function()
  for _, today in ipairs({ GO + 2, GO + 14 }) do
    setup(today)
    for d = GO, today do
      if today > GO + 7 then
        Store.SetHistory(d, { H = 5000, W = 3000, Q = 0, G = 0, P = 0, T = 0, K = 0, N = 8, fv = 1, data = 5 })
      end
    end
    local week = Time.week(today)
    local seen = {}
    for _ = 1, 40 do
      local set = Quests.Roll(week)
      H.ok(set, "no set rolled")
      local n, spare = namedIn(set)
      H.ok(n == 1 or n == 2, string.format("%d of the 4 quests name a guildie", n))
      H.eq(spare, n == 1, "the spare names a guildie only when just one of the 4 does")
      seen[n] = true
    end
    H.ok(seen[1] and seen[2], "sometimes 1, sometimes 2")
  end
end)

H.test("test tools: a character's quests for the week can be rolled again", function()
  setup(GO + 2)
  Quests.Ensure()
  local week = Quests.Week()
  local me = Util.nameId(ns.me)
  local old = Quests.Piece(week).sets[me]
  H.ok(Quests.Reroll(2))
  local ok = Quests.TestRefresh()
  H.ok(ok, "the quests should be rolled again")
  local wp = Quests.Piece(week)
  local set = wp.sets[me]
  H.ok(set ~= old and set.created == old.created - 1, "a second earlier, so the merge keeps it everywhere")
  H.ok(Quests.CanReroll(), "the reroll comes back with the new quests")
  local n = namedIn(set)
  H.ok(n == 1 or n == 2)
  -- a finished quest keeps the week's quests as they are
  Store.AddCompletion(week, { char = me, slot = 1, time = Time.now(), members = {}, inst = 0, bosses = 0 }, 1)
  local again, why = Quests.TestRefresh()
  H.eq(again, false)
  H.eq(why, "done")
  ns.Build.testTools = false
  H.eq(Quests.TestRefresh(), false, "beta and release builds never roll again")
  ns.Build.testTools = true
end)

-- From the game's events to finished quests. It starts the tracking, which then keeps
-- running for this client.
H.test("a full run of a dungeon the game gives no maps for finishes the dungeon quests", function()
  local today = GO + 2
  setup(today)
  local me = Util.nameId(ns.me)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 8, worth = 2, named = {} }, { t = 12, worth = 3, named = {} }, { t = 1, worth = 1, named = {} },
      { t = 11, worth = 3, named = {} }, { t = 10, worth = 3, named = {} } } })
  local function done(slot) return Quests.Piece().done[Pieces.doneKey(me, slot)] ~= nil end
  ns.Activity.Init()
  local four = { "Thorn", "Bram", "Ash", "Wren" }
  client.group, client.unitMap = {}, {}
  for i, n in ipairs(four) do
    client.group[i] = full(n)
    client.unitMap["party" .. i] = full(n)
  end
  -- everyone together outside, then into the Deadmines, where there are no maps
  client:fire("GROUP_ROSTER_UPDATE")
  world:run(30)
  client.instance, client.noMaps, client.zone = { kind = "party", id = 36 }, true, "The Deadmines"
  client:fire("ZONE_CHANGED_NEW_AREA")
  world:run(900)
  client:fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
  Quests.Check()
  H.eq(done(1), false, "one boss in 15 minutes isn't a run yet")
  world:run(600)
  client:fire("ENCOUNTER_END", 2747, "Edwin VanCleef", 1, 5, 1)
  Quests.Check()
  H.eq(done(1), true, "a dungeon with at least 2 other guildies")
  H.eq(done(2), true, "a dungeon with a full party of guildies")
  local rec = Quests.Piece().done[Pieces.doneKey(me, 2)]
  H.eq(#rec.members, 4)
  H.eq(rec.inst, 36)
  H.eq(rec.bosses, 2)
  client.group, client.unitMap = {}, {}
  client.instance, client.noMaps, client.zone = { kind = "none", id = 0 }, false, nil
  H.eq(#client.errors, 0)
end)

-- Every quest with a trade in it, played through the game's own events. Up to 0.1.2, 60 of
-- them were rolled and not one finished. The tracking runs since the test above.
H.test("the quests with a trade in them finish, from the game's events", function()
  local today = GO + 16
  local me = Util.nameId(ns.me)
  local OIL = { link = "|Hitem:20745::::::::40:::::::::|h[Minor Mana Oil]|h class:0:8" }
  local POTION = { link = "|Hitem:858::::::::40:::::::::|h[Lesser Healing Potion]|h class:0:1", count = 2 }
  local DISH = { link = "|Hitem:17222::::::::40:::::::::|h[Spider Sausage]|h class:0:5", count = 4 }
  local BAG = { link = "|Hitem:4238::::::::40:::::::::|h[Linen Bag]|h class:1:0 equip:INVTYPE_BAG" }
  local BOOTS = { link = "|Hitem:4315::::::::40:::::::::|h[Reinforced Woolen Shoulders]|h class:4:1 equip:INVTYPE_SHOULDER ilvl:24" }
  local CLOTH = { link = "|Hitem:2592::::::::40:::::::::|h[Wool Cloth]|h class:7:5", count = 20 }
  local PATTERN = { link = "|Hitem:7976::::::::40:::::::::|h[Plans: Mithril Shield Spike]|h class:9:4" }
  ns.Trades.Init()

  local function group(names)
    client.group, client.unitMap = {}, {}
    for i, n in ipairs(names) do
      client.group[i] = full(n)
      client.unitMap["party" .. i] = full(n)
    end
    client:fire("GROUP_ROSTER_UPDATE")
    world:run(20)
  end
  -- something crafted, noted from the game's own message
  local function craft(item, profession)
    client.tradeSkill = profession
    client:fire("CHAT_MSG_LOOT", "You create: " .. item.link .. ".")
    client.tradeSkill = nil
  end
  local function give(who, item, slot)
    client:openTrade(full(who))
    client:offer(slot == 7 and "theirs" or "mine", slot or 1, Util.copy(item))
    client:accept(1, 0)
    client:finishTrade()
    world:run(1)
  end
  local function questing(names)
    group(names)
    client:fire("UI_INFO_MESSAGE", 315, "Plague Spreader slain: 1/20")
    world:run(720)
  end
  -- City of Dalaran on a German client: 12 minutes, two bosses, the last known by its id
  local function dungeon(names)
    group(names)
    client.instance, client.noMaps, client.zone = { kind = "party", id = 2959 }, true, "City of Dalaran"
    client:fire("ZONE_CHANGED_NEW_AREA")
    world:run(720)
    client:fire("ENCOUNTER_END", 3298, "Arkane Anomalie", 1, 5, 1)
    client:fire("ENCOUNTER_END", 3303, "Schemen des Erzmagiers", 1, 5, 1)
    world:run(5)
    client.instance, client.noMaps, client.zone = { kind = "none", id = 0 }, false, nil
  end
  local function card(name, level, ilvl)
    local slots = {}
    for i = 1, #Pieces.GEAR_SLOTS do slots[i] = ilvl end
    Store.SetCard(Util.nameId(full(name)) % 100000, { updated = Time.now(), player = Util.nameId(full(name)) % 100000, version = "0.1.3",
      dataVersion = 1, hours = 0, gold = 0, chars = { { name = full(name), level = level, slots = slots, prof = {}, cook = 0, aid = 0, fish = 0 } } })
  end

  local three, four = { "Thorn", "Bram", "Ash" }, { "Thorn", "Bram", "Ash", "Wren" }
  local cases = {
    { t = 2, named = { "Thorn" }, function() craft(OIL, "Enchanting") give("Thorn", OIL) end, function() questing({ "Thorn" }) end },
    -- Thorn makes it and trades it to Kiri: Thorn's own Pinto tells the guild
    { t = 201, named = { "Thorn" }, function()
      Store.AddTrade(Time.day(), full("Thorn"), ns.me, Pieces.TRADE.crafted, 2580, 1, 77) end, function() group({ "Thorn" }) world:run(720) end },
    { t = 202, named = { "Thorn" }, function() give("Thorn", PATTERN) end, function() questing({ "Thorn" }) end },
    { t = 203, named = { "Thorn" }, function()
      group({ "Thorn" })
      client:fire("CHAT_MSG_LOOT", "You receive loot: |Hitem:2592::::::::40:::::::::|h[Wool Cloth]|h class:7:5x20.") end,
      function() give("Thorn", CLOTH) end },
    { t = 206, function() craft(BAG, "Tailoring") give("Quill", BAG) end, function() questing({ "Quill" }) end },
    { t = 207, function() craft(BOOTS, "Tailoring") give("Thorn", BOOTS) end, function() dungeon({ "Thorn", "Bram" }) end },
    { t = 208, function()
      give("Thorn", { link = "|Hitem:2985|h[Chest]|h class:4:3", enchant = "Enchant Chest - Minor Health" }, 7)
      give("Bram", { link = "|Hitem:2986|h[Boots]|h class:4:3", enchant = "Enchant Boots - Minor Agility" }, 7) end,
      function() dungeon({ "Thorn", "Bram" }) end },
    { t = 210, function() craft(DISH, "Cooking") for _, n in ipairs(three) do give(n, DISH) end end, function() questing(three) end },
    -- the guild's reports: mana oil for 3 guildies and a dungeon with them, and potions for
    -- a full party on the day of the run
    { t = 211, function() craft(OIL, "Enchanting") for _, n in ipairs(three) do give(n, OIL) end end, function() dungeon(three) end },
    { t = 212, function() craft(POTION, "Alchemy") for _, n in ipairs(four) do give(n, POTION) end end, function() dungeon(four) end },
  }
  for _, case in ipairs(cases) do
    client.group, client.unitMap = {}, {}
    setup(today)
    world:run(60)
    addNewMember(today)
    env.PintoTGD_DB.crafted = {}
    card("Thorn", 31, 5) card("Bram", 32, 32) card("Ash", 34, 34)
    ns.Events.Fire("PINTO_DATA_CHANGED", nil, "test")
    local named = {}
    for i, n in ipairs(case.named or {}) do named[i] = Util.nameId(full(n)) end
    Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
      quests = { { t = case.t, worth = 2, named = named }, { t = 113, worth = 2, named = {} }, { t = 114, worth = 2, named = {} },
        { t = 214, worth = 1, named = {} }, { t = 115, worth = 2, named = {} } } })
    local function done() return Quests.Piece().done[Pieces.doneKey(me, 1)] ~= nil end
    for step, play in ipairs(case) do
      play()
      Quests.Check()
      H.eq(done(), step == #case, string.format("quest %d after step %d of %d", case.t, step, #case))
    end
  end
  client.group, client.unitMap = {}, {}
  H.eq(#client.errors, 0, tostring(client.errors[1]))
end)

H.test("a quest with several parts says how far each one is, and who still needs a potion", function()
  local today = GO + 16
  setup(today)
  Store.SetQuestSet(Time.week(today), ns.me, { created = 1, author = 1, pack = Pack.Newest(),
    quests = { { t = 211, worth = 3, named = {} }, { t = 212, worth = 3, named = {} }, { t = 101, worth = 1, named = {} },
      { t = 208, worth = 2, named = {} }, { t = 115, worth = 2, named = {} } } })
  local function progress(slot)
    local list = {}
    for i, p in ipairs(Quests.progress[slot]) do list[i] = string.format("%s %d/%d", tostring(p.what), p.have, p.need) end
    return table.concat(list, ", ")
  end
  local function potion(n)
    Log.AddTrade("out", full(n), Pieces.TRADE.crafted, 858, 2, { potion = true })
  end
  potion("Thorn")
  Quests.Check()
  H.eq(progress(1), "traded 1/3, grouped 0/3")
  H.eq(progress(2), "dungeon 0/1", "no run yet")
  H.eq(progress(3), "turned in 0/5")
  H.eq(progress(4), "enchanted 0/2, dungeon 0/1")
  -- a full party's run, with 2 of the 4 given a potion so far
  potion("Bram")
  local s = Log.Session(Pieces.ACT.dungeon, 2959)
  for _, n in ipairs({ "Thorn", "Bram", "Ash", "Wren" }) do s.members[full(n)], s.finalMembers[full(n)] = true, true end
  s.final, s.bosses = true, 6
  Quests.Check()
  H.eq(progress(1), "traded 2/3, grouped 2/3")
  H.eq(progress(2), "potions 2/4")
  potion("Ash")
  Quests.Check()
  H.eq(progress(2), "potions 3/4")
  potion("Wren")
  Quests.Check()
  H.ok(Quests.Piece().done[Pieces.doneKey(Util.nameId(ns.me), 2)], "everyone in the run has a potion")
end)

H.test("every dungeon's last boss is known by its id, whatever the client's language calls it", function()
  setup(GO + 2)
  -- the ids are the client's own (its DungeonEncounter table, build 1.60.1.71542)
  for name, ids in pairs({
    ["Ragefire Chasm"] = { 2733, 2734, 2735 }, ["Wailing Caverns"] = { 592 }, ["Deadmines"] = { 2747 },
    ["Shadowfang Keep"] = { 2755 }, ["Blackfathom Deeps"] = { 2767, 2891, 2910 }, ["Stormwind Stockade"] = { 2760 },
    ["Gnomeregan"] = { 2772, 2940 }, ["Razorfen Kraul"] = { 2778 }, ["Scarlet Monastery"] = { 2779, 447, 448, 450 },
    ["Razorfen Downs"] = { 2785 }, ["Uldaman"] = { 554 }, ["Zul'Farrak"] = { 600 }, ["Maraudon"] = { 429 },
    ["Sunken Temple"] = { 493, 2959, 3584 }, ["Blackrock Depths"] = { 2790 }, ["Blackrock Spire"] = { 275, 3069 },
    ["Dire Maul"] = { 346, 361, 368 }, ["Scholomance"] = { 2801 }, ["Stratholme"] = { 478, 484 },
    ["The Hall of Thanes"] = { 3496 }, ["Ruins of Lordaeron"] = { 3354 }, ["Excavation Site: Wetlands"] = { 3482 },
    ["City of Dalaran"] = { 3303 }, ["The Drowned City"] = { 3479 }, ["Krol'dok Stronghold"] = { 3451 },
    ["Alcaz Prison"] = { 3409 }, ["Blackmaw Hold"] = { 3334 }, ["The Shaper's Terrace"] = { 3502 },
  }) do
    for _, id in ipairs(ids) do H.ok(Blocks.IsFinalBoss(id, "Unbekannt"), name .. ": " .. id) end
  end
  -- bosses on the way there aren't
  for _, id in ipairs({ 2741, 3298, 3450, 3480, 3474, 591 }) do H.eq(Blocks.IsFinalBoss(id, "Unbekannt"), false, "boss " .. id) end
end)

-- Gives guildies these levels, and each of them Pinto, a craft and a use for materials.
local function crafters(levels)
  for n, level in pairs(levels) do
    Roster.members[full(n)].level = level
    Store.SetCard(Util.nameId(full(n)) % 100000, { updated = Time.now(), player = Util.nameId(full(n)) % 100000, version = "0.1.3",
      dataVersion = 1, hours = 0, gold = 0, chars = { { name = full(n), level = level, slots = {}, prof = { { id = 9, skill = 50 } },
        cook = 0, aid = 0, fish = 0 } } })
  end
  ns.Events.Fire("PINTO_DATA_CHANGED", nil, "test")
end

H.test("quests name guildies around the character's own level", function()
  local week = afterCalibration()
  local pack = Pack.Get(Pack.Newest())
  -- Kiri is level 35. Three guildies are close, the others 60 or just starting
  local levels = { Kiri = 35, Thorn = 33, Bram = 37, Ash = 40, Wren = 60, Moss = 60, Fern = 8, Rook = 12, Nox = 60, Pip = 5 }
  crafters(levels)
  local seen, kinds = 0, {}
  for _ = 1, 150 do
    for _, q in ipairs(Quests.Roll(week).quests) do
      for _, id in ipairs(q.named) do
        local apart = math.abs(levels[ns.People.Name(id):match("^%a+")] - 35)
        H.ok(apart <= 10, string.format("quest %d names someone %d levels away", q.t, apart))
        seen = seen + 1
        kinds[q.t] = true
      end
    end
  end
  H.ok(seen > 100, "quests still name guildies")
  H.ok(kinds[104] and kinds[108] and kinds[201], "of every kind")
  -- the rules are in every quest that names someone to play with
  for _, id in ipairs(pack.ids) do
    for _, role in ipairs(pack.templates[id].names) do
      local rules = {}
      for _, r in ipairs(role.rules) do rules[r[1]] = r[2] or true end
      H.ok(rules.level_near or rules.level_below or rules.pair, "quest " .. id .. " can name someone of any level")
      H.ok((rules.level_near or 0) <= 10, "quest " .. id)
    end
  end
end)

H.test("of those a quest could name, the closest in level comes first", function()
  local week = afterCalibration()
  -- the crafting quest is rolled first, and takes guildies up to 10 levels away
  crafters({ Kiri = 35, Thorn = 35, Ash = 45, Bram = 60, Wren = 60, Moss = 60, Fern = 60, Rook = 60, Nox = 60, Pip = 60 })
  local counts = {}
  for _ = 1, 100 do
    local q = Quests.Roll(week).quests[4]
    local name = q.named[1] and ns.People.Name(q.named[1])
    if name then counts[name] = (counts[name] or 0) + 1 end
  end
  H.ok((counts[full("Thorn")] or 0) > 20, "Thorn is on Kiri's own level")
  H.eq(counts[full("Ash")], nil, "Ash is 10 levels away, and Thorn was free")
end)

H.test("quests for a new or low-geared guildie need one around the character's level", function()
  local today = GO + 9
  setup(today)
  addNewMember(today)   -- Quill, level 20
  local ctx = Quests.Context(ns.me, Time.week(today))
  local function exists(near) return Blocks.CheckNeed(ctx, { "exists", "@new", near }) end
  H.eq(exists(nil), true, "as 0.1.2 and older read it: anyone new")
  H.eq(exists(10), false, "Kiri is 35 and Quill 20")
  Roster.members[full("Quill")].level = 25
  H.eq(exists(10), true)
  Roster.members[full("Quill")].online, Roster.members[full("Quill")].lastOnlineDays = false, 5
  H.eq(exists(10), false, "not seen for 5 days")
end)

H.test("gear nobody knows isn't low gear", function()
  local today = GO + 9
  setup(today)
  local function card(name, ilvl)
    local slots = {}
    for i = 1, #Pieces.GEAR_SLOTS do slots[i] = ilvl end
    Store.SetCard(Util.nameId(full(name)) % 100000, { updated = Time.now(), player = Util.nameId(full(name)) % 100000, version = "0.1.2",
      dataVersion = 1, hours = 0, gold = 0, chars = { { name = full(name), level = 40, slots = slots, prof = {}, cook = 0, aid = 0, fish = 0 } } })
  end
  -- Moss, Fern and Rook wear something; the cards of the others give every slot as 0, as
  -- 0.1.2 gave every character but the one being played
  card("Moss", 45) card("Fern", 40) card("Rook", 22)
  for _, n in ipairs({ "Thorn", "Bram", "Ash", "Wren" }) do card(n, 0) end
  ns.Events.Fire("PINTO_DATA_CHANGED", nil, "test")
  local low = Quests.LowGear(today)
  local function key(n) return ns.People.PlayerOf(Util.nameId(full(n))) end
  H.eq(low[key("Rook")], true, "the one with the worst gear")
  for _, n in ipairs({ "Moss", "Fern", "Thorn", "Bram", "Ash", "Wren" }) do H.eq(low[key(n)], nil, n) end
  H.eq(Blocks.WornLevel(full("Rook"), "INVTYPE_FEET"), 22)
  H.eq(Blocks.WornLevel(full("Thorn"), "INVTYPE_FEET"), nil, "not known, rather than nothing worn")
end)

H.test("quest texts say WoW quest or Pinto quest, never just quest", function()
  setup(GO + 2)
  local pack = Pack.Get(Pack.Newest())
  for _, id in ipairs(pack.ids) do
    local text = pack.templates[id].text
    for before in text:gmatch("(%S*)%s+[Qq]uests?%f[%A]") do
      H.ok(before == "WoW" or before == "Pinto", string.format("quest %d: %s", id, text))
    end
    H.ok(not text:find("^[Qq]uest"), string.format("quest %d: %s", id, text))
  end
  -- Forever hides emotes from addons inside dungeons and raids
  for _, id in ipairs({ 114, 115 }) do H.ok(pack.templates[id].text:lower():find("outside dungeons", 1, true), "quest " .. id) end
end)

H.finish()
