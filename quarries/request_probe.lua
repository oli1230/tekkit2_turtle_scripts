-- request_probe.lua  (run on a TURTLE next to a Request Logistics Pipe)
--
-- Follow-up to request_test.lua. We learned the turtle CAN wrap the pipe and
-- call getAvailableItems(), but items come back as objects (tables of
-- functions), not plain data, and every makeRequest form we tried errored.
-- This probe:
--   1. prints the pipe's own help()/getDocs() text in full
--   2. shows what an available-item object can do (its getter functions)
--   3. finds the wanted item by calling those getters
--   4. tries makeRequest with the objects themselves and watches the inventory
--
-- Run with NO arguments:  request_probe
-- (the CC shell does not support ">" redirection; use  request_probe iron 8
--  to ask for something else)
-- Output is wrapped to the terminal width (39 on a turtle) so screenshots are readable.
-- Full copy in request_probe_output.txt  (edit request_probe_output.txt)

---------------------------------------------------------------- CONFIG
local args = { ... }
if args[1] and args[1]:sub(1, 1) == ">" then args = {} end
local WANTED      = (args[1] or "redstone"):lower()
local AMOUNT      = tonumber(args[2]) or 4
local WAIT        = 12        -- seconds to watch the inventory per attempt
local SCAN_LIMIT  = 300       -- max items to inspect while searching
local MAX_TRIES   = 14
local WIDTH       = (term and term.getSize and term.getSize()) or 39   -- turtle = 39 columns
local FORCE_SIDE  = nil

---------------------------------------------------------------- output
local unpack = table.unpack or unpack
local f = fs.open("request_probe_output.txt", "w")

local function emit(line)
  print(line); f.writeLine(line); if f.flush then f.flush() end
end

local function out(s)
  s = tostring(s)
  for raw in (s .. "\n"):gmatch("(.-)\n") do
    local line = raw
    while #line > WIDTH do
      emit(line:sub(1, WIDTH))
      line = "  " .. line:sub(WIDTH + 1)
    end
    emit(line)
  end
end

local function fmt(v, limit)
  limit = limit or 160
  local s
  if type(v) == "table" then
    local ok, r = pcall(textutils.serialize, v)
    if ok then
      s = r
    else
      local keys = {}
      for k, x in pairs(v) do keys[#keys + 1] = tostring(k) .. ":" .. type(x) end
      table.sort(keys)
      s = "table{" .. table.concat(keys, ",") .. "}"
    end
  else
    s = tostring(v)
  end
  s = s:gsub("%s+", " ")
  if #s > limit then s = s:sub(1, limit) .. "..." end
  return s
end

local function finish(code, msg)
  out("")
  out("VERDICT: " .. code)
  out(msg)
  f.close()
  print("")
  print("Full copy: request_probe_output.txt")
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

-- Item objects are tables of closures. Only call read-only looking ones.
local function isGetter(name)
  local n = name:lower()
  return n:sub(1, 3) == "get" or n:sub(1, 2) == "is" or n:sub(1, 3) == "has"
      or n == "tostring" or n:sub(1, 2) == "to"
end

local function call0(obj, key)
  local fn = obj[key]
  local ok, r = pcall(fn)
  if not ok then ok, r = pcall(fn, obj) end   -- some wrappers want self
  return ok, r
end

local function getterNames(obj)
  local names = {}
  if type(obj) ~= "table" then return names end
  for k, v in pairs(obj) do
    if type(v) == "function" and type(k) == "string" and isGetter(k) then names[#names + 1] = k end
  end
  table.sort(names)
  return names
end

---------------------------------------------------------------- 1. the pipe
out("== request_probe  wanted=" .. WANTED .. "  n=" .. AMOUNT)
local side = FORCE_SIDE
if not side then
  for _, s in ipairs({ "front", "back", "left", "right", "top", "bottom" }) do
    local t = peripheral.getType(s)
    if t and (tostring(t):lower():find("logistic") or tostring(t):lower():find("request")) then
      side = s; break
    end
  end
end
if not side then return finish("NO_PERIPHERAL", "no Logistics Pipes peripheral next to the turtle.") end
local p = peripheral.wrap(side)
out("pipe on side: " .. side)

local has = {}
for _, m in ipairs(peripheral.getMethods(side) or {}) do has[m] = true end

out("")
out("-- help()")
if has.help then
  local ok, r = pcall(p.help); out(ok and fmt(r, 4000) or ("ERROR " .. tostring(r)))
end
for page = 2, 3 do
  if has.help then
    local ok, r = pcall(p.help, page)
    out("")
    out("-- help(" .. page .. ")")
    out(ok and fmt(r, 4000) or ("ERROR " .. tostring(r)))
  end
end
out("")
out("-- getDocs()")
if has.getDocs then
  local ok, r = pcall(p.getDocs); out(ok and fmt(r, 6000) or ("ERROR " .. tostring(r)))
else
  out("(no getDocs)")
end

---------------------------------------------------------------- 2. items
out("")
out("-- available items")
if not has.getAvailableItems then return finish("NO_ITEMS", "no getAvailableItems") end
local ok, list = pcall(p.getAvailableItems)
if not ok or type(list) ~= "table" then
  return finish("NO_ITEMS", "getAvailableItems -> " .. fmt(list))
end
local items, firstKey = {}, nil
for k, v in pairs(list) do items[#items + 1] = v end
out("entries: " .. #items)
if #items == 0 then return finish("NO_ITEMS", "network reports no items (power? provider?)") end

local first = items[1]
out("entry 1 is a " .. type(first))
if type(first) == "table" then
  local keys = {}
  for k, v in pairs(first) do keys[#keys + 1] = tostring(k) .. "(" .. type(v) .. ")" end
  table.sort(keys)
  out("fields: " .. table.concat(keys, " "))
  out("getters on entry 1:")
  for _, name in ipairs(getterNames(first)) do
    local okc, r = call0(first, name)
    out("  " .. name .. "() -> " .. (okc and fmt(r, 100) or ("ERR " .. fmt(r, 100))))
  end
else
  out("value: " .. fmt(first))
end

---------------------------------------------------------------- 3. find the wanted item
-- Look for the wanted text in any getter whose name suggests a name.
local nameGetters = {}
for _, n in ipairs(getterNames(first)) do
  local l = n:lower()
  if l:find("name") or l:find("display") or l:find("string") or l == "tostring" then
    nameGetters[#nameGetters + 1] = n
  end
end
if #nameGetters == 0 then nameGetters = getterNames(first) end

local match
local scanned = 0
for _, e in ipairs(items) do
  if scanned >= SCAN_LIMIT then break end
  scanned = scanned + 1
  if type(e) == "table" then
    for _, g in ipairs(nameGetters) do
      local okc, r = call0(e, g)
      if okc and r ~= nil and tostring(r):lower():find(WANTED, 1, true) then match = e; break end
    end
  elseif tostring(e):lower():find(WANTED, 1, true) then
    match = e
  end
  if match then break end
end
out("")
out("scanned " .. scanned .. " items, " .. (match and "found match" or "NO match for '" .. WANTED .. "'"))
if not match then match = first; out("falling back to entry 1") end

---------------------------------------------------------------- 4. requests
-- Build candidate first-arguments from the matched object itself.
local cands = { { "entry object", match } }
if type(match) == "table" then
  for _, g in ipairs(getterNames(match)) do
    local okc, r = call0(match, g)
    if okc and r ~= nil then
      local t = type(r)
      if t == "table" or t == "userdata" then
        cands[#cands + 1] = { g .. "() object", r }
      elseif t == "number" then
        cands[#cands + 1] = { g .. "() = " .. tostring(r), r }
      end
    end
  end
end

out("")
out("-- trying makeRequest (" .. #cands .. " candidate args)")
local tries, anyOk = 0, false
for _, c in ipairs(cands) do
  for _, extra in ipairs({ "none", "false", "true" }) do
    if tries >= MAX_TRIES then break end
    tries = tries + 1
    local callArgs, n
    if extra == "none" then callArgs, n = { c[2], AMOUNT }, 2
    elseif extra == "false" then callArgs, n = { c[2], AMOUNT, false }, 3
    else callArgs, n = { c[2], AMOUNT, true }, 3 end
    local label = "makeRequest(" .. c[1] .. ", n" .. (extra ~= "none" and (", " .. extra) or "") .. ")"
    local before = snapshot()
    local okc, res = pcall(p.makeRequest, unpack(callArgs, 1, n))
    out(label)
    out("  -> " .. (okc and ("ok " .. fmt(res, 200)) or ("ERROR " .. fmt(res, 300))))
    if okc then
      anyOk = true
      local slot, delta, name = waitForItems(before, WAIT)
      if slot then
        out(string.format("  ARRIVED slot %d: +%d %s", slot, delta, name))
        return finish("SUCCESS", "winning call: " .. label)
      end
      out("  nothing arrived in " .. WAIT .. "s")
    end
  end
end

if anyOk then
  return finish("NO_DELIVERY", "request accepted, nothing reached the turtle. Check nearby chests; check pipe plugs.")
end
finish("REQUEST_ERROR", "all forms errored. Send me the 'help()' and 'getDocs()' sections and the first ERROR lines.")