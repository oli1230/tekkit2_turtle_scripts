-- imbue.lua  -  Ars Nouveau Source Gem runner for CC:Tweaked turtles
--
-- What it does:
--   1. Waits at home for a redstone signal (your lever, any side).
--   2. Pulls amethyst from the ProjectE Energy Condenser ABOVE it.
--   3. Drives the route and drops a stack into each hopper.
--   4. Every CYCLE_TIME seconds, drives the route again and pulls the
--      finished Source Gems out of each Imbuement Chamber, then stashes
--      them in the chest BELOW home.
--   5. Works out how many laps are needed (one gem per chamber per lap),
--      stops after that many, then waits for the lever to be flipped off
--      and on again.
--
-- Usage:
--   imbue        -> normal operation
--   imbue test   -> walks the route once, stopping at each chamber, no items
--
-- Save as "startup.lua" if you want it to start automatically when the
-- chunk loads. Keep the area chunkloaded (FTB Chunks) while it runs.

------------------------------------------------------------------------
-- CONFIG
------------------------------------------------------------------------

-- The route, starting from home in the direction the turtle normally faces.
-- Tokens:
--   "F"  forward one block      "U" up one block      "D" down one block
--   "L"  turn left              "R" turn right
--   "CL" chamber on the LEFT    "CR" chamber on the RIGHT
--   "CF" chamber straight AHEAD
--
-- A chamber stop assumes:
--   * the turtle is level with the Imbuement Chamber, right next to it
--   * the hopper is directly on top of that chamber
--   * the block above the turtle is free (it goes up 1 to reach the hopper)
-- You can stack stops at one spot, e.g. "CL","CR" for chambers on both sides.
-- The turtle returns home by retracing the route backwards.
--
-- Convention: after every turn, the turtle steps forward once to reach
-- the first chamber of that row. If a chamber is already beside it right
-- after a turn, delete the "F" just before that row's first "CR".
local ROUTE = {
  "L", "L",                         -- turtle's front faces away from the
                                    -- setup, so turn around first
  "F", "R",                         -- leave home, face the setup

  "F","CR", "F","CR", "F","CR",     -- row 1: 3 chambers on the right

  "L",                              -- row 2: 6 chambers on the right
  "CR", "F","CR", "F","CR",         -- (first one is beside it right after
  "F","CR", "F","CR", "F","CR",     --  the turn, so no step first)
  "F",                              -- one more step before turning around

  "L", "F", "L",                    -- turn around, shifting one block
                                    -- across the 2-wide lane
  "F","CR", "F","CR",               -- row 3: last 4 chambers on the right
  "F","CR", "F","CR",
}

local INPUT_ITEM     = "minecraft:amethyst_shard"
local OUTPUT_ITEM    = "ars_nouveau:source_gem"
local PER_HOPPER     = 10     -- amethyst per hopper
local CYCLE_TIME     = 52     -- seconds between collection laps (50s craft + margin)
local FUEL_MATCH     = "charcoal"  -- any item whose id contains this is used as fuel

------------------------------------------------------------------------
-- HELPERS
------------------------------------------------------------------------

local function log(fmt, ...)
  print(string.format(fmt, ...))
end

local function countItem(name)
  local n = 0
  for s = 1, 16 do
    local d = turtle.getItemDetail(s)
    if d and d.name == name then n = n + d.count end
  end
  return n
end

local function freeSlots()
  local n = 0
  for s = 1, 16 do
    if turtle.getItemCount(s) == 0 then n = n + 1 end
  end
  return n
end

-- Drop up to `count` of `name` using dropFn (turtle.drop / dropDown / dropUp).
-- Returns how many actually left the turtle.
local function dropItem(name, count, dropFn)
  local moved = 0
  for s = 1, 16 do
    if moved >= count then break end
    local d = turtle.getItemDetail(s)
    if d and d.name == name then
      turtle.select(s)
      local before = turtle.getItemCount(s)
      dropFn(math.min(count - moved, before))
      moved = moved + (before - turtle.getItemCount(s))
    end
  end
  turtle.select(1)
  return moved
end

------------------------------------------------------------------------
-- FUEL
------------------------------------------------------------------------

local function refuelOnce()
  for s = 1, 16 do
    local d = turtle.getItemDetail(s)
    if d and d.name:find(FUEL_MATCH) then
      turtle.select(s)
      if turtle.refuel(1) then
        turtle.select(1)
        return true
      end
    end
  end
  turtle.select(1)
  return false
end

-- Make sure we have at least `needed` fuel before leaving home.
-- If we run out of charcoal, wait for the player to add more.
local function ensureFuel(needed)
  if turtle.getFuelLevel() == "unlimited" then return end
  if needed > turtle.getFuelLimit() then
    error("Route needs more fuel than this turtle can hold!")
  end
  while turtle.getFuelLevel() < needed do
    if not refuelOnce() then
      log("Out of fuel! Need %d, have %d.", needed, turtle.getFuelLevel())
      log("Put charcoal blocks in my inventory...")
      os.pullEvent("turtle_inventory")
    end
  end
end

------------------------------------------------------------------------
-- MOVEMENT (never digs - it won't break your build)
------------------------------------------------------------------------

local function move(fn, attackFn, what)
  local warned = false
  while not fn() do
    if turtle.getFuelLevel() ~= "unlimited" and turtle.getFuelLevel() == 0 then
      if not refuelOnce() then
        log("Stranded with no fuel. Add charcoal blocks.")
        os.pullEvent("turtle_inventory")
      end
    else
      if attackFn then attackFn() end   -- hit any mob in the way
      if not warned then
        log("Blocked moving %s, retrying...", what)
        warned = true
      end
      sleep(0.5)
    end
  end
end

local function forward() move(turtle.forward, turtle.attack, "forward") end
local function back()    move(turtle.back, nil, "back") end
local function up()      move(turtle.up, turtle.attackUp, "up") end
local function down()    move(turtle.down, turtle.attackDown, "down") end

local function face(side)
  if side == "L" then turtle.turnLeft() elseif side == "R" then turtle.turnRight() end
end

local function unface(side)
  if side == "L" then turtle.turnRight() elseif side == "R" then turtle.turnLeft() end
end

------------------------------------------------------------------------
-- ROUTE INFO
------------------------------------------------------------------------

local function routeStats()
  local moves, stops = 0, 0
  for _, t in ipairs(ROUTE) do
    if t == "F" or t == "U" or t == "D" then moves = moves + 1
    elseif t:sub(1, 1) == "C" then stops = stops + 1 end
  end
  return moves, stops
end

local MOVES, STOPS = routeStats()

------------------------------------------------------------------------
-- CHAMBER ACTIONS
------------------------------------------------------------------------

-- Turtle is facing the chamber. Go up one, drop a stack into the hopper.
local function fillHopper()
  up()
  local placed = dropItem(INPUT_ITEM, PER_HOPPER, turtle.drop)
  down()
  return placed
end

-- Turtle is facing the chamber. Take the gem if it's finished.
local function collectGem()
  -- Peek first, so we never pull out amethyst that is still processing.
  local inv = peripheral.wrap("front")
  if inv and inv.list then
    local ok, items = pcall(inv.list)
    if ok and items then
      local ready = false
      for _, it in pairs(items) do
        if it.name == OUTPUT_ITEM then ready = true end
      end
      if not ready then return 0 end
    end
  end

  local gemsBefore = countItem(OUTPUT_ITEM)
  local inBefore   = countItem(INPUT_ITEM)
  turtle.suck()

  -- Safety net: if we grabbed unfinished amethyst, put it back.
  local grabbed = countItem(INPUT_ITEM) - inBefore
  if grabbed > 0 then dropItem(INPUT_ITEM, grabbed, turtle.drop) end

  return countItem(OUTPUT_ITEM) - gemsBefore
end

------------------------------------------------------------------------
-- ONE LAP: out along the route, then back home
-- mode = "fill" | "collect" | "test"
-- returns: amount (placed or collected), clock time when outbound finished,
--          and (fill mode) the most amethyst put into any single hopper
------------------------------------------------------------------------

local function runLap(mode)
  local history, amount, stopNo, maxPer = {}, 0, 0, 0

  for _, t in ipairs(ROUTE) do
    if t == "F" then forward(); history[#history + 1] = "F"
    elseif t == "U" then up(); history[#history + 1] = "U"
    elseif t == "D" then down(); history[#history + 1] = "D"
    elseif t == "L" then turtle.turnLeft(); history[#history + 1] = "L"
    elseif t == "R" then turtle.turnRight(); history[#history + 1] = "R"
    elseif t:sub(1, 1) == "C" then
      stopNo = stopNo + 1
      local side = t:sub(2, 2)
      face(side)
      if mode == "fill" then
        local n = fillHopper()
        amount = amount + n
        if n > maxPer then maxPer = n end
      elseif mode == "collect" then
        amount = amount + collectGem()
      else
        log("Stop %d of %d", stopNo, STOPS)
        sleep(0.5)
      end
      unface(side)
    else
      error("Unknown route token: " .. tostring(t))
    end
  end

  local outboundDone = os.clock()

  -- Retrace the route backwards to get home, ending in the original facing.
  for i = #history, 1, -1 do
    local m = history[i]
    if m == "F" then back()
    elseif m == "U" then down()
    elseif m == "D" then up()
    elseif m == "L" then turtle.turnRight()
    elseif m == "R" then turtle.turnLeft() end
  end

  return amount, outboundDone, maxPer
end

------------------------------------------------------------------------
-- HOME ACTIONS
------------------------------------------------------------------------

local function stashGems()
  local n = countItem(OUTPUT_ITEM)
  if n == 0 then return end
  local moved = dropItem(OUTPUT_ITEM, n, turtle.dropDown)
  if moved < n then
    log("Chest below is full! %d gems still in turtle.", n - moved)
  end
end

local function loadAmethyst(needed)
  while countItem(INPUT_ITEM) < needed and freeSlots() > 1 do  -- keep a slot spare
    local want = math.min(64, needed - countItem(INPUT_ITEM))
    if not turtle.suckUp(want) then break end
  end
  return countItem(INPUT_ITEM)
end

local function anySignal()
  for _, s in ipairs(redstone.getSides()) do
    if redstone.getInput(s) then return true end
  end
  return false
end

------------------------------------------------------------------------
-- JOBS
------------------------------------------------------------------------

local function runJob()
  local needed = STOPS * PER_HOPPER
  local have = loadAmethyst(needed)
  if have == 0 then
    log("No amethyst in the condenser. Skipping.")
    return
  end
  if have < needed then
    log("Only got %d/%d amethyst, filling what I can.", have, needed)
  end

  -- Fill lap: every move twice (there and back) + up/down at each stop.
  ensureFuel(MOVES * 2 + STOPS * 2)
  log("Filling %d hoppers...", STOPS)
  local placed, fillDone, maxPer = runLap("fill")
  if placed == 0 then return end

  -- Each chamber makes one gem per lap, so the fullest hopper decides
  -- how many laps we need. One extra cleanup lap runs only if gems
  -- were missed (e.g. a chamber was slow).
  local lapsNeeded = maxPer
  log("Placed %d amethyst. %d collection laps needed.", placed, lapsNeeded)

  local collected, lap = 0, 0
  while lap < lapsNeeded + 1 do
    if lap == lapsNeeded then
      if collected >= placed then break end
      log("Missing %d gems, doing one cleanup lap.", placed - collected)
    end
    lap = lap + 1
    local startAt = fillDone + lap * CYCLE_TIME
    local wait = startAt - os.clock()
    if wait > 0 then sleep(wait) end

    ensureFuel(MOVES * 2)
    local lapStart = os.clock()
    local got = runLap("collect")
    stashGems()

    collected = collected + got
    log("Lap %d/%d: +%d gems (%d/%d)", lap, lapsNeeded, got, collected, placed)

    if os.clock() - lapStart > CYCLE_TIME then
      log("Warning: lap took longer than CYCLE_TIME. Raise CYCLE_TIME.")
    end
  end

  local leftover = countItem(INPUT_ITEM)
  if leftover > 0 then
    log("%d amethyst left in turtle (will be used next run).", leftover)
  end
  log("Done! %d Source Gems stashed.", collected)
end

------------------------------------------------------------------------
-- MAIN
------------------------------------------------------------------------

local args = { ... }
log("Route: %d moves, %d chambers.", MOVES, STOPS)

if args[1] == "test" then
  ensureFuel(MOVES * 2)
  runLap("test")
  log("Test lap finished. Am I back home facing the right way?")
  return
end

while true do
  log("Waiting for lever...")
  while not anySignal() do os.pullEvent("redstone") end

  runJob()

  if anySignal() then
    log("Flip the lever off to arm for the next run.")
    while anySignal() do os.pullEvent("redstone") end
  end
end