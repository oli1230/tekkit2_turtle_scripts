local SIGNAL_SIDE = "left"
local SCRIPT = "wood_types.lua"

-- Look for the script in the same folder as this one
local dir = fs.getDir(shell.getRunningProgram())
local path = "/" .. fs.combine(dir, SCRIPT)

if not fs.exists(path) then
    print("Can't find " .. path)
    return
end

print("Plank list ready.")
print("Step on pressure plate to show the list...")

while true do
    repeat
        sleep(0.5)
    until redstone.getInput(SIGNAL_SIDE)

    print("Triggered! Running " .. SCRIPT .. "...")
    shell.run(path)

    repeat
        sleep(0.5)
    until not redstone.getInput(SIGNAL_SIDE)
    print("Ready for next trigger...")
end