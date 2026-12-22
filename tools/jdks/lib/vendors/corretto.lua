local github_listing = daukle.require("lib/github")
local versions = daukle.require("lib/versions")

local PLATFORMS = {
  ["linux-x64.tar.gz"] = "linux/x86_64",
  ["linux-aarch64.tar.gz"] = "linux/aarch64",
  ["alpine-linux-x64.tar.gz"] = "linux-musl/x86_64",
  ["alpine-linux-aarch64.tar.gz"] = "linux-musl/aarch64",
  ["macosx-x64.tar.gz"] = "macos/x86_64",
  ["macosx-aarch64.tar.gz"] = "macos/aarch64",
  ["windows-x64-jdk.zip"] = "windows/x86_64",
}

local FILE = "%[amazon%-corretto%-(%d[%d%.%-]*)%-(%a[^%]]*)%]%((%S+)%)"

--- The sha256 in a row of the table a release's notes carry, in a column of
--- its own or beside the md5. Notes that give the md5 alone have none, and
--- those archives are not offered.
local function sha256_in(row)
  for digest in string.gmatch(row, "`(%x+)`") do
    if #digest == 64 then return digest end
  end
  return nil
end

--- The archives a release's notes list, with a sha256 each.
local function files_of(release)
  local files = {}
  for row in string.gmatch(release.body or "", "[^\r\n]+") do
    local name, suffix, url = string.match(row, FILE)
    local sha256 = sha256_in(row)
    if PLATFORMS[suffix] ~= nil and sha256 ~= nil then
      files[#files + 1] = { name = name, platform = PLATFORMS[suffix], url = url, sha256 = sha256 }
    end
  end
  return files
end

--- Where the source of a release says which Java version it is.
local function version_file_of(feature, tag)
  local path = feature < 17 and "make/autoconf/version-numbers" or "make/conf/version-numbers.conf"
  return string.format("https://raw.githubusercontent.com/corretto/corretto-%d/%s/%s", feature, tag, path)
end

local function stated_version(text, url)
  local numbers = {}
  for index, part in ipairs{ "FEATURE", "INTERIM", "UPDATE", "PATCH" } do
    local number = string.match(text, "DEFAULT_VERSION_" .. part .. "=(%d+)")
    if number == nil then error(url .. " states no " .. part, 0) end
    numbers[index] = math.tointeger(tonumber(number))
  end
  return versions.normalized(numbers)
end

--- The build in a name, which is what follows the Java version.
---
--- @implNote Amazon left Java's own fourth number out of its names until
--- October 2026: `21.0.12.12.1` is build 12.1 of 21.0.12.1.
local function build_in(name, version)
  if string.sub(name, 1, #version + 1) == version .. "." then return string.sub(name, #version + 2) end
  return versions.joined({ table.unpack(versions.numbers(name), 4) })
end

local function add_files(add, files, version_of)
  for _, file in ipairs(files) do
    local version, build = version_of(file.name)
    add{ version = version, build = build, written = { file.name }, platform = file.platform, url = file.url,
         sha256 = file.sha256 }
  end
end

--- Java 8 is written without its zero: `8.422.05.1` is 8.0.422, build 5.1.
local function java_8_version(name)
  local numbers = versions.numbers(name)
  return "8.0." .. numbers[2], versions.joined({ table.unpack(numbers, 3) })
end

local function repositories(web)
  local names = {}
  for _, repository in ipairs(github_listing(web, "orgs/corretto/repos")) do
    if string.match(repository.name, "^corretto%-%d+$") then names[#names + 1] = repository.name end
  end
  return names
end

return function(web, add)
  local described, version_files = {}, {}
  for _, repository in ipairs(repositories(web)) do
    local feature = math.tointeger(tonumber(string.match(repository, "%d+$")))
    for _, release in ipairs(github_listing(web, "repos/corretto/" .. repository .. "/releases")) do
      local files = release.prerelease and {} or files_of(release)
      if feature == 8 then
        add_files(add, files, java_8_version)
      elseif #files > 0 then
        described[#described + 1] = files
        version_files[#version_files + 1] = version_file_of(feature, release.tag_name)
      end
    end
  end
  for index, text in ipairs(web.texts(version_files)) do
    local version = stated_version(text, version_files[index])
    add_files(add, described[index], function(name) return version, build_in(name, version) end)
  end
end
