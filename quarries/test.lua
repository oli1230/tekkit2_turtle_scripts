-- quarry_bind_test.lua  (run on a TURTLE)
--
-- Question: can a turtle bind a quarry to a land-mark area the way a player does?
-- A player holds the quarry and RIGHT-CLICKS the land mark in front of him.
-- A turtle's place() is a simulated right-click, so we try exactly that.
--
-- SETUP (do this by hand first)
--   1. Put a quarry in the turtle (any slot).
--   2. Set up your land marks as you normally would for the area you want
--      (activate them the usual way).
--   3. Stand the turtle FACING the land mark you would normally click.
--
-- RUN:  quarry_bind_test            (= auto: if the mark is directly in front, step
--                                    back ONE block, then place the quarry in the
--                                    gap, right against the mark. Needs a free block
--                                    behind the turtle.)
--       quarry_bind_test use        (right-click the mark with the quarry through a Plethora
--                                    kinetic augment's use(); then optionally step back
--                                    and place. Needs the augment on the turtle.)
--       quarry_bind_test click      (right-click the mark itself; known to be
--                                    rejected: place() cannot target an occupied block)
--       quarry_bind_test place      (place the quarry on an EMPTY block in front,
--                                    next to a mark on an outside corner)
--       quarry_bind_test activate   (right-click an unactivated mark with a
--                                    non-quarry item: can a turtle activate marks?)
--
-- It prints what happened (including the land mark's state before/after and any
-- methods the turtle can call on it) and saves quarry_bind_output.txt. Then LOOK
-- at the world and tell me:
--   * did the other land marks pop off / did striped laser lines appear?
--   * after you give the quarry power, does it build a frame of the marked size
--     (not the default size)?

---------------------------------------------------------------- CONFIG
local MODE         = ({ ... })[1] or "auto"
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

local function listFrontMethods()
  local t = peripheral.getType("front")
  if not t then out("front peripheral: none"); return end
  out("front peripheral: " .. tostring(t))
  local ok, m = pcall(peripheral.getMethods, "front")
  if ok and type(m) == "table" then
    table.sort(m)
    out("methods: " .. table.concat(m, " "))
  end
end

local function stateOf(d)
  if type(d) ~= "table" then return "none" end
  return tostring(d.name) .. " " .. fmt(d.state or {}) .. " meta=" .. tostring(d.metadata)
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
listFrontMethods()

local function placeAndReport()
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
end

local function stepBackAndPlace()
  if not ask("Step back 1 block, then place the quarry in the gap?") then return done("CANCELLED") end
  -- fuel first: an unfuelled turtle cannot move and says "Out of fuel"
  local fuel = turtle.getFuelLevel()
  out("fuel level: " .. tostring(fuel))
  if fuel ~= "unlimited" and fuel < 1 then
    out("out of fuel - trying to burn fuel items from the inventory")
    for i = 1, 16 do
      if i ~= qslot and turtle.getItemCount(i) > 0 then
        turtle.select(i)
        local before = turtle.getFuelLevel()
        if turtle.refuel(1) then
          out("refuelled from slot " .. i .. ": " .. tostring(before) .. " -> " .. tostring(turtle.getFuelLevel()))
          break
        end
      end
    end
    fuel = turtle.getFuelLevel()
    if fuel ~= "unlimited" and fuel < 1 then
      return done("NO_FUEL - put coal/charcoal/etc. in any slot (not the quarry) and rerun")
    end
  end
  local moved, why = turtle.back()
  out("turtle.back() -> " .. tostring(moved) .. (why and (" : " .. tostring(why)) or ""))
  if not moved then
    local r = tostring(why):lower()
    if r:find("fuel", 1, true) then return done("NO_FUEL - " .. tostring(why)) end
    return done("CANNOT_STEP_BACK - " .. tostring(why))
  end
  local nowOk, nowInfo = describeFront("front now (should be empty)")
  if nowOk then return done("FRONT_NOT_EMPTY_AFTER_STEP - unexpected block in the gap") end
  return placeAndReport()
end

if MODE == "auto" then
  if beforeOk then
    local name = tostring(beforeInfo and beforeInfo.name or ""):lower()
    if not name:find("marker", 1, true) then
      return done("FRONT_NOT_MARK - the block in front is " .. name .. ", expected a land mark")
    end
    return stepBackAndPlace()
  else
    if not ask("Front is empty. Place the quarry in front now?") then return done("CANCELLED") end
    return placeAndReport()
  end

elseif MODE == "use" then
  -- Right-click the mark with the held quarry via the Plethora KINETIC AUGMENT
  -- (a turtle upgrade whose use() = right-click with the selected item).
  if not beforeOk then return done("FRONT_EMPTY - face the land mark first") end
  local ksides = {}
  for _, side in ipairs({ "left", "right", "top", "bottom", "back" }) do
    local okm, m = pcall(peripheral.getMethods, side)
    if okm and type(m) == "table" then
      local has = {}
      for _, n in ipairs(m) do has[n] = true end
      if has.use and has.swing then ksides[#ksides + 1] = side end
    end
  end
  if #ksides == 0 then
    return done("NO_KINETIC - no peripheral with use()+swing() on this turtle. Equip a Plethora kinetic augment (see notes).")
  end
  local ks = ksides[1]
  out("kinetic augment on side: " .. ks .. " (" .. tostring(peripheral.getType(ks)) .. ")")
  local function item(slot)
    local ok1, d = pcall(turtle.getItemDetail, slot, true)
    if not ok1 or not d then d = turtle.getItemDetail(slot) end
    return d
  end
  local itemBefore = item(qslot)
  out("quarry item before: " .. fmt(itemBefore))
  if not ask("Right-click the mark with the quarry via use()?") then return done("CANCELLED") end
  turtle.select(qslot)
  local ok, res = pcall(peripheral.call, ks, "use")
  out("use() -> " .. tostring(ok) .. " : " .. tostring(res))
  sleep(2)
  local afterOk, afterInfo = describeFront("front after")
  out("mark state changed: " .. tostring(stateOf(beforeInfo) ~= stateOf(afterInfo)))
  local itemAfter = item(qslot)
  out("quarry item after: " .. fmt(itemAfter))
  out("quarry item changed: " .. tostring(fmt(itemBefore) ~= fmt(itemAfter)))
  out("quarry count: " .. tostring(turtle.getItemCount(qslot)))
  out("")
  out("LOOK: any chat message, lasers, change on the mark?")
  if ok and ask("Now step back and place the quarry (the 2nd step)?") then
    return stepBackAndPlace()
  end
  return done(ok and "USE_CALLED - tell me what changed" or "USE_FAILED - see above")

elseif MODE == "place" then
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
  local afterOk, afterInfo = describeFront("front after")
  out("state changed: " .. tostring(stateOf(beforeInfo) ~= stateOf(afterInfo)))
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
  return done("UNKNOWN_MODE - use auto, use, place, click, or activate")
end