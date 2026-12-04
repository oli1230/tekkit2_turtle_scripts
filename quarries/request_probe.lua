-- request_probe.lua  v3  (run on a TURTLE next to a Request Logistics Pipe)
--
-- What we know so far:
--   * the turtle can wrap the pipe (LogisticsPipes:Request)
--   * getAvailableItems() returns "Pair" objects:
--         entry.getValue1() = ItemIdentifier object, entry.getValue2() = count
--   * makeRequest accepts (ItemIdentifier, Double[, Boolean]) or an ItemIdentifierStack
--   * earlier attempts all failed with "No such method"
-- This version:
--   1. reads item names through the identifier (getValue1().getIdName() etc.)
--   2. prints what the identifier object can do
--   3. tests whether the pipe accepts an identifier passed back to it, using the
--      harmless getItemAmount(identifier) call
--   4. then tries makeRequest(identifier, n) and watches the turtle inventory
--
-- Run with NO arguments:  request_probe      (or: request_probe iron 8)
-- Output wraps to the terminal width; full copy in request_probe_output.txt

---------------------------------------------------------------- CONFIG
local args = { ... }
if args[1] and args[1]:sub(1, 1) == ">" then args = {} end
local WANTED      = (args[1] or "redstone"):lower()
local AMOUNT      = tonumber(args[2]) or 4
local WAIT        = 15
local SCAN_LIMIT  = 400
local WIDTH       = (term and term.getSize and term.getSize()) or 39
local FORCE_SIDE  = nil

---------------------------------------------------------------- output
local f = fs.open("request_probe_output.txt", "w")
local function emit(line) print(line); f.writeLine(line); if f.flush then f.flush() end end
local function out(s)
  for raw in (tostring(s) .. "\n"):gmatch("(.-)\n") do
    local line = raw
    while #line > WIDTH do emit(line:sub(1, WIDTH)); line = "  " .. line:sub(WIDTH + 1) end
    emit(line)
  end
end
local function fmt(v, limit)
  limit = limit or 160
  local s
  if type(v) == "table" then
    local keys = {}
    for k, x in pairs(v) do keys[#keys + 1] = tostring(k) .. ":" .. type(x) end
    table.sort(keys)
    s = "table{" .. table.concat(keys, ",") .. "}"
  else
    s = tostring(v)
  end
  s = s:gsub("%s+", " ")
  if #s > limit then s = s:sub(1, limit) .. "..." end
  return s
end
local function finish(code, msg)
  out(""); out("VERDICT: " .. code); out(msg)
  f.close(); print(""); print("Full copy: request_probe_output.txt")
end

---------------------------------------------------------------- helpers
local function snapshot()
  local s = {}
  for i = 1, 16 do s[i] = turtle.getItemCount(i) end
  return s
end
local function waitForItems(before, seconds)
  local t0 = os.clock()
  repeat
    local now = snapshot()
    for i = 1, 16 do
      if now[i] > before[i] then
        local ok, d = pcall(turtle.getItemDetail, i)
        return i, now[i] - before[i], (ok and d and tostring(d.name)) or "?"
      end
    end
    sleep(0.5)
  until os.clock() - t0 >= seconds
end

local function call0(obj, key)
  if type(obj) ~= "table" or type(obj[key]) ~= "function" then return false, "no " .. key end
  local ok, r = pcall(obj[key])
  if not ok then ok, r = pcall(obj[key], obj) end
  return ok, r
end

local function safeGetters(obj)
  local names = {}
  if type(obj) ~= "table" then return names end
  for k, v in pairs(obj) do
    if type(v) == "function" and type(k) == "string" then
      local l = k:lower()
      if l:sub(1, 3) == "get" or l:sub(1, 2) == "is" or l:sub(1, 3) == "has" then names[#names + 1] = k end
    end
  end
  table.sort(names)
  return names
end

---------------------------------------------------------------- 1. the pipe
out("== request_probe v3  wanted=" .. WANTED .. "  n=" .. AMOUNT)
local side = FORCE_SIDE
if not side then
  for _, s in ipairs({ "front", "back", "left", "right", "top", "bottom" }) do
    local t = peripheral.getType(s)
    if t and (tostring(t):lower():find("logistic") or tostring(t):lower():find("request")) then side = s; break end
  end
end
if not side then return finish("NO_PERIPHERAL", "no Logistics Pipes peripheral next to the turtle.") end
local p = peripheral.wrap(side)
out("pipe on side: " .. side)

---------------------------------------------------------------- 2. items
local ok, list = pcall(p.getAvailableItems)
if not ok or type(list) ~= "table" then return finish("NO_ITEMS", "getAvailableItems -> " .. fmt(list)) end
local entries = {}
for _, v in pairs(list) do entries[#entries + 1] = v end
out("entries: " .. #entries)
if #entries == 0 then return finish("NO_ITEMS", "network reports no items (power? provider?)") end

local function idOf(e) local o, r = call0(e, "getValue1"); return o and r or nil end
local function countOf(e) local o, r = call0(e, "getValue2"); return o and r or nil end

local id1 = idOf(entries[1])
if type(id1) ~= "table" then
  return finish("UNEXPECTED_SHAPE", "entry.getValue1() is " .. type(id1) .. ", expected an object. fields: " .. fmt(entries[1]))
end

out("")
out("-- identifier object (entry 1)")
local idGetters = safeGetters(id1)
for _, g in ipairs(idGetters) do
  local o, r = call0(id1, g)
  out("  " .. g .. "() -> " .. (o and fmt(r, 70) or ("ERR " .. fmt(r, 70))))
end
out("  count (getValue2) -> " .. tostring(countOf(entries[1])))

-- Which identifier getters look like names?
local nameGetters = {}
for _, g in ipairs(idGetters) do
  local l = g:lower()
  if l:find("name") then nameGetters[#nameGetters + 1] = g end
end
if #nameGetters == 0 then nameGetters = idGetters end

---------------------------------------------------------------- 3. find the wanted item
local match, matchName, scanned = nil, nil, 0
local sample = {}
for _, e in ipairs(entries) do
  if scanned >= SCAN_LIMIT then break end
  scanned = scanned + 1
  local id = idOf(e)
  if type(id) == "table" then
    for _, g in ipairs(nameGetters) do
      local o, r = call0(id, g)
      if o and r ~= nil then
        local s = tostring(r)
        if #sample < 12 then sample[#sample + 1] = s end
        if s:lower():find(WANTED, 1, true) then match, matchName = e, s; break end
      end
    end
  end
  if match then break end
end
out("")
out("scanned " .. scanned .. " items")
if match then
  out("match: " .. matchName .. "  (have " .. tostring(countOf(match)) .. ")")
else
  out("NO match for '" .. WANTED .. "'. first names seen:")
  for _, s in ipairs(sample) do out("  " .. s) end
  match = entries[1]
  out("falling back to entry 1")
end
local id = idOf(match)

---------------------------------------------------------------- 4. is a passed-back object recognised?
out("")
out("-- object passing test (read-only)")
local passOk = false
do
  local o, r = pcall(p.getItemAmount, id)
  out("getItemAmount(identifier) -> " .. (o and ("ok " .. fmt(r, 80)) or ("ERR " .. fmt(r, 220))))
  passOk = o
  local o2, r2 = pcall(p.getItemAmount, match)
  out("getItemAmount(pair entry) -> " .. (o2 and ("ok " .. fmt(r2, 80)) or ("ERR " .. fmt(r2, 140))))
end
out(passOk and "=> the pipe DOES recognise passed-back identifiers"
            or "=> the pipe does NOT recognise the identifier object we pass")

---------------------------------------------------------------- 5. request
out("")
out("-- makeRequest")
local tries = {
  { "makeRequest(identifier, n)", { id, AMOUNT }, 2 },
  { "makeRequest(identifier, n, false)", { id, AMOUNT, false }, 3 },
  { "makeRequest(identifier, n, true)", { id, AMOUNT, true }, 3 },
}
local anyOk = false
for i, t in ipairs(tries) do
  local before = snapshot()
  local o, r = pcall(p.makeRequest, (table.unpack or unpack)(t[2], 1, t[3]))
  out(t[1])
  out("  -> " .. (o and ("ok " .. fmt(r, 200)) or ("ERR " .. fmt(r, i == 1 and 600 or 160))))
  if o then
    anyOk = true
    local slot, delta, name = waitForItems(before, WAIT)
    if slot then
      out(string.format("  ARRIVED slot %d: +%d %s", slot, delta, name))
      return finish("SUCCESS", "winning call: " .. t[1])
    end
    out("  nothing arrived in " .. WAIT .. "s")
  end
end

if anyOk then
  return finish("NO_DELIVERY", "request accepted but nothing reached the turtle. Look for items in chests near the pipe; check the pipe's other sides for plugs/inventories.")
end
finish(passOk and "REQUEST_REJECTED" or "OBJECT_NOT_RECOGNISED",
  passOk and "identifiers are accepted by getItemAmount but makeRequest rejects them: see the first ERR above."
          or "the pipe doesn't recognise identifier objects passed back from Lua. Send me the identifier getters and the ERR lines.")