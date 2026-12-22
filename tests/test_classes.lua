-- Every class can open the Raid Buffs page, with the right buffs on it.
local T = dofile("tests/check.lua")
local expect = {
  WARRIOR = { own = 1, others = 4 }, ROGUE = { own = 0, others = 5 }, HUNTER = { own = 0, others = 6 },
  MAGE = { own = 1, others = 4 }, WARLOCK = { own = 0, others = 5 }, PRIEST = { own = 3, others = 3 },
  DRUID = { own = 2, others = 4 }, PALADIN = { own = 0, others = 6 }, SHAMAN = { own = 0, others = 6 },
}
for class, want in pairs(expect) do
  local G = dofile("tests/game.lua")
  G.class = class
  SlashCmdList.MAYBUFF("")
  local own, others = 0, 0
  for _, r in ipairs(G.ns.REMINDERS) do
    if r.section == "raid" then
      if G.ns.IsOwn(r) then own = own + 1 elseif G.ns.CanGet(r) then others = others + 1 end
    end
  end
  T.check(own == want.own and others == want.others, class .. ": " .. own .. " own, " .. others .. " from groupmates")
  T.check(G.U.overlaps(MayBuffFrame, class) == 0, class .. ": nothing overlaps")
end
T.done()
