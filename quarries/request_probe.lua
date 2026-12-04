-- request_probe.lua  v4  (run on a TURTLE next to a Request Logistics Pipe)
--
-- v3 showed the pipe REJECTS identifier objects handed back from
-- getAvailableItems() ("No such method getItemAmount(ItemIdentifier)").
-- Logistics Pipes' maintainer describes a different route: ask the pipe for an
-- ItemIdentifier *builder*, set the item id (+ damage) on it, call build(), and
-- pass THAT object to makeRequest / getItemAmount.
-- Your pipe has getLP(); this probe looks for the builder there and on the pipe.
--
-- Steps:
--   1. find the item (exact name preferred) and read its id/damage/name
--   2. find a "builder" function and show what the builder can do
--   3. try building an identifier several ways; verify each with the read-only
--      getItemAmount(), then makeRequest(identifier, n) and watch the inventory
--
-- Run with NO arguments:  request_probe      (or: request_probe coal 8)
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

local function call0(obj, key, ...)
  if type(obj) ~= "table" or type(obj[key]) ~= "function" then return false, "no " .. tostring(key) end
  local ok, r = pcall(obj[key], ...)
  if not ok then ok, r = pcall(obj[key], obj, ...) end   -- some wrappers want self
  return ok, r
end

local function funcKeys(obj)
  local names = {}
  if type(obj) == "table" then
    for k, v in pairs(obj) do
      if type(v) == "function" and type(k) == "string" then names[#names + 1] = k end
    end
  end
  table.sort(names)
  return names
end

---------------------------------------------------------------- 1. pipe + item
out("== request_probe v4  wanted=" .. WANTED .. "  n=" .. AMOUNT)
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

local ok, list = pcall(p.getAvailableItems)
if not ok or type(list) ~= "table" then return finish("NO_ITEMS", "getAvailableItems -> " .. fmt(list)) end
local entries = {}
for _, v in pairs(list) do entries[#entries + 1] = v end
out("entries: " .. #entries)
if #entries == 0 then return finish("NO_ITEMS", "network reports no items (power? provider?)") end

-- Read id / damage / name of an entry's identifier.
local function info(e)
  local o, id = call0(e, "getValue1")
  if not (o and type(id) == "table") then return nil end
  local _, num = call0(id, "getId")
  local _, dmg = call0(id, "getData")
  local _, name = call0(id, "getIdName")
  local _, disp = call0(id, "getName")
  local _, cnt = call0(e, "getValue2")
  return { id = num, dmg = dmg, name = tostring(name or ""), disp = tostring(disp or ""), count = cnt }
end

-- Prefer an exact item name; otherwise the shortest name containing the text.
local best, bestScore, scanned = nil, nil, 0
for _, e in ipairs(entries) do
  if scanned >= SCAN_LIMIT then break end
  scanned = scanned + 1
  local i = info(e)
  if i then
    local n = i.name:lower()
    local score
    if n == WANTED or n == "minecraft:" .. WANTED then score = 0
    elseif n:find(WANTED, 1, true) then score = #n
    elseif i.disp:lower() == WANTED then score = 1 end
    if score and (not bestScore or score < bestScore) then best, bestScore = i, score end
    if score == 0 then break end
  end
end
out("scanned " .. scanned)
if not best then
  local first = info(entries[1])
  if not first then return finish("UNEXPECTED_SHAPE", "cannot read entry 1") end
  best = first
  out("no match for '" .. WANTED .. "', using entry 1")
end
out(string.format("item: %s  id=%s dmg=%s  have %s", best.name, tostring(best.id), tostring(best.dmg), tostring(best.count)))

---------------------------------------------------------------- 2. find the builder
out("")
out("-- looking for an identifier builder")
local sources = { { "pipe", p } }
local okLP, lp = pcall(p.getLP)
if okLP and type(lp) == "table" then
  sources[#sources + 1] = { "getLP()", lp }
  out("getLP() -> table: " .. table.concat(funcKeys(lp), " "))
else
  out("getLP() -> " .. (okLP and fmt(lp) or ("ERR " .. fmt(lp, 120))))
end
local pipeKeys = {}
for _, m in ipairs(peripheral.getMethods(side) or {}) do pipeKeys[#pipeKeys + 1] = m end

local src, builderKey
for _, s in ipairs(sources) do
  local keys = (s[1] == "pipe") and pipeKeys or funcKeys(s[2])
  for _, k in ipairs(keys) do
    if k:lower():find("builder") then src, builderKey = s, k; break end
  end
  if src then break end
end
if not src then
  return finish("BUILDER_NOT_FOUND",
    "no function with 'builder' in its name on the pipe or getLP(). Send me the getLP() key list above and the pipe method list.")
end
out("builder via " .. src[1] .. "." .. builderKey .. "()")

local function newBuilder()
  local o, b = call0(src[2], builderKey)
  if o and type(b) == "table" then return b end
  return nil, b
end
local b1, berr = newBuilder()
if not b1 then return finish("BUILDER_FAILED", "calling " .. builderKey .. "() -> " .. fmt(berr, 200)) end
local bKeys = funcKeys(b1)
out("builder functions: " .. table.concat(bKeys, " "))
for _, h in ipairs({ "help", "commandHelp" }) do
  if b1[h] then
    local o, r = call0(b1, h)
    out(h .. "() -> " .. (o and fmt(r, 700) or ("ERR " .. fmt(r, 100))))
  end
end

---------------------------------------------------------------- 3. build + test
local idSetters, dmgSetters = {}, {}
for _, k in ipairs(bKeys) do
  local l = k:lower()
  if l:sub(1, 3) == "set" then
    if l:find("damage") or l:find("data") or l:find("meta") then dmgSetters[#dmgSetters + 1] = k
    elseif l:find("id") or l:find("name") or l:find("item") then idSetters[#idSetters + 1] = k end
  end
end
out("id setters: " .. table.concat(idSetters, " ") .. "   damage setters: " .. table.concat(dmgSetters, " "))

local idValues = {}
if best.id ~= nil then idValues[#idValues + 1] = best.id end
if best.name ~= "" then idValues[#idValues + 1] = best.name end

local built, builtLabel = {}, {}
for _, setter in ipairs(idSetters) do
  for _, v in ipairs(idValues) do
    local b = newBuilder()
    if b then
      local o1, e1 = call0(b, setter, v)
      local okD = true
      if o1 and best.dmg ~= nil then
        for _, d in ipairs(dmgSetters) do call0(b, d, best.dmg) end
      end
      if o1 then
        local o2, obj = call0(b, "build")
        out(string.format("%s(%s) + build() -> %s", setter, tostring(v), o2 and fmt(obj, 60) or ("ERR " .. fmt(obj, 120))))
        if o2 and type(obj) == "table" then built[#built + 1] = obj; builtLabel[#builtLabel + 1] = setter .. "(" .. tostring(v) .. ")" end
      else
        out(string.format("%s(%s) -> ERR %s", setter, tostring(v), fmt(e1, 100)))
      end
    end
  end
end
if #built == 0 then
  return finish("BUILD_FAILED", "could not build an identifier. Send me the builder help()/functions and the lines above.")
end

out("")
out("-- testing built identifiers")
local anyOk = false
for i, obj in ipairs(built) do
  local o, r = pcall(p.getItemAmount, obj)
  out(builtLabel[i] .. ": getItemAmount -> " .. (o and ("ok " .. fmt(r, 40)) or ("ERR " .. fmt(r, 150))))
  if o then
    local before = snapshot()
    local o2, r2 = pcall(p.makeRequest, obj, AMOUNT)
    out("  makeRequest(id, " .. AMOUNT .. ") -> " .. (o2 and ("ok " .. fmt(r2, 100)) or ("ERR " .. fmt(r2, 300))))
    if o2 then
      anyOk = true
      local slot, delta, name = waitForItems(before, WAIT)
      if slot then
        out(string.format("  ARRIVED slot %d: +%d %s", slot, delta, name))
        return finish("SUCCESS", "winning recipe: builder." .. builtLabel[i] .. " + damage, build(), makeRequest(obj, n)")
      end
      out("  nothing arrived in " .. WAIT .. "s")
    end
  end
end

if anyOk then
  return finish("NO_DELIVERY", "request accepted but nothing reached the turtle. Look in chests near the pipe; check plugs/inventories on the pipe's other sides.")
end
finish("OBJECT_NOT_RECOGNISED", "built identifiers were also rejected. Send me the lines above.")