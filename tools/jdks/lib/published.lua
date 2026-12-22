local collection = daukle.require("lib/collection")
local sources = daukle.require("lib/sources")

local READERS = {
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

--- Fills in the digests that stand in a file of their own.
local function add_digests(web, archives)
  local asked, urls = {}, {}
  for _, archive in ipairs(archives) do
    if archive.sha256 == nil then
      asked[#asked + 1] = archive
      urls[#urls + 1] = archive.digest_url
    end
  end
  for index, text in ipairs(web.texts(urls)) do asked[index].sha256 = string.match(text, "^%s*(%x+)") end
  for _, archive in ipairs(archives) do archive.sha256 = string.lower(archive.sha256 or "") end
end

--- Every archive one vendor publishes now, each with its sha256.
function published.by_vendor(vendor, web)
  local archives = {}
  READERS[vendor](web, function(archive)
    archive.vendor = vendor
    archive.written = archive.written or {}
    archives[#archives + 1] = archive
  end)
  if #archives == 0 then error(vendor .. "'s release index lists no JDK this can read", 0) end
  sources.require_sound(archives, sources.listing_problem)
  add_digests(web, archives)
  return collection.distinct(archives)
end

--- Every archive every vendor publishes now.
function published.archives(web)
  local all = {}
  for vendor in pairs(READERS) do
    for _, archive in ipairs(published.by_vendor(vendor, web)) do all[#all + 1] = archive end
  end
  return all
end

return published
