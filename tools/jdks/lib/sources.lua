--- What may enter the table, whatever a vendor's index says. Everything is
--- held against it before it is asked for and before it is written, so an
--- index can neither send a download elsewhere nor write anything but data.
local sources = {}

local ADDRESSES = {
  corretto = "https://corretto.aws/downloads/resources/",
  graalvm = "https://github.com/graalvm/graalvm-ce-builds/releases/download/",
  microsoft = "https://aka.ms/download-jdk/microsoft-jdk-",
  oracle = "https://download.oracle.com/java/",
  sapmachine = "https://github.com/SAP/SapMachine/releases/download/",
  semeru = "https://github.com/ibmruntimes/semeru",
  temurin = "https://github.com/adoptium/temurin",
  zulu = "https://cdn.azul.com/zulu",
}

local PLATFORMS = {
  ["linux/x86_64"] = true, ["linux/aarch64"] = true, ["linux-musl/x86_64"] = true, ["linux-musl/aarch64"] = true,
  ["macos/x86_64"] = true, ["macos/aarch64"] = true, ["windows/x86_64"] = true, ["windows/aarch64"] = true,
}

local function is_plain(text, characters)
  return type(text) == "string" and string.match(text, "^" .. characters .. "+$") ~= nil
    and string.find(text, "..", 1, true) == nil
end

local function address_problem(archive)
  local beginning = ADDRESSES[archive.vendor]
  if beginning == nil then return "is of a vendor with no known address" end
  if not is_plain(archive.url, "[%w%-%._/:%%+]") then return "has an address with a character no address needs" end
  if string.sub(archive.url, 1, #beginning) ~= beginning then return "is not below " .. beginning end
  return nil
end

--- Why an archive may not be asked for, or nil.
function sources.listing_problem(archive)
  if not is_plain(archive.version, "[%d.]") or string.match(archive.version, "^%d+%.%d+%.%d+") == nil then
    return "has no java version of three numbers or more"
  end
  if archive.build ~= "" and not is_plain(archive.build, "[%d.]") then return "has a build that is no number" end
  if not PLATFORMS[archive.platform] then return "is for an unknown platform" end
  for _, text in ipairs(archive.written) do
    if not is_plain(text, "[%w%-%._+]") then return "carries a word that is no name" end
  end
  return address_problem(archive)
end

--- Why an archive may not stand in the table, or nil.
function sources.row_problem(archive)
  if not is_plain(archive.home, "[%w%-%._+/]") then return "has a folder with a character no JDK's has" end
  if not is_plain(archive.sha256, "[%da-f]") or #archive.sha256 ~= 64 then return "has no sha256" end
  return sources.listing_problem(archive)
end

--- Raises on the first archive `problem_of` finds a problem with.
function sources.require_sound(archives, problem_of)
  for _, archive in ipairs(archives) do
    local problem = problem_of(archive)
    if problem ~= nil then
      error(string.format("%s java %s, %s, %s", archive.vendor, tostring(archive.version), tostring(archive.url),
                          problem), 0)
    end
  end
end

return sources
