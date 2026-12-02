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

-- Your todo list
local todos = {
    "Create quarry auto-expansion with turtles",
    "Fill logcomp buffer storage for common items",
    "Expand logcomp buffer storage",
    "Build nether base and quarry",
}

-- Display function
function displayTodos()
    monitor.clear()
    monitor.setCursorPos(1,1)
    monitor.setTextColor(colors.yellow)
    monitor.write("=== TODO LIST ===")
    monitor.setCursorPos(1,3)

    for i, todo in ipairs(todos) do
        monitor.setTextColor(colors.white)
        monitor.write(i .. ". " .. todo)
        local x, y = monitor.getCursorPos()
        monitor.setCursorPos(1, y + 1)
    end
end

-- Run the display
displayTodos()