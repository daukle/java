local versions = daukle.require("lib/versions")
local web = daukle.require("lib/web")

local PAGES = {
  "https://learn.microsoft.com/en-us/java/openjdk/download",
  "https://learn.microsoft.com/en-us/java/openjdk/older-releases",
}
local PLATFORMS = {
  ["linux-x64.tar.gz"] = "linux/x86_64", ["linux-aarch64.tar.gz"] = "linux/aarch64",
  ["alpine-x64.tar.gz"] = "linux-musl/x86_64", ["alpine-aarch64.tar.gz"] = "linux-musl/aarch64",
  ["macos-x64.tar.gz"] = "macos/x86_64", ["macos-aarch64.tar.gz"] = "macos/aarch64",
  ["windows-x64.zip"] = "windows/x86_64", ["windows-aarch64.zip"] = "windows/aarch64",
}

--- `17.0.8.1`, `11.0.33.1-1` with a build, or the `11.0.13.8.1` of the first
--- releases, where the build stands in fourth place, or in second for the
--- `17.35.1` that is Java 17's first.
local function parsed_version(text)
  local version, build = string.match(text, "^([%d%.]+)%-(%d+)$")
  if version ~= nil then return versions.of(version), versions.numbers(build) end
  local numbers = versions.numbers(text)
  if #numbers == 3 and numbers[2] > 0 then return versions.normalized({ numbers[1] }), { numbers[2], numbers[3] } end
  if #numbers == 5 and numbers[4] > 3 then
    return versions.normalized({ table.unpack(numbers, 1, 3) }), { numbers[4], numbers[5] }
  end
  return versions.normalized(numbers), { 0 }
end

return function(add)
  local seen = {}
  for _, page in ipairs(PAGES) do
    for url, version, suffix in string.gmatch(web.text(page),
        '"(https://aka%.ms/download%-jdk/microsoft%-jdk%-(%d[%d%.%-]*)%-(%a[%w%-%.]*))"') do
      local platform = PLATFORMS[string.lower(suffix)]
      if platform ~= nil and not seen[url] then
        seen[url] = true
        local java, build = parsed_version(version)
        add{ java = java, build = build, platform = platform, url = url, digest_url = url .. ".sha256sum.txt" }
      end
    end
  end
end
