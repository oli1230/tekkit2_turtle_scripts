-- Get the monitor
local monitor = peripheral.find("monitor")
if not monitor then
    print("No monitor found!")
    return
end

-- Set up the monitor
monitor.setTextScale(1.5) -- Adjust size (0.5 to 5)
monitor.clear()
monitor.setCursorPos(1,1)

-- Your plank list
local planks = {
    "_oak",
    "_spruce",
    "_birch",
    "_jungle",
    "_acacia",
    "dark_oak",
    "apple",
    "_fig",
    "butternut",
    "whitebeam",
    "rowan",
    "hemlock",
    "ash",
    "_alder",
    "_beech",
    "hawthorn",
    "_banana",
    "yew",
    "cyprus",
    "fir",
    "hazel",
    "hickory",
    "elm",
    "elder",
    "holly",
    "hornbeam",
    "cedar",
    "olive",
    "_sweetgum",
    "locus",
    "pear",
    "maclura",
    "brazilwood",
    "logwood",
    "rosewood",
    "purpleheart",
    "iroko",
    "ginko",
    "eucalyptus",
    "box",
    "syzgium",
    "pink ivory",
    "_larch",
    "_teak",
    "desert acacia",
    "_lime",
    "chesnut",
    "_wenge",
    "baobab",
    "_sequoia",
    "kepok",
    "_ebony",
    "_mahogany",
    "balsa",
    "_willow",
    "_walnut",
    "greenheart",
    "_cherry",
    "_mahoe",
    "_poplar",
    "_palm",
    "papaya",
    "_pine",
    "_plum",
    "_maple",
    "citrus",
    "_giant sequoia",
    "_ipe",
    "padauk",
    "cocobolo",
    "_zebrawood"
}

-- Display function
local function displayPlanks()
    local width, height = monitor.getSize()
    local firstRow = 3                      -- list starts below the title
    local visible = height - firstRow + 1   -- how many items fit

    -- Furthest we can scroll while still filling the screen
    local maxOffset = math.max(0, #planks - visible)
    local offset = math.random(0, maxOffset)

    monitor.setBackgroundColor(colors.black)
    monitor.clear()
    monitor.setCursorPos(1, 1)
    monitor.setTextColor(colors.yellow)
    monitor.write("=== PLANK LIST ===")

    monitor.setTextColor(colors.white)
    for row = 0, visible - 1 do
        local i = offset + row + 1
        if not planks[i] then break end
        monitor.setCursorPos(1, firstRow + row)
        monitor.write(i .. ". " .. planks[i])
    end
end

-- Run the display
displayPlanks()