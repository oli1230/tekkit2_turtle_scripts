-- quarry_bind_test.lua  (run on a TURTLE)
--
-- Question: can a turtle bind a quarry to a land-mark area the way a player does?
-- BuildCraft binds when a quarry is PLACED next to an activated land mark, on an
-- outside corner of the marked rectangle. A player "right-clicks the quarry on the
-- land mark"; a turtle's place() is a simulated right-click, so we try it.
--
-- SETUP (do this by hand first)
--   1. Put a quarry in the turtle (any slot). Everything else may be in other slots.
--   2. Set up 4 land marks forming a rectangle and ACTIVATE them (right-click)
--      so the laser lines show. Tip: activate the one you will place next to last.
--   3. Stand the turtle so that, depending on the mode:
--        place    : the block IN FRONT is EMPTY, touches a land mark, and is
--                   outside the rectangle (an outside corner). This is the main test.
--        click    : the block IN FRONT IS the land mark. (Right-click the mark
--                   with the quarry in hand; the quarry will probably not place.)
--        activate : the block IN FRONT IS an unactivated land mark. Right-clicks it
--                   with a non-quarry item (see ACTIVATE_ITEM) to see if a turtle
--                   can activate marks.
--
-- RUN:  quarry_bind_test place      (default)
--       quarry_bind_test click
--       quarry_bind_test activate
--
-- It prints what happened and saves quarry_bind_output.txt. Then LOOK at the world:
--   * did the other land marks pop off / did striped laser lines appear?
--   * after you give the quarry power, does it build a frame of the marked size
--     (not the default size)?
-- and tell me.

---------------------------------------------------------------- CONFIG
local MODE         = ({ ... })[1] or "place"
local ACTIVATE_ITEM = nil   -- item name substring to click with in 'activate' mode
                            -- (nil = use the first non-quarry item the turtle holds)
local WIDTH        = (term and term.getSize and term.getSize()) or 39
local CONFIRM      = true   -- ask before doing the action

---------------------------------------------------------------- output
local f = fs.open("quarry_bind_output.txt", "w")
local function emit(line) print(line); f.writeLine(line); if f.flush then f.flush() end end
local function out(s)
  for raw in (tostring(s) .. "\n"):gmatch("(.-)\n") do
    local line = raw
    while #line > WIDTH do emit(line:sub(1, WIDTH)); line = "  " .. line:sub(WIDTH + 1) end
    emit(line)
  end
end
local function fmt(v)
  if type(v) ~= "table" then return tostring(v) end
  local parts = {}
  for k, x in pairs(v) do
    if type(x) == "table" then
      local inner = {}
      for k2, x2 in pairs(x) do inner[#inner + 1] = tostring(k2) .. "=" .. tostring(x2) end
      table.sort(inner)
      parts[#parts + 1] = tostring(k) .. "={" .. table.concat(inner, ",") .. "}"
    else
      parts[#parts + 1] = tostring(k) .. "=" .. tostring(x)
    end
  end
  table.sort(parts)
  return "{" .. table.concat(parts, ", ") .. "}"
end
local function done(code)
  out(""); out("RESULT: " .. code)
  f.close(); print(""); print("Saved: quarry_bind_output.txt")
end

---------------------------------------------------------------- helpers
local function findSlot(match, invert)
  for i = 1, 16 do
    if turtle.getItemCount(i) > 0 then
      local ok, d = pcall(turtle.getItemDetail, i)
      local name = (ok and d and tostring(d.name) or ""):lower()
      local hit = name:find(match, 1, true) ~= nil
      if hit ~= (invert or false) then return i, name end
    end
  end
end

local function describeFront(label)
  local ok, d = turtle.inspect()
  out(label .. ": " .. (ok and fmt(d) or "air / nothing"))
  return ok, d
end

local function peripheralFront()
  -- A quarry might expose a peripheral; check all sides cheaply.
  local seen = {}
  for _, s in ipairs({ "front", "back", "left", "right", "top", "bottom" }) do
    local t = peripheral.getType(s)
    if t then seen[#seen + 1] = s .. "=" .. tostring(t) end
  end
  return #seen > 0 and table.concat(seen, " ") or "none"
end

local function ask(prompt)
  if not CONFIRM then return true end
  write(prompt .. " [y/N] ")
  local a = read()
  return a and a:lower():sub(1, 1) == "y"
end

---------------------------------------------------------------- run
out("== quarry_bind_test  mode=" .. MODE)
out("peripherals around turtle: " .. peripheralFront())

local qslot, qname = findSlot("quarry")
if MODE ~= "activate" then
  if not qslot then return done("NO_QUARRY - no item with 'quarry' in its name in the inventory") end
  local d = turtle.getItemDetail(qslot)
  out("quarry in slot " .. qslot .. ": " .. fmt(d))
end

local beforeOk, beforeInfo = describeFront("front before")

if MODE == "place" then
  if beforeOk then return done("FRONT_NOT_EMPTY - the block in front must be empty (an outside corner next to a land mark)") end
  if not ask("Place the quarry in front now?") then return done("CANCELLED") end
  turtle.select(qslot)
  local ok, reason = turtle.place()
  out("turtle.place() -> " .. tostring(ok) .. (reason and (" : " .. tostring(reason)) or ""))
  sleep(2)
  describeFront("front after")
  out("peripherals now: " .. peripheralFront())
  out("quarry left in slot: " .. turtle.getItemCount(qslot))
  if not ok then return done("PLACE_FAILED - see reason above") end
  out("")
  out("NOW LOOK AT THE WORLD:")
  out(" - did the other land marks pop off?")
  out(" - striped laser lines around the area?")
  out(" - power it: is the frame the marked size?")
  return done("PLACED - tell me what you see")

elseif MODE == "click" then
  if not beforeOk then return done("FRONT_EMPTY - the block in front must be the land mark") end
  if not ask("Right-click the block in front with the quarry?") then return done("CANCELLED") end
  turtle.select(qslot)
  local ok, reason = turtle.place()
  out("turtle.place() -> " .. tostring(ok) .. (reason and (" : " .. tostring(reason)) or ""))
  sleep(2)
  describeFront("front after")
  out("quarry left in slot: " .. turtle.getItemCount(qslot))
  out("")
  out("LOOK: did anything change on the land mark")
  out("(lasers on/off, marks popped, chat message)?")
  return done(ok and "CLICK_ACCEPTED - tell me what changed" or "CLICK_REJECTED - see reason above")

elseif MODE == "activate" then
  if not beforeOk then return done("FRONT_EMPTY - the block in front must be a land mark") end
  local slot, name
  if ACTIVATE_ITEM then slot, name = findSlot(ACTIVATE_ITEM)
  else
    -- first non-quarry item
    for i = 1, 16 do
      if turtle.getItemCount(i) > 0 and i ~= qslot then slot = i; break end
    end
  end
  if not slot then
    out("no spare item to click with; trying with the empty selected slot")
    slot = 1
  end
  out("clicking with slot " .. slot .. ": " .. fmt(turtle.getItemDetail(slot) or "empty"))
  if not ask("Right-click the land mark in front?") then return done("CANCELLED") end
  turtle.select(slot)
  local before = turtle.getItemCount(slot)
  local ok, reason = turtle.place()
  out("turtle.place() -> " .. tostring(ok) .. (reason and (" : " .. tostring(reason)) or ""))
  out("item count " .. before .. " -> " .. turtle.getItemCount(slot))
  sleep(2)
  describeFront("front after")
  out("")
  out("LOOK: did the land mark activate (laser lines)?")
  return done(ok and "CLICK_ACCEPTED - tell me if it activated" or "CLICK_REJECTED - see reason above")
else
  return done("UNKNOWN_MODE - use place, click, or activate")
end