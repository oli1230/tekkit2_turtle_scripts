local f = fs.open("names.txt", "w")
for i = 1, 16 do
  local d = turtle.getItemDetail(i)
  if d then f.writeLine(i .. " " .. d.name .. " dmg=" .. tostring(d.damage) .. " x" .. d.count) end
end
f.close()