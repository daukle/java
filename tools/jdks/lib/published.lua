local collection = daukle.require("lib/collection")
local downloads = daukle.require("lib/downloads")

local VENDORS = {
  corretto = daukle.require("lib/vendors/corretto"),
  graalvm = daukle.require("lib/vendors/graalvm"),
  microsoft = daukle.require("lib/vendors/microsoft"),
  oracle = daukle.require("lib/vendors/oracle"),
  sapmachine = daukle.require("lib/vendors/sapmachine"),
  semeru = daukle.require("lib/vendors/semeru"),
  temurin = daukle.require("lib/vendors/temurin"),
  zulu = daukle.require("lib/vendors/zulu"),
}

local published = {}

local function digest_in(text, url)
  local digest = string.match(text, "^%s*(%x+)")
  if digest == nil or #digest ~= 64 then error(url .. " holds no sha256", 0) end
  return string.lower(digest)
end

--- Fills in the digests that stand in a file of their own.
local function add_digests(archives)
  local asked, urls = {}, {}
  for _, archive in ipairs(archives) do
    if archive.sha256 == nil then
      asked[#asked + 1] = archive
      urls[#urls + 1] = archive.digest_url
    end
  end
  for index, file in ipairs(downloads.files(urls)) do
    asked[index].sha256 = digest_in(downloads.text(file), urls[index])
  end
end

--- What every vendor publishes now, as `vendors[name][java][platform]`. The
--- second result holds the url of every archive listed, those a later build of
--- the same version has replaced included.
function published.vendors()
  local vendors, listed = {}, {}
  for name, add_archives in pairs(VENDORS) do
    local archives = {}
    add_archives(function(archive)
      archives[#archives + 1] = archive
      listed[archive.url] = true
    end)
    if #archives == 0 then error(name .. "'s release index lists no JDK this can read", 0) end
    vendors[name] = collection.releases_of(archives)
  end
  local selected = collection.archives_of(vendors)
  add_digests(selected)
  for _, archive in ipairs(selected) do
    archive.sha256 = digest_in(archive.sha256, archive.url)
  end
  return vendors, listed
end

return published
