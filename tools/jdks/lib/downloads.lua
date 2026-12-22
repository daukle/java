--- Many downloads at once, through curl: a refresh asks for thousands, and
--- daukle.fetch takes one at a time, does not try again, and drops a Range
--- where a vendor redirects to its storage.
local downloads = {}

local ATTEMPTS = 5
local LIST = "downloads.curl"
local FOLDER = "downloads/"
local OPTIONS = {
  "--config", LIST, "--parallel", "--parallel-max", "8", "--silent", "--fail", "--location",
  "--proto", "=https", "--proto-redir", "=https", "--create-dirs", "--connect-timeout", "30", "--max-time", "300",
  "--retry", "3",
}

--- @implNote a server that ignores a Range sends the whole JDK, which
--- `--max-filesize` turns into a failure; asked again it often has the file at
--- hand and answers the Range.
local LARGEST_PART = "1048576"

--- @implNote the token is optional: 60 anonymous requests an hour cover a
--- refresh. It reaches curl through the environment, so it stands in no file
--- and in no list of processes.
local GITHUB_API = "https://api.github.com/"
local GITHUB_HEADER = 'variable = "%GITHUB_TOKEN"\nexpand-header = "Authorization: Bearer {{GITHUB_TOKEN}}"\n'

local function is_github_api(url)
  return string.sub(url, 1, #GITHUB_API) == GITHUB_API
end

local function has_github_token()
  local token = daukle.env("GITHUB_TOKEN")
  return token ~= nil and token ~= ""
end

--- @implNote curl's list has quotes and options of its own, so an address
--- with any other character is refused and not escaped.
local function require_plain(urls)
  for _, url in ipairs(urls) do
    if string.match(url, "^https://[%w%-%._/:%%+?&=,]+$") == nil then
      error("no address to download from: " .. string.format("%q", url), 0)
    end
  end
end

local function curl_list(urls)
  local lines = { 'write-out = "%{exitcode} %{http_code} %{filename_effective}\\n"' }
  local authorized = false
  for index, url in pairs(urls) do
    authorized = authorized or is_github_api(url)
    lines[#lines + 1] = string.format('url = "%s"\noutput = "%s%d"', url, FOLDER, index)
  end
  local header = authorized and has_github_token() and GITHUB_HEADER or ""
  return header .. table.concat(lines, "\n") .. "\n"
end

--- The http status of each file curl reports on, and whether it has it.
local function outcomes_of(report)
  local outcomes = {}
  for exit_code, status, index in string.gmatch(report, "(%d+) (%d+) " .. FOLDER .. "(%d+)") do
    outcomes[math.tointeger(tonumber(index))] = { arrived = exit_code == "0", status = status }
  end
  return outcomes
end

--- What went wrong with an address, with what to do about GitHub's limit.
function downloads.failure_of(url, status)
  local limited = is_github_api(url) and (status == "403" or status == "429")
  return string.format("%s could not be downloaded in %d attempts, the last with status %s%s", url, ATTEMPTS, status,
                       limited and ". GitHub allows 60 requests an hour without a token: set GITHUB_TOKEN, or try"
                         .. " again in an hour" or "")
end

--- Fetches every url, or the bytes `range` of each, and returns the files in
--- the same order, relative to the task's folder.
function downloads.files(urls, range)
  require_plain(urls)
  local curl = daukle.tool("curl")
  local arguments = range ~= nil and { "--range", range, "--max-filesize", LARGEST_PART } or {}
  for _, option in ipairs(OPTIONS) do arguments[#arguments + 1] = option end

  local files, missing, statuses = {}, {}, {}
  for index, url in ipairs(urls) do
    files[index] = FOLDER .. index
    missing[index] = url
  end
  for _ = 1, ATTEMPTS do
    if next(missing) == nil then break end
    daukle.write{ path = LIST, text = curl_list(missing) }
    local report = daukle.exec(curl, arguments, { capture = true, check = false }).stdout
    for index, outcome in pairs(outcomes_of(report)) do
      statuses[index] = outcome.status
      if outcome.arrived then missing[index] = nil end
    end
  end
  local index, failed = next(missing)
  if failed ~= nil then error(downloads.failure_of(failed, statuses[index] or "none"), 0) end
  return files
end

--- What a file of `downloads.files` holds, up to its first zero byte.
function downloads.text(file)
  return daukle.read("build/daukle/jdks/" .. file)
end

return downloads
