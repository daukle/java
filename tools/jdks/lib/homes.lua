local downloads = daukle.require("lib/downloads")

local homes = {}

--- Reaches past the files some vendors put before the first folder that tells.
local TAR_BEGINNING = "0-131071"

--- The name of a zip's first member, which stands behind a header of 30 bytes.
local FIRST_ZIP_MEMBER = "30-285"

--- The folder that holds `bin/javac`, from the first names in a JDK's archive.
---
--- @implNote a macOS JDK is an application bundle, at the top of the archive
--- or one folder down. In the second form links beside the bundle lead into
--- it, and the bundle's own folder is what works without them.
function homes.home_of(names)
  for _, name in ipairs(names) do
    local bundle = string.match(name, "^(.-)Contents/")
    if bundle ~= nil then return bundle .. "Contents/Home" end
  end
  for _, name in ipairs(names) do
    local bundle = string.match(name, "^([^/]+/[^/]+%.jdk)/")
    if bundle ~= nil then return bundle .. "/Contents/Home" end
  end
  for _, name in ipairs(names) do
    local folder = string.match(name, "^([^/]+)/")
    if folder ~= nil then return folder end
  end
  return nil
end

local function tar_names(file)
  local listing = daukle.exec(daukle.tool("tar"), { "-tzf", file }, { capture = true, check = false }).stdout
  local names = {}
  for name in string.gmatch(listing, "[^\r\n]+") do names[#names + 1] = string.gsub(name, "^%./", "") end
  return names
end

local function zip_names(file)
  return { downloads.text(file) }
end

local function read_homes(archives, range, names_of)
  local urls = {}
  for index, archive in ipairs(archives) do urls[index] = archive.url end
  for index, file in ipairs(downloads.files(urls, range)) do
    archives[index].home = homes.home_of(names_of(file)) or error(urls[index] .. " starts with no folder", 0)
  end
end

--- Java's own build, where a vendor writes it in the folder's name alone, is
--- kept as one of the words the table shares its templates by.
local function note_build(archive)
  local build = string.match(archive.home, "%+([%d%.]+)")
  if build ~= nil and build ~= archive.build then archive.written[#archive.written + 1] = build end
end

--- Gives every archive the folder its JDK is in: what `known` (url to home)
--- holds, else what the archive itself begins with, because the names vendors
--- chose follow no rule that lasted.
function homes.add(archives, known)
  local tars, zips = {}, {}
  for _, archive in ipairs(archives) do
    archive.home = known[archive.url]
    if archive.home == nil then
      local kind = string.match(archive.url, "%.zip$") and zips or tars
      kind[#kind + 1] = archive
    end
  end
  read_homes(tars, TAR_BEGINNING, tar_names)
  read_homes(zips, FIRST_ZIP_MEMBER, zip_names)
  for _, archive in ipairs(archives) do note_build(archive) end
end

return homes
