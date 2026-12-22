local documents = {}

--- daukle refuses a plugin member larger than this.
local LARGEST_MODULE = 1024 * 1024

local PLATFORMS = {
  { key = "linux/x86_64", title = "Linux x64" },
  { key = "linux/aarch64", title = "Linux arm64" },
  { key = "linux-musl/x86_64", title = "Linux musl x64" },
  { key = "linux-musl/aarch64", title = "Linux musl arm64" },
  { key = "macos/x86_64", title = "macOS x64" },
  { key = "macos/aarch64", title = "macOS arm64" },
  { key = "windows/x86_64", title = "Windows x64" },
  { key = "windows/aarch64", title = "Windows arm64" },
}

local function sorted_keys(set, order)
  local keys = {}
  for key in pairs(set) do keys[#keys + 1] = key end
  table.sort(keys, order)
  return keys
end

--- The longest beginning every archive's `field` has, which the table holds once.
local function shared_beginning(platforms, field)
  local shared = nil
  for _, archive in pairs(platforms) do
    shared = shared or archive[field]
    while string.sub(archive[field], 1, #shared) ~= shared do shared = string.sub(shared, 1, -2) end
  end
  return shared
end

local function append_release(lines, java, platforms)
  local url, home = shared_beginning(platforms, "url"), shared_beginning(platforms, "home")
  lines[#lines + 1] = string.format('["%s"]={url="%s",home="%s",', java, url, home)
  for _, platform in ipairs(PLATFORMS) do
    local archive = platforms[platform.key]
    if archive ~= nil then
      lines[#lines + 1] = string.format('["%s"]={"%s","%s","%s"},', platform.key,
                                        string.sub(archive.url, #url + 1), string.sub(archive.home, #home + 1),
                                        string.lower(archive.sha256))
    end
  end
  lines[#lines + 1] = "},"
end

--- The module lib/jdks reads, from `vendors[name][java][platform]`.
function documents.table_text(vendors, is_newer)
  local lines = {
    "-- Written by `daukle jdks:refresh --resolve` from the vendors' own release indexes. Never edit it.",
    "return {",
  }
  for _, vendor in ipairs(sorted_keys(vendors)) do
    lines[#lines + 1] = vendor .. "={"
    for _, java in ipairs(sorted_keys(vendors[vendor], is_newer)) do
      append_release(lines, java, vendors[vendor][java])
    end
    lines[#lines + 1] = "},"
  end
  lines[#lines + 1] = "}"
  local text = table.concat(lines, "\n") .. "\n"
  if #text > LARGEST_MODULE then
    error("the table of JDKs has outgrown the 1 MiB daukle allows one module: split it by vendor", 0)
  end
  return text
end

local function platform_key(platform)
  return platform.os .. (platform.libc and "-" .. platform.libc or "") .. "/" .. platform.arch
end

--- Rows, newest first, as vendors with their features, a feature with its
--- versions and the newest of them for each platform.
local function grouped(rows)
  local vendors, features = {}, {}
  for _, row in ipairs(rows) do
    local name = row.vendor .. " " .. row.feature
    if vendors[#vendors] == nil or vendors[#vendors].name ~= row.vendor then
      vendors[#vendors + 1] = { name = row.vendor, features = {} }
    end
    if features[name] == nil then
      features[name] = { name = row.feature, versions = {}, newest = {} }
      table.insert(vendors[#vendors].features, features[name])
    end
    local feature = features[name]
    table.insert(feature.versions, row.version)
    for _, platform in ipairs(row.platforms) do
      local key = platform_key(platform)
      feature.newest[key] = feature.newest[key] or row.version
    end
  end
  return vendors
end

local function append_cells(lines, cells)
  lines[#lines + 1] = "| " .. table.concat(cells, " | ") .. " |"
end

local function append_vendor(lines, vendor)
  local titles, rule = { "Java" }, { "---" }
  for _, platform in ipairs(PLATFORMS) do
    titles[#titles + 1] = platform.title
    rule[#rule + 1] = "---"
  end
  append_cells(lines, titles)
  append_cells(lines, rule)
  for _, feature in ipairs(vendor.features) do
    local cells = { feature.name }
    for _, platform in ipairs(PLATFORMS) do cells[#cells + 1] = feature.newest[platform.key] or "-" end
    append_cells(lines, cells)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Exact versions:"
  lines[#lines + 1] = ""
  for _, feature in ipairs(vendor.features) do
    lines[#lines + 1] = "- " .. feature.name .. ": " .. table.concat(feature.versions, ", ")
  end
  lines[#lines + 1] = ""
end

--- The page that lists what is supported, from the rows of lib/jdks.
function documents.list_text(rows, default_vendor)
  local lines = {
    "# The JDKs this plugin provides",
    "",
    "Written by `daukle jdks:refresh --resolve` with the table the plugin reads. Never edit it.",
    "",
    "`version` takes a feature release or an exact version, and `vendor` one of the names below. A",
    "feature release is the version its row shows for the host. Not every exact version has a build",
    "for every platform.",
    "",
  }
  for _, vendor in ipairs(grouped(rows)) do
    lines[#lines + 1] = "## " .. vendor.name .. (vendor.name == default_vendor and " (the default)" or "")
    lines[#lines + 1] = ""
    append_vendor(lines, vendor)
  end
  lines[#lines] = nil
  return table.concat(lines, "\n") .. "\n"
end

return documents
