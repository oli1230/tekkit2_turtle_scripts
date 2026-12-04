-- request_test.lua  (run on a TURTLE)
--
-- Question this answers: can a turtle ask a Logistics Pipes Request pipe for
-- items, and do they end up in the turtle?
--
-- SETUP
--   * Place the turtle directly against a Request Logistics Pipe (any side).
--   * The pipe must be on a powered logistics network that has a provider
--     holding the wanted item (default: redstone).
--   * Leave a few empty slots in the turtle.
--   * Run:  request_test            (or: request_test iron_ingot 8)
--
-- It writes everything to request_test_output.txt and ends with a VERDICT line:
--   NO_PERIPHERAL / NO_REQUEST_METHOD / NO_ITEMS / REQUEST_ERROR /
--   NO_DELIVERY / SUCCESS
-- Send me that file (edit request_test_output.txt, or paste the VERDICT line and
-- the "method list" section) and we know exactly which step fails.

---------------------------------------------------------------- CONFIG
local WANTED             = ({ ... })[1] or "redstone"   -- substring of the item name
local AMOUNT             = tonumber(({ ... })[2]) or 4
local FALLBACK_ANY       = true     -- if WANTED isn't in the network, request the first item instead
local WAIT_SECONDS       = 20       -- how long to watch the turtle inventory after a request
local SET_TURTLE_CONNECT = true     -- try setTurtleConnect(true) if the pipe has it; nil = leave alone
local FORCE_SIDE         = nil      -- e.g. "bottom" to skip auto-detect
local OUT                = "request_test_output.txt"

---------------------------------------------------------------- helpers
local unpack = table.unpack or unpack
local f = fs.open(OUT, "w")

local function log(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  local line = table.concat(parts, " ")
  print(line)
  f.writeLine(line)
  if f.flush then f.flush() end
end

local function dump(v, limit)
  limit = limit or 1200
  local ok, s = pcall(textutils.serialize, v)
  s = ok and s or tostring(v)
  if #s > limit then s = s:sub(1, limit) .. "...(truncated)" end
  return (s:gsub("%s+", " "))
end

local function finish(code, msg)
  log("")
  log("VERDICT: " .. code .. " - " .. msg)
  f.close()
  print("")
  print("Saved to " .. OUT .. "  (edit " .. OUT .. " to read it)")
end

local function snapshot()
  local s = {}
  for i = 1, 16 do s[i] = turtle.getItemCount(i) end
  return s
end

-- Returns slot, delta, itemName when something new shows up in the turtle.
local function waitForItems(before, seconds)
  local t0 = os.clock()
  repeat
    local now = snapshot()
    for i = 1, 16 do
      if now[i] > before[i] then
        local name = "?"
        local ok, d = pcall(turtle.getItemDetail, i)
        if ok and d then name = tostring(d.name) .. ":" .. tostring(d.damage or d.metadata or "") end
        return i, now[i] - before[i], name
      end
    end
    sleep(0.5)
  until os.clock() - t0 >= seconds
  return nil
end

---------------------------------------------------------------- 1. find the pipe
log("== request_test  wanted=" .. WANTED .. "  amount=" .. AMOUNT .. " ==")
log("")
log("-- peripherals around the turtle")
local side
for _, s in ipairs({ "front", "back", "left", "right", "top", "bottom" }) do
  local t = peripheral.getType(s)
  log(string.format("  %-6s -> %s", s, tostring(t)))
  if t and not side then
    local lt = tostring(t):lower()
    if lt:find("logistic") or lt:find("request") then side = s end
  end
end
side = FORCE_SIDE or side
if not side then
  log("  (all peripheral names: " .. dump(peripheral.getNames()) .. ")")
  return finish("NO_PERIPHERAL",
    "no Logistics Pipes peripheral next to the turtle. Check the pipe is directly adjacent, "
    .. "is a routed (logistics) pipe, and that CC's Logistics Pipes support is enabled in this pack.")
end
log("using side: " .. side)
local p = peripheral.wrap(side)

---------------------------------------------------------------- 2. what can it do
log("")
log("-- method list")
local methods = peripheral.getMethods(side) or {}
table.sort(methods)
local has = {}
for _, m in ipairs(methods) do has[m] = true; log("  " .. m) end

log("")
log("-- built-in help")
for _, m in ipairs({ "help", "commandHelp" }) do
  if has[m] then
    local ok, r = pcall(p[m])
    log(m .. "() -> " .. (ok and dump(r, 2500) or ("ERROR " .. tostring(r))))
  end
end
for _, m in ipairs({ "makeRequest", "getAvailableItems", "getItemAmount" }) do
  if has[m] and has.commandHelp then
    local ok, r = pcall(p.commandHelp, m)
    log("commandHelp(" .. m .. ") -> " .. (ok and dump(r, 600) or ("ERROR " .. tostring(r))))
  end
end
if has.getPipeType then
  local ok, r = pcall(p.getPipeType); log("getPipeType() -> " .. (ok and dump(r) or tostring(r)))
end

if not (has.makeRequest or has.requestItem or has.request) then
  return finish("NO_REQUEST_METHOD",
    "the pipe is visible but exposes no request method. It may not be a Request pipe, "
    .. "or this version of the integration doesn't expose requests. See the method list above.")
end

---------------------------------------------------------------- 3. turtle connect
log("")
log("-- turtle connection")
if has.getTurtleConnect then
  local ok, r = pcall(p.getTurtleConnect)
  log("getTurtleConnect() -> " .. (ok and dump(r) or ("ERROR " .. tostring(r))))
end
if has.setTurtleConnect and SET_TURTLE_CONNECT ~= nil then
  local ok, r = pcall(p.setTurtleConnect, SET_TURTLE_CONNECT)
  log("setTurtleConnect(" .. tostring(SET_TURTLE_CONNECT) .. ") -> " .. (ok and dump(r) or ("ERROR " .. tostring(r))))
  if has.getTurtleConnect then
    local ok2, r2 = pcall(p.getTurtleConnect)
    log("getTurtleConnect() now -> " .. (ok2 and dump(r2) or tostring(r2)))
  end
else
  log("(no setTurtleConnect on this pipe; if items don't arrive, try a pipe plug on the other sides)")
end

---------------------------------------------------------------- 4. what is available
log("")
log("-- available items")
if not has.getAvailableItems then
  log("pipe has no getAvailableItems; cannot look the item up by name.")
end
local ok, list = false, nil
if has.getAvailableItems then ok, list = pcall(p.getAvailableItems) end
if not ok or type(list) ~= "table" then
  return finish("NO_ITEMS", "getAvailableItems failed or returned no table: " .. dump(list))
end

-- Build a searchable string for an entry (item table fields, or id -> names).
local function nameOf(x)
  local bits = {}
  if type(x) == "table" then
    for _, v in pairs(x) do
      if type(v) ~= "table" then bits[#bits + 1] = tostring(v) end
    end
  elseif type(x) == "number" or type(x) == "string" then
    bits[#bits + 1] = tostring(x)
    for _, m in ipairs({ "getUnlocalizedName", "getItemID" }) do
      if has[m] then
        local ok2, r = pcall(p[m], x)
        if ok2 and r ~= nil then bits[#bits + 1] = tostring(r) end
      end
    end
  end
  return table.concat(bits, " "):lower()
end

local total, shown = 0, 0
local wantKey, wantVal, firstKey, firstVal
for k, v in pairs(list) do
  total = total + 1
  if total == 1 then firstKey, firstVal = k, v end
  local nv, nk = nameOf(v), nameOf(k)
  if shown < 40 then
    shown = shown + 1
    log(string.format("  [%s] = %s   => %s", tostring(k), dump(v, 80), nv ~= "" and nv or nk))
  end
  if not wantKey and (nv:find(WANTED:lower(), 1, true) or nk:find(WANTED:lower(), 1, true)) then
    wantKey, wantVal = k, v
  end
end
log("total entries: " .. total .. (total > shown and ("  (showing first " .. shown .. ")") or ""))
if total == 0 then
  return finish("NO_ITEMS",
    "the network reports no available items. Check the pipe is connected to a powered network "
    .. "with a Provider pipe/module in front of a chest that holds items.")
end

if not wantKey then
  if not FALLBACK_ANY then
    return finish("NO_ITEMS", "'" .. WANTED .. "' is not available on the network.")
  end
  log("'" .. WANTED .. "' not found; falling back to the first entry.")
  wantKey, wantVal = firstKey, firstVal
end
log("requesting entry [" .. tostring(wantKey) .. "] = " .. dump(wantVal, 120))

---------------------------------------------------------------- 5. request + watch
-- The identifier format differs between versions, so try each plausible form
-- until one both succeeds and delivers items.
local attempts = {}
local function add(label, ...) attempts[#attempts + 1] = { label = label, n = select("#", ...), ... } end
local function ids()
  local out = {}
  if type(wantVal) == "number" or type(wantVal) == "string" then out[#out + 1] = wantVal end
  if type(wantKey) == "number" and wantKey ~= wantVal then out[#out + 1] = wantKey end
  return out
end
for _, id in ipairs(ids()) do
  add("makeRequest(" .. tostring(id) .. ", n)", id, AMOUNT)
  add("makeRequest(" .. tostring(id) .. ", n, false)", id, AMOUNT, false)
  add("makeRequest(" .. tostring(id) .. ", n, true)", id, AMOUNT, true)
end
if type(wantVal) == "table" then
  add("makeRequest(<item table>, n)", wantVal, AMOUNT)
  if wantVal.name then add("makeRequest(name, n)", wantVal.name, AMOUNT) end
end

log("")
log("-- requests")
local requestFn = p.makeRequest or p.requestItem or p.request
local anyCallOk = false
for _, a in ipairs(attempts) do
  local before = snapshot()
  local okc, res = pcall(requestFn, unpack(a, 1, a.n))
  log(a.label .. " -> " .. (okc and ("ok: " .. dump(res, 300)) or ("ERROR: " .. tostring(res))))
  if okc then
    anyCallOk = true
    local slot, delta, name = waitForItems(before, WAIT_SECONDS)
    if slot then
      log(string.format("ARRIVED: slot %d gained %d x %s", slot, delta, name))
      return finish("SUCCESS", "the turtle can request items from this pipe and receives them. Winning call: " .. a.label)
    end
    log("  no items arrived within " .. WAIT_SECONDS .. "s")
  end
end

if anyCallOk then
  return finish("NO_DELIVERY",
    "requests were accepted but nothing reached the turtle. The items probably went to another inventory "
    .. "next to the pipe, or the pipe isn't connected to the turtle (try setTurtleConnect, or remove pipe plugs "
    .. "on the turtle's side). Check chests near the pipe, then rerun.")
end
return finish("REQUEST_ERROR", "every request call errored; see the lines above for the exact messages.")