daukle.plugin{ api = 1, uses = { "json_parse", "env", "exec", "read", "tool", "write" }, env = { "GITHUB_TOKEN" },
               requires = { java = { url = "https://invalid.example/plugin.lua", sha256 = "0000000000000000000000000000000000000000000000000000000000000000" } } }

local published = daukle.require("lib/published")

--- What each recorded index holds, by the version and build the JDKs' own
--- `release` files state.
local EXPECTED = daukle.require("expected")
local PAGES = {
  corretto = daukle.require("pages/corretto"), graalvm = daukle.require("pages/graalvm"),
  microsoft = daukle.require("pages/microsoft"), oracle = daukle.require("pages/oracle"),
  sapmachine = daukle.require("pages/sapmachine"), semeru = daukle.require("pages/semeru"),
  temurin = daukle.require("pages/temurin"), zulu = daukle.require("pages/zulu"),
}

daukle.toolchain{ name = "probe", generate = function() return {} end }

local function recorded_web(pages)
  local web = {}
  function web.text(url)
    return pages[url] or error("no page was recorded for " .. url, 0)
  end
  function web.texts(urls)
    local texts = {}
    for index, url in ipairs(urls) do texts[index] = web.text(url) end
    return texts
  end
  return web
end

local function described(archive)
  local build = archive.build ~= "" and "+" .. archive.build or ""
  return string.format("%s%s %s %s", archive.version, build, archive.platform, string.sub(archive.sha256, 1, 8))
end

for vendor, pages in pairs(PAGES) do
  local lines = {}
  for index, archive in ipairs(published.by_vendor(vendor, recorded_web(pages))) do lines[index] = described(archive) end
  table.sort(lines)
  if table.concat(lines, "\n") == table.concat(EXPECTED[vendor], "\n") then
    daukle.task{ name = "probe:reads-" .. vendor, run = function() end }
  else
    error(vendor .. " reads as\n" .. table.concat(lines, "\n"), 0)
  end
end
