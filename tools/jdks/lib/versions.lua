local versions = {}

function versions.numbers(text)
  local numbers = {}
  for number in string.gmatch(text, "%d+") do numbers[#numbers + 1] = math.tointeger(tonumber(number)) end
  return numbers
end

--- Numbers as a build is written: joined by points, or nothing.
function versions.joined(numbers)
  return table.concat(numbers, ".")
end

--- A Java version in the one spelling the table uses: at least three numbers
--- and no trailing zero beyond them, so `21` and `21.0.0` are one release.
function versions.normalized(numbers)
  local count = #numbers
  while count > 3 and numbers[count] == 0 do count = count - 1 end
  local kept = {}
  for index = 1, math.max(count, 3) do kept[index] = tostring(numbers[index] or 0) end
  return table.concat(kept, ".")
end

function versions.of(text)
  return versions.normalized(versions.numbers(text))
end

--- A version a JSON index writes as a list, whose numbers Lua reads as floats.
function versions.of_list(list)
  local numbers = {}
  for index = 1, #list do numbers[index] = math.tointeger(list[index]) end
  return numbers
end

return versions
