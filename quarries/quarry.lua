-- quarry.lua  (run on a TURTLE: diamond pickaxe on one side, Plethora kinetic
--              augment on the other)
--
--   quarry            same as "quarry run"
--   quarry run        build, then loop forever: wait for supplies -> advance -> build
--   quarry wait       same loop, but the quarry is already standing: start by waiting
--   quarry build      mark out SIZE x SIZE, bind + place the quarry, hook it up
--   quarry teardown   pick up the quarry and everything around it
--   quarry extend     lengthen the three lines by STEP blocks, fly to the next plot
--   quarry advance    teardown + extend
--
-- STOPPING: hold Ctrl and press C or Z with the turtle's screen open.
--
-- Every command starts AND ends with the turtle in the PARKING SPOT, facing the
-- mining area: one block behind and one block above the quarry. Once built, the
-- hopper is directly above it and the interdiction torch directly below it.
--
-- "Waiting for supplies" = sitting under the hopper until the turtle holds the
-- SEND amounts of gold pipe and glass fibre. Sending those down the supply line
-- is the signal that the quarry is finished.
--
-- COORDINATES: x = right, y = up, z = forward (away from the base),
-- (0,0,0) = the bottom-left land mark.  S = SIZE-1, R = RISE.
--
--   parking  (0,1,-2)      torch (0,0,-2) on a floor block      hopper (0,2,-2)
--   marks    (0,0,0) (0,0,S) (S,0,S) (S,0,0)
--   quarry   (0,0,-1)      fixer (FIXER_DX,0,-1)
--   output   wood pipe (PIPE_DX,0,-1), gold pipe above it up to y=R+1
--   power    HV cable (0,1..R,-1), generator (0,R+1,-1) facing down,
--            a solid block above the generator (dirt if there is none)
--   supply   gold pipe (0,3,-2) on top of the hopper, (SUP_DX,3..R,-2) up to the line
--   lines    all at y=R+1, coming from the base and ending at z=-2:
--            glass fibre x=0, output gold x=PIPE_DX, supply gold x=SUP_DX (other side)
--
-- "extend" continues all three lines straight ahead (+z) for STEP blocks.
-- A cell that already holds the right kind of block is left alone.

---------------------------------------------------------------- CONFIG
local MODE      = ({ ... })[1] or "run"
local SIZE      = 64    -- marks are SIZE-1 blocks apart (64 -> 62x62 mined)
local STEP      = 64    -- how far forward the next plot is
local RISE      = 3     -- HV cables between the quarry and the generator (min 3)
local FIXER_DX  = -1    -- quarry fixer: -1 = left of the quarry, 1 = right
local PIPE_DX   = 1     -- output pipe column and output gold line: 1 = right
local CONFIRM   = true  -- ask once before starting
local SUP_DX    = -PIPE_DX          -- supply gold line is on the other side

-- name/damage = the item in the inventory; block = text found in the name of
-- the block once it is placed (used to recognise blocks that are already there)
local ITEMS = {
  quarry = { name = "buildcraftbuilders:quarry",           block = "buildcraftbuilders:quarry" },
  mark   = { name = "buildcraftcore:marker_volume",        block = "marker_volume" },
  gold   = { name = "buildcrafttransport:pipe_gold_item",  block = "pipe" },
  wood   = { name = "buildcrafttransport:pipe_wood_item",  block = "pipe" },
  hv     = { name = "fluxcables:cable_hv",                 block = "fluxcables" },
  glass  = { name = "ic2:itemcable", damage = 9,           block = "cable" },
  gen    = { name = "ic2:blockcompactedgenerator", damage = 8, block = "generator" },
  fixer  = { name = "zettaindustries:quarryfixer",         block = "quarryfixer" },
  torch  = { name = "projecte:interdiction_torch",         block = "interdiction" },  -- <-- CHECK
  hopper = { name = "minecraft:hopper",                    block = "hopper" },
  dirt   = { name = "minecraft:dirt",                      block = "dirt" },
  fuel   = { name = "minecraft:coal_block" },
  chest  = { name = "ironchest:iron_chest" },   -- not used, just never thrown away
}

local NEED = {
  build    = { quarry = 1, mark = 4, fixer = 1, gen = 1, wood = 1, torch = 1, hopper = 1,
               gold = 2 * RISE, hv = RISE, dirt = 6 },
  teardown = {},
  extend   = { glass = STEP, gold = 2 * STEP },
}
NEED.advance = NEED.extend
local SEND = NEED.extend            -- what must arrive through the hopper each cycle

local FUEL = {
  build    = 8 * SIZE + 16 * RISE + 80,   -- includes one re-sweep of the tunnel
  teardown = 16 * RISE + 60,
  extend   = 3 * STEP + 4 * RISE + 40,
}
FUEL.advance = FUEL.teardown + FUEL.extend

-- the turtle refuses to dig any block whose name contains one of these
-- (exceptions: old quarry frame pieces and stale land marks from the previous
-- plot may be dug; a dug mark is kept)
local PROTECTED = { "buildcraft", "fluxcables", "zettaindustries", "computercraft",
                    "cable", "generator", "chest", "hopper", "interdiction" }

---------------------------------------------------------------- state
local PARK = { x = 0, y = 1, z = -2 }
local pos, dir = { x = PARK.x, y = PARK.y, z = PARK.z }, 0   -- dir: 0=+z 1=+x 2=-z 3=-x
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = 1, 0, -1, 0 }
local warnings = {}
local phase = "starting"

-- turtle.dig() with no argument tries the LEFT upgrade first. If that is the
-- kinetic augment it "digs" by hand, very slowly, so every dig/attack below
-- names the side the pickaxe is on (set in main, once the augment is found).
local KINETIC, PICK = nil, nil

local T = {
  front = { move = turtle.forward, detect = turtle.detect,     inspect = turtle.inspect,
            dig = function() return turtle.dig(PICK) end,     place = turtle.place,
            attack = function() return turtle.attack(PICK) end },
  up    = { move = turtle.up,      detect = turtle.detectUp,   inspect = turtle.inspectUp,
            dig = function() return turtle.digUp(PICK) end,   place = turtle.placeUp,
            attack = function() return turtle.attackUp(PICK) end },
  down  = { move = turtle.down,    detect = turtle.detectDown, inspect = turtle.inspectDown,
            dig = function() return turtle.digDown(PICK) end, place = turtle.placeDown,
            attack = function() return turtle.attackDown(PICK) end },
}

local function where() return "(" .. pos.x .. "," .. pos.y .. "," .. pos.z .. ")" end
local function fail(msg) error(msg .. "  [turtle at " .. where() .. "]", 0) end
local function say(msg) print(msg) end
local function warn(msg) warnings[#warnings + 1] = msg; print("WARNING: " .. msg) end

---------------------------------------------------------------- inventory
local function matches(d, it)
  return d and d.name == it.name and (it.damage == nil or d.damage == it.damage)
end

local function count(key)
  local n = 0
  for i = 1, 16 do
    if matches(turtle.getItemDetail(i), ITEMS[key]) then n = n + turtle.getItemCount(i) end
  end
  return n
end

local function findSlot(key)
  for i = 1, 16 do
    if matches(turtle.getItemDetail(i), ITEMS[key]) then return i end
  end
end

local function isKnown(d)
  for _, it in pairs(ITEMS) do
    if matches(d, it) then return true end
  end
  return false
end

-- throw away everything that is not a build component (dug stone, ores, ...)
local function dumpJunk()
  for i = 1, 16 do
    local d = turtle.getItemDetail(i)
    if d and not isKnown(d) then turtle.select(i); turtle.drop() end
  end
end

local function tidy()
  for i = 1, 16 do if turtle.getItemCount(i) == 0 then return end end
  dumpJunk()
end

---------------------------------------------------------------- digging / moving
local function isProtected(name)
  if name:find("frame", 1, true) or name:find("marker_volume", 1, true) then return false end
  for _, p in ipairs(PROTECTED) do
    if name:find(p, 1, true) then return true end
  end
  return false
end

-- dig one block, refusing anything protected
local function digOne(side)
  local t = T[side]
  local ok, d = t.inspect()
  local name = ok and tostring(d.name) or "?"
  if isProtected(name) then fail("refusing to dig " .. name .. " (" .. side .. ")") end
  local dug, why = t.dig()
  if not dug then fail("cannot dig " .. name .. " (" .. side .. "): " .. tostring(why)) end
  tidy()
end

-- empty the cell in that direction
local function clear(side)
  for _ = 1, 60 do
    if not T[side].detect() then return end
    digOne(side)
  end
  fail("could not clear the block (" .. side .. ")")
end

local function moved(side)
  if side == "up" then pos.y = pos.y + 1
  elseif side == "down" then pos.y = pos.y - 1
  else pos.x = pos.x + DX[dir]; pos.z = pos.z + DZ[dir] end
end

-- careful move: only digs when the move fails, and checks what it digs.
-- Loops, so gravel/sand falling into the way and mobs are handled.
local function move(side)
  local t, why = T[side], nil
  for _ = 1, 80 do
    local ok, reason = t.move()
    if ok then moved(side); return end
    why = reason
    if t.detect() then digOne(side) else t.attack(); sleep(0.3) end
  end
  fail("cannot move " .. side .. ": " .. tostring(why))
end

-- gravel/sand resting on the turtle would drop into the tunnel behind it and
-- block the marks' line of sight, so dig it out while we are underneath
local function isFalling(name)
  return name:find(":gravel$") or name:find(":sand$") or name:find("concrete_powder", 1, true)
end
local function settleAbove()
  for _ = 1, 40 do
    local ok, d = turtle.inspectUp()
    if not (ok and isFalling(tostring(d.name))) then return end
    T.up.dig()
    sleep(0.3)                                  -- let the next one land
  end
end

local function face(d)
  d = d % 4
  while dir ~= d do
    if (d - dir) % 4 == 3 then turtle.turnLeft(); dir = (dir + 3) % 4
    else turtle.turnRight(); dir = (dir + 1) % 4 end
  end
end

local function back()
  if turtle.back() then
    pos.x = pos.x - DX[dir]; pos.z = pos.z - DZ[dir]
  else
    face(dir + 2); move("front"); face(dir + 2)
  end
end

-- move one axis at a time, in the given order (default y, then x, then z)
local function goTo(x, y, z, order)
  for axis in (order or "yxz"):gmatch(".") do
    if axis == "y" then
      while pos.y < y do move("up") end
      while pos.y > y do move("down") end
    elseif axis == "x" and pos.x ~= x then
      face(pos.x < x and 1 or 3)
      while pos.x ~= x do move("front") end
    elseif axis == "z" and pos.z ~= z then
      face(pos.z < z and 0 or 2)
      while pos.z ~= z do move("front") end
    end
  end
end

local function park()
  goTo(PARK.x, PARK.y, PARK.z)
  face(0)
end

-- walk in a straight line to (x, z) at the current height, keeping the tunnel
-- clear. fast = dig first without looking (only for the perimeter, where
-- nothing of ours can be in the way); otherwise use the careful move.
local function tunnelTo(x, z, fast)
  if pos.x ~= x then face(pos.x < x and 1 or 3)
  elseif pos.z ~= z then face(pos.z < z and 0 or 2) end
  while pos.x ~= x or pos.z ~= z do
    if fast then T.front.dig() end
    if turtle.forward() then moved("front") else move("front") end
    settleAbove()
  end
end

-- put the item `key` into the neighbouring cell. Returns false (and does
-- nothing) when that cell already holds that kind of block.
local function put(side, key)
  local t, it = T[side], ITEMS[key]
  if t.detect() then
    local ok, d = t.inspect()
    if ok and tostring(d.name):find(it.block, 1, true) then return false end
  end
  local why
  for _ = 1, 5 do
    clear(side)
    local slot = findSlot(key)
    if not slot then fail("ran out of " .. key) end
    turtle.select(slot)
    local ok, reason = t.place()
    if ok then return true end
    why = reason
    sleep(0.4)                                  -- something falling in? try again
  end
  fail("could not place " .. key .. " (" .. side .. "): " .. tostring(why))
end

-- dig the neighbouring block, which should be a `key`, and keep the item
local function take(side, key)
  local t, it = T[side], ITEMS[key]
  local ok, d = t.inspect()
  if not (ok and tostring(d.name):find(it.block, 1, true)) then
    warn("expected " .. key .. " " .. side .. " of " .. where() .. ", found "
         .. (ok and tostring(d.name) or "nothing"))
    return false
  end
  dumpJunk()                                    -- make sure there is room for it
  local before = count(key)
  local dug, why = t.dig()
  if not dug then fail("cannot pick up " .. key .. " (" .. side .. "): " .. tostring(why)) end
  if count(key) <= before then
    warn(key .. " was dug at " .. where() .. " but did not come back as an item")
  end
  return true
end

---------------------------------------------------------------- preflight
local function findKinetic()
  for _, side in ipairs({ "left", "right" }) do
    local ok, m = pcall(peripheral.getMethods, side)
    if ok and type(m) == "table" then
      for _, n in ipairs(m) do if n == "use" then return side end end
    end
  end
end

local function preflight(mode)
  local short = {}
  for key, n in pairs(NEED[mode]) do
    local have = count(key)
    if have < n then short[#short + 1] = key .. " " .. have .. "/" .. n end
  end
  if #short > 0 then
    -- an item the script does not know is probably one whose name in ITEMS is wrong
    for i = 1, 16 do
      local d = turtle.getItemDetail(i)
      if d and not isKnown(d) then
        say("unrecognised, slot " .. i .. ": " .. tostring(d.name) .. " dmg=" .. tostring(d.damage))
      end
    end
    table.sort(short)
    fail("missing items (have/need): " .. table.concat(short, ", "))
  end

  local must = FUEL[mode]
  while turtle.getFuelLevel() ~= "unlimited" and turtle.getFuelLevel() < must do
    local slot = findSlot("fuel")
    if not slot then
      fail("fuel " .. turtle.getFuelLevel() .. "/" .. must .. " and no coal blocks left")
    end
    turtle.select(slot)
    turtle.refuel(1)
  end
  say("fuel: " .. tostring(turtle.getFuelLevel()) .. " (need " .. must .. ")")
end

---------------------------------------------------------------- build
-- The marks must SEE each other, so the perimeter is tunnelled at mark level
-- (y=0). At each corner the turtle steps up, places the mark underneath itself,
-- moves one cell along the next edge and drops back down to mark level.
local function corners()
  local s = SIZE - 1
  return { { 0, s }, { s, s }, { s, 0 }, { 0, 0 } }   -- edge i is walked facing dir i-1
end

local function placeMarks()
  goTo(0, 1, 0)
  move("down")
  for i, c in ipairs(corners()) do
    say("mark " .. i .. "/4 at x=" .. c[1] .. " z=" .. c[2])
    tunnelTo(c[1], c[2], true)
    if not turtle.detectDown() then put("down", "dirt") end   -- give it a floor
    move("up")
    put("down", "mark")
    if i < 4 then face(i); move("front"); move("down") end
  end
end                                             -- ends above the bottom-left mark

-- walk the whole tunnel again without touching the marks (hopping over each
-- corner), digging out anything that fell in and replacing a missing mark
local function resweep()
  say("re-sweeping the tunnel")
  move("up"); goTo(0, 1, 1); move("down")
  for i, c in ipairs(corners()) do
    local d = i - 1
    tunnelTo(c[1] - DX[d], c[2] - DZ[d], false)
    move("up"); face(d); move("front")          -- now above the corner mark
    put("down", "mark")
    if i < 4 then face(i); move("front"); move("down") end
  end
end                                             -- ends above the bottom-left mark

-- right-click the bottom-left mark with the quarry; true if the marks linked
local function tryLink()
  goTo(0, 1, -1)
  goTo(0, 0, -1)
  face(0)
  local ok, d = turtle.inspect()
  if not (ok and tostring(d.name):find("marker_volume", 1, true)) then
    fail("expected the bottom-left land mark in front, found " .. (ok and tostring(d.name) or "nothing"))
  end
  turtle.select(findSlot("quarry"))
  for _ = 1, 2 do
    local called, res = pcall(peripheral.call, KINETIC, "use")
    if not called then fail("kinetic use() failed: " .. tostring(res)) end
    sleep(1.5)
    ok, d = turtle.inspect()
    if not ok then fail("the land mark disappeared after use()") end
    local active = type(d.state) == "table" and d.state.active
    if active ~= false then return true end     -- nil = cannot tell, assume ok
  end
  return false
end

-- all 4 marks are down by now; one click on the bottom-left one links them
local function bindAndPlaceQuarry()
  say("binding the quarry to the marks")
  if not tryLink() then
    say("marks did not link - something is in the way")
    resweep()
    if not tryLink() then
      goTo(0, 1, -1); park()
      fail("the marks did not link, even after a second pass. Quarry NOT placed; "
           .. "the 4 marks are still in the world.")
    end
  end
  face(2); clear("front")                       -- room to step back into
  face(0)
  back()
  put("front", "quarry")
  say("quarry placed")
  if not turtle.detectDown() then put("down", "dirt") end   -- floor for the torch
end

local function hookUp()
  local qz, pz = -1, PARK.z                     -- z of the quarry row / parking column

  say("placing the quarry fixer")
  goTo(FIXER_DX, 0, pz, "yzx"); face(0)
  put("front", "fixer")

  say("placing the output pipes")
  goTo(PIPE_DX, 0, pz, "yzx"); face(0)
  move("front")                                 -- into the pipe column
  goTo(PIPE_DX, RISE, qz)
  put("up", "gold")                             -- top piece (skipped if it exists)
  while pos.y > 0 do move("down"); put("up", "gold") end
  face(0); back()
  put("front", "wood")

  -- The generator only faces down when it is placed by a turtle LOOKING UP,
  -- against a block above it. So: climb the cable column, make sure there is a
  -- block above the generator cell, place the generator upwards from below,
  -- then lay the HV cable on the way back down.
  say("placing the generator and HV cable")
  goTo(PIPE_DX, 1, pz)
  goTo(0, 1, pz); face(0)
  move("front")                                 -- on top of the quarry
  goTo(0, RISE + 1, qz)                         -- in the generator's cell
  if not turtle.detectUp() then put("up", "dirt") end
  move("down")
  put("up", "gen")
  local ok, d = turtle.inspectUp()
  local facing = ok and type(d.state) == "table" and d.state.facing or nil
  if facing ~= nil and facing ~= "down" then
    warn("generator faces " .. tostring(facing) .. ", not down")
  end
  while pos.y > 1 do move("down"); put("up", "hv") end
  face(0); back()                               -- back into the parking spot
  put("front", "hv")                            -- last cable, sits on the quarry

  say("placing the supply pipes and hopper")
  goTo(SUP_DX, 1, pz)
  goTo(SUP_DX, RISE - 1, pz)
  put("up", "gold")                             -- joins the supply line above
  while pos.y > 2 do move("down"); put("up", "gold") end
  goTo(0, 2, pz)
  put("up", "gold")                             -- the piece that feeds the hopper
  move("down")                                  -- parking spot
  put("up", "hopper")                           -- placed looking up: points down
  put("down", "torch")
  face(0)
end

local function build()
  if not KINETIC then fail("no kinetic augment found on this turtle") end
  placeMarks()
  bindAndPlaceQuarry()
  hookUp()
end

---------------------------------------------------------------- teardown
local function teardown()
  local qz, pz = -1, PARK.z

  say("removing the hopper, torch and supply pipes")
  face(0)
  take("up", "hopper")
  for _ = 1, 5 do if not turtle.suckUp() then break end end   -- anything it still held
  take("down", "torch")
  goTo(0, 2, pz)
  take("up", "gold")
  goTo(SUP_DX, 2, pz)
  for y = 3, RISE do                            -- the line itself (y=RISE+1) stays
    take("up", "gold")
    if y < RISE then move("up") end
  end
  goTo(SUP_DX, 1, pz)
  park()

  say("removing the HV cable and generator")
  take("front", "hv")
  move("front")                                 -- into the cable column
  for _ = 2, RISE do take("up", "hv"); move("up") end
  take("up", "gen")
  goTo(0, 1, qz)
  goTo(0, 1, pz)

  say("removing the output pipes")
  goTo(PIPE_DX, 1, pz)
  goTo(PIPE_DX, 0, pz); face(0)
  take("front", "wood")
  move("front")
  for i = 1, RISE do                            -- the piece at RISE+1 stays: it
    take("up", "gold")                          -- becomes part of the gold line
    if i < RISE then move("up") end
  end
  goTo(PIPE_DX, 0, qz)
  goTo(PIPE_DX, 0, pz)

  say("removing the quarry and fixer")
  goTo(0, 0, pz); face(0)
  take("front", "quarry")
  goTo(FIXER_DX, 0, pz); face(0)
  take("front", "fixer")
  park()
end

---------------------------------------------------------------- extend
-- lay all three lines forward from z=-1 to z=STEP-2, sweeping side to side
-- underneath them, then drop to the next plot's parking spot and make that
-- the new origin
local function extend()
  say("extending the lines by " .. STEP)
  local cols = { { SUP_DX, "gold" }, { 0, "glass" }, { PIPE_DX, "gold" } }
  table.sort(cols, function(a, b) return a[1] < b[1] end)
  goTo(cols[1][1], RISE, PARK.z)
  for z = -1, STEP - 2 do
    goTo(pos.x, RISE, z)
    local from, to, st = 1, #cols, 1
    if pos.x ~= cols[1][1] then from, to, st = #cols, 1, -1 end
    for i = from, to, st do
      goTo(cols[i][1], RISE, z)
      put("up", cols[i][2])
    end
  end
  goTo(PARK.x, PARK.y, PARK.z + STEP, "xyz")
  face(0)
  pos.z = pos.z - STEP                          -- new plot, new origin
end

---------------------------------------------------------------- waiting
-- sit under the hopper until the SEND amounts have arrived
local function waitForSupplies()
  phase = "wait"
  dumpJunk()
  turtle.select(1)
  say("")
  say("Waiting for supplies. Ctrl+C / Ctrl+Z stops.")
  local last, tick = nil, 0
  while true do
    local done, parts = true, {}
    for key, n in pairs(SEND) do
      local have = count(key)
      if have < n then done = false end
      parts[#parts + 1] = key .. " " .. have .. "/" .. n
    end
    table.sort(parts)
    local line = table.concat(parts, "  ")
    if done then say(line); return end
    if line ~= last and tick % 5 == 0 then say(line); last = line end
    tick = tick + 1
    sleep(2)
  end
end

---------------------------------------------------------------- main
local STEPS = {
  build    = { build },
  teardown = { teardown },
  extend   = { extend },
  advance  = { teardown, extend },
}

local function runPhase(name)
  phase = name
  say("")
  say("-- " .. name)
  preflight(name)
  for _, step in ipairs(STEPS[name]) do step() end
  dumpJunk()
  turtle.select(1)
  for _, w in ipairs(warnings) do say("WARNING: " .. w) end
  warnings = {}
end

local function main()
  local loop = (MODE == "run" or MODE == "wait")
  if not loop and not STEPS[MODE] then
    say("usage: quarry [run | wait | build | teardown | extend | advance]")
    return
  end
  if RISE < 3 then fail("RISE must be at least 3 (hopper + supply pipe need the room)") end
  KINETIC = findKinetic()
  if KINETIC then PICK = (KINETIC == "left") and "right" or "left" end
  say("== quarry " .. MODE .. "  size=" .. SIZE .. " step=" .. STEP .. " rise=" .. RISE)
  say("kinetic: " .. tostring(KINETIC) .. "   digging with: " .. tostring(PICK or "any"))
  if CONFIRM then
    say("Turtle must be in the parking spot (1 behind,")
    say("1 above the quarry cell), facing the area.")
    write("Start? [y/N] ")
    local a = read()
    if not (a and a:lower():sub(1, 1) == "y") then say("cancelled"); return end
  end

  if not loop then
    runPhase(MODE)
    say("")
    say("DONE (" .. MODE .. "). Turtle is in the parking spot.")
    return
  end
  if MODE == "run" then runPhase("build") end
  while true do
    waitForSupplies()
    runPhase("advance")
    runPhase("build")
  end
end

-- Ctrl+T is not reliable here, so watch the keyboard ourselves: Ctrl+C or Ctrl+Z
local function watchKeys()
  local ctrl = false
  while true do
    local e, k = os.pullEventRaw()
    if e == "terminate" then return end
    if e == "key" then
      if k == keys.leftCtrl or k == keys.rightCtrl then ctrl = true
      elseif ctrl and (k == keys.c or k == keys.z) then return end
    elseif e == "key_up" and (k == keys.leftCtrl or k == keys.rightCtrl) then
      ctrl = false
    end
  end
end

local result
parallel.waitForAny(function() result = { pcall(main) } end, watchKeys)
print("")
if not result then
  print("STOPPED by key during '" .. phase .. "', turtle at " .. where())
  if phase ~= "wait" then
    print("It was mid-job: put it back in the parking")
    print("spot (facing the area) before restarting.")
  else
    print("Restart with: quarry wait")
  end
elseif not result[1] then
  print("STOPPED: " .. tostring(result[2]))
end