--- Many small downloads at once, through curl: a refresh asks for thousands,
--- and daukle.fetch takes one at a time and drops a Range where a vendor
--- redirects to its storage.
local downloads = {}

local ATTEMPTS = 5
local LIST = "downloads.curl"
local FOLDER = "downloads/"
local OPTIONS = {
  "--config", LIST, "--parallel", "--parallel-max", "8", "--silent", "--fail", "--location",
  "--proto", "=https", "--proto-redir", "=https", "--create-dirs", "--connect-timeout", "30", "--max-time", "120",
}

--- @implNote a server that ignores a Range sends the whole JDK, which
--- `--max-filesize` turns into a failure; asked again it often has the file at
--- hand and answers the Range.
local LARGEST = "1048576"

local function curl_list(urls)
  local lines = { 'write-out = "%{exitcode} %{filename_effective}\\n"' }
  for index, url in pairs(urls) do
    lines[#lines + 1] = string.format('url = "%s"\noutput = "%s%d"', url, FOLDER, index)
  end
  return table.concat(lines, "\n") .. "\n"
end

local function succeeded(report)
  local done = {}
  for line in string.gmatch(report, "[^\r\n]+") do
    local index = string.match(line, "^0 " .. FOLDER .. "(%d+)$")
    if index ~= nil then done[math.tointeger(tonumber(index))] = true end
  end
  return done
end

--- Fetches every url, or the bytes `range` of each, and returns the files in
--- the same order, relative to the task's folder.
function downloads.files(urls, range)
  local curl = daukle.tool("curl")
  local arguments = { "--max-filesize", LARGEST, "--range", range or "0-" }
  for _, option in ipairs(OPTIONS) do arguments[#arguments + 1] = option end

  local files, missing = {}, {}
  for index, url in ipairs(urls) do
    files[index] = FOLDER .. index
    missing[index] = url
  end
  for _ = 1, ATTEMPTS do
    if next(missing) == nil then break end
    daukle.write{ path = LIST, text = curl_list(missing) }
    for index in pairs(succeeded(daukle.exec(curl, arguments, { capture = true, check = false }).stdout)) do
      missing[index] = nil
    end
  end
  local _, failed = next(missing)
  if failed ~= nil then error(failed .. " could not be downloaded in " .. ATTEMPTS .. " attempts", 0) end
  return files
end

--- What a file of `downloads.files` holds, up to its first zero byte.
function downloads.text(file)
  return daukle.read("build/daukle/jdks/" .. file)
end

return downloads
