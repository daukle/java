local versions = daukle.require("lib/versions")
local web = daukle.require("lib/web")

local PLATFORMS = {
  ["linux-x64.tar.gz"] = "linux/x86_64",
  ["linux-aarch64.tar.gz"] = "linux/aarch64",
  ["alpine-linux-x64.tar.gz"] = "linux-musl/x86_64",
  ["alpine-linux-aarch64.tar.gz"] = "linux-musl/aarch64",
  ["macosx-x64.tar.gz"] = "macos/x86_64",
  ["macosx-aarch64.tar.gz"] = "macos/aarch64",
  ["windows-x64-jdk.zip"] = "windows/x86_64",
}

--- One row of the download table a release's notes carry: the file, its url,
--- its md5 and its sha256. The notes from before Amazon published a sha256
--- have no such row, so those releases are not offered.
local ROW = "%[amazon%-corretto%-(%d[%d%.%-]*)%-(%a[^%]]*)%]%((%S+)%)%s*|%s*`%x+`%s*/%s*<br%s*/>%s*`(%x+)`"

--- A Corretto version as a Java version and a build.
---
--- @implNote Amazon wrote the build in fourth place until October 2026
--- (`21.0.12.8.1` is 21.0.12+8) and Java's own fourth number since
--- (`21.0.13.1.2` is 21.0.13.1+2). No build was ever below 4 and no fourth
--- number has reached it. Java 8 is written without its zero (`8.422.05.1`).
local function parsed_version(text)
  local numbers = versions.numbers(text)
  if numbers[1] == 8 then return "8.0." .. numbers[2], { numbers[3], numbers[4] } end
  if numbers[4] < 4 then return versions.normalized({ table.unpack(numbers, 1, 4) }), { numbers[5] } end
  return versions.normalized({ table.unpack(numbers, 1, 3) }), { numbers[4], numbers[5] }
end

local function repositories()
  local names = {}
  for _, repository in ipairs(web.github_listing("orgs/corretto/repos")) do
    if string.match(repository.name, "^corretto%-%d+$") then names[#names + 1] = repository.name end
  end
  return names
end

return function(add)
  for _, repository in ipairs(repositories()) do
    for _, release in ipairs(web.github_listing("repos/corretto/" .. repository .. "/releases")) do
      if not release.prerelease then
        for version, suffix, url, sha256 in string.gmatch(release.body or "", ROW) do
          local platform = PLATFORMS[suffix]
          if platform ~= nil then
            local java, build = parsed_version(version)
            add{ java = java, build = build, platform = platform, url = url, sha256 = sha256 }
          end
        end
      end
    end
  end
end
