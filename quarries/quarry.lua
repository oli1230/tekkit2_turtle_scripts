-- quarry.lua  (run on a TURTLE: diamond pickaxe on one side, Plethora kinetic
--              augment on the other)
--
--   quarry build      mark out SIZE x SIZE, bind + place the quarry, hook it up
--   quarry teardown   pick up the quarry and everything in its vertical plane
--   quarry extend     lengthen the glass fibre + gold pipe lines by STEP blocks
--                     and fly to the next plot's parking spot
--   quarry advance    teardown + extend  (then restock and run build again)
--
-- Every command starts AND ends with the turtle in the PARKING SPOT, facing the
-- mining area:
--
--   the parking spot is one block behind and one block above the quarry, which
--   is directly under the last glass fibre cable of the line, RISE blocks down.
--   The gold pipe line is on the turtle's PIPE_DX side.
--
-- COORDINATES used below: x = right, y = up, z = forward (away from the base),
-- (0,0,0) = the bottom-left land mark.
--
--   parking  (0,1,-2)
--   marks    (0,0,0) (0,0,S) (S,0,S) (S,0,0)        S = SIZE - 1
--   quarry   (0,0,-1)   directly behind the bottom-left mark
--   fixer    (FIXER_DX,0,-1)
--   wood     (PIPE_DX,0,-1), gold pipe above it up to y = RISE+1
--   HV cable (0,1..RISE,-1), generator at (0,RISE+1,-1) facing down
--   lines    glass fibre at x=0 and gold pipe at x=PIPE_DX, both at y=RISE+1,
--            coming from the base and ending at z=-2
--
-- "extend" continues both lines straight ahead (+z) for STEP blocks, over the
-- finished pit, so the next plot is STEP blocks further from the base.
--
-- A cell that already holds the right kind of block is left alone.

---------------------------------------------------------------- CONFIG
local MODE      = ({ ... })[1] or "build"
local SIZE      = 64    -- marks are SIZE-1 blocks apart (64 -> 62x62 mined)
local STEP      = 64    -- how far forward the next plot is
local RISE      = 3     -- HV cables between the quarry and the generator  <-- CHECK
local FIXER_DX  = -1    -- quarry fixer: -1 = left of the quarry, 1 = right
local PIPE_DX   = 1     -- wood/gold pipe column and gold line: 1 = right
local CONFIRM   = true  -- ask before starting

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
  dirt   = { name = "minecraft:dirt",                      block = "dirt" },
  fuel   = { name = "minecraft:coal_block" },
  chest  = { name = "ironchest:iron_chest" },   -- not used yet, just never thrown away
}

local NEED = {
  build    = { quarry = 1, mark = 4, fixer = 1, gen = 1, wood = 1,
               gold = RISE + 1, hv = RISE, dirt = 4 },
  teardown = {},
  extend   = { glass = STEP, gold = STEP },
}
NEED.advance = NEED.extend
local FUEL = {
  build    = 8 * SIZE + 16 * RISE + 80,   -- includes one re-sweep of the tunnel
  teardown = 16 * RISE + 40,
  extend   = 2 * STEP + 4 * RISE + 40,
}
FUEL.advance = FUEL.teardown + FUEL.extend

-- the turtle refuses to dig any block whose name contains one of these
-- (exceptions: old quarry frame pieces and stale land marks from the previous
-- plot may be dug; a dug mark is kept)
local PROTECTED = { "buildcraft", "fluxcables", "zettaindustries", "computercraft",
                    "cable", "generator", "chest" }

---------------------------------------------------------------- state
local PARK = { x = 0, y = 1, z = -2 }
local pos, dir = { x = PARK.x, y = PARK.y, z = PARK.z }, 0   -- dir: 0=+z 1=+x 2=-z 3=-x
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = 1, 0, -1, 0 }
local warnings = {}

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

local function isKept(d, dropFuel)
  for key, it in pairs(ITEMS) do
    if matches(d, it) then return not (dropFuel and key == "fuel") end
  end
  return false
end

-- throw away everything that is not a build component (dug stone, ores, ...)
local function dumpJunk(dropFuel)
  for i = 1, 16 do
    local d = turtle.getItemDetail(i)
    if d and not isKept(d, dropFuel) then turtle.select(i); turtle.dropDown() end
  end
end

local function tidy()
  for i = 1, 16 do if turtle.getItemCount(i) == 0 then return end end
  dumpJunk(false)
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
  while dir ~= d do
    if (d - dir) % 4 == 3 then turtle.turnLeft(); dir = (dir + 3) % 4
    else turtle.turnRight(); dir = (dir + 1) % 4 end
  end
end

local function back()
  if turtle.back() then
    pos.x = pos.x - DX[dir]; pos.z = pos.z - DZ[dir]
  else
    face((dir + 2) % 4); move("front"); face((dir + 2) % 4)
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
  dumpJunk(false)                               -- make sure there is room for it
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
    table.sort(short)
    fail("missing items (have/need): " .. table.concat(short, ", "))
  end

  -- build also tries to bank the fuel for the advance that follows it, because
  -- leftover coal blocks are thrown away when build finishes
  local must = FUEL[mode]
  local want = mode == "build" and (must + FUEL.advance) or must
  while turtle.getFuelLevel() ~= "unlimited" and turtle.getFuelLevel() < want do
    local slot = findSlot("fuel")
    if not slot then break end
    turtle.select(slot)
    turtle.refuel(1)
  end
  local fuel = turtle.getFuelLevel()
  if fuel ~= "unlimited" and fuel < must then
    fail("fuel " .. fuel .. "/" .. must .. " and no coal blocks left")
  end
  say("fuel: " .. tostring(fuel) .. " (need " .. must .. ")")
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
local function tryLink(kinetic)
  goTo(0, 1, -1)
  goTo(0, 0, -1)
  face(0)
  local ok, d = turtle.inspect()
  if not (ok and tostring(d.name):find("marker_volume", 1, true)) then
    fail("expected the bottom-left land mark in front, found " .. (ok and tostring(d.name) or "nothing"))
  end
  turtle.select(findSlot("quarry"))
  for _ = 1, 2 do
    local called, res = pcall(peripheral.call, kinetic, "use")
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
local function bindAndPlaceQuarry(kinetic)
  say("binding the quarry to the marks")
  if not tryLink(kinetic) then
    say("marks did not link - something is in the way")
    resweep()
    if not tryLink(kinetic) then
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
end

local function hookUp()
  local qz, side = -1, -PIPE_DX                 -- side = free column used to climb

  say("placing the quarry fixer")
  goTo(FIXER_DX, 0, qz - 1, "yzx"); face(0)
  put("front", "fixer")

  say("placing the output pipes")
  goTo(PIPE_DX, 0, qz - 1, "yzx"); face(0)
  move("front")                                 -- into the pipe column
  goTo(PIPE_DX, RISE, qz)
  put("up", "gold")                             -- top piece (skipped if it exists)
  while pos.y > 0 do move("down"); put("up", "gold") end
  face(0); back()
  put("front", "wood")

  say("placing the HV cable")                   -- bottom-up, from behind the column
  goTo(pos.x, 1, qz - 1)
  goTo(0, 1, qz - 1)
  for y = 1, RISE do
    goTo(0, y, qz - 1); face(0)
    put("front", "hv")
  end

  say("placing the generator")                  -- last, from above, onto the cable
  goTo(side, RISE, qz - 1)
  goTo(side, RISE + 2, qz - 1)
  goTo(0, RISE + 2, qz - 1)
  goTo(0, RISE + 2, qz)
  put("down", "gen")
  local ok, d = turtle.inspectDown()
  local facing = ok and type(d.state) == "table" and d.state.facing or nil
  if facing == nil then
    warn("could not read which way the generator faces - check it by eye")
  elseif facing ~= "down" then
    warn("generator faces " .. tostring(facing) .. ", not down")
  end
  goTo(0, RISE + 2, qz - 1)
  goTo(side, RISE + 2, qz - 1)
  goTo(side, PARK.y, qz - 1)
end

local function build()
  if not KINETIC then fail("no kinetic augment found on this turtle") end
  placeMarks()
  bindAndPlaceQuarry(KINETIC)
  hookUp()
  park()
  dumpJunk(true)                                -- junk + leftover coal blocks
end

---------------------------------------------------------------- teardown
local function teardown()
  local qz = -1

  say("removing the HV cable and generator")    -- power goes first
  face(0)
  take("front", "hv")
  for y = 2, RISE do
    goTo(0, y, qz - 1); face(0)
    take("front", "hv")
  end
  face(0); move("front")                        -- into the empty cable column
  take("up", "gen")
  goTo(0, 1, qz)
  goTo(0, 1, qz - 1)

  say("removing the output pipes")
  goTo(PIPE_DX, 1, qz - 1)
  goTo(PIPE_DX, 0, qz - 1); face(0)
  take("front", "wood")
  move("front")
  for i = 1, RISE do                            -- the piece at RISE+1 stays: it
    take("up", "gold")                          -- becomes part of the gold line
    if i < RISE then move("up") end
  end
  goTo(PIPE_DX, 0, qz)
  goTo(PIPE_DX, 0, qz - 1)

  say("removing the quarry and fixer")
  goTo(0, 0, qz - 1); face(0)
  take("front", "quarry")
  goTo(FIXER_DX, 0, qz - 1); face(0)
  take("front", "fixer")
  park()
end

---------------------------------------------------------------- extend
-- lay both lines forward from z=-1 to z=STEP-2, zig-zagging underneath them,
-- then drop to the next plot's parking spot and make that the new origin
local function extend()
  say("extending the lines by " .. STEP)
  local cols = { { 0, "glass" }, { PIPE_DX, "gold" } }
  goTo(0, RISE, PARK.z)
  for z = -1, STEP - 2 do
    local a, b = cols[1], cols[2]
    if pos.x ~= a[1] then a, b = b, a end
    goTo(a[1], RISE, z); put("up", a[2])
    goTo(b[1], RISE, z); put("up", b[2])
  end
  goTo(PARK.x, PARK.y, PARK.z + STEP, "xyz")
  face(0)
  pos.z = pos.z - STEP                          -- new plot, new origin
end

---------------------------------------------------------------- main
local STEPS = {
  build    = { build },
  teardown = { teardown },
  extend   = { extend },
  advance  = { teardown, extend },
}

local function main()
  if not STEPS[MODE] then
    say("usage: quarry build | teardown | extend | advance")
    return
  end
  KINETIC = findKinetic()
  if KINETIC then PICK = (KINETIC == "left") and "right" or "left" end
  say("== quarry " .. MODE .. "  size=" .. SIZE .. " step=" .. STEP .. " rise=" .. RISE)
  say("kinetic: " .. tostring(KINETIC) .. "   digging with: " .. tostring(PICK or "any"))
  preflight(MODE)
  if CONFIRM then
    say("Turtle must be in the parking spot (1 behind,")
    say("1 above the quarry cell), facing the area.")
    write("Start? [y/N] ")
    local a = read()
    if not (a and a:lower():sub(1, 1) == "y") then say("cancelled"); return end
  end
  for _, step in ipairs(STEPS[MODE]) do step() end
  dumpJunk(false)
  turtle.select(1)
  say("")
  say("DONE (" .. MODE .. "). Turtle is in the parking spot.")
  for _, w in ipairs(warnings) do say("WARNING: " .. w) end
end

local ok, err = pcall(main)
if not ok then
  print("")
  print("STOPPED: " .. tostring(err))
end