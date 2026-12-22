local versions = daukle.require("lib/versions")

local PAGE = 1000
local API = "https://api.azul.com/metadata/v1/zulu/packages?java_package_type=jdk&release_status=ga"
  .. "&availability_types=CA&javafx_bundled=false&crac_supported=false&hw_bitness=64"
  .. "&include_fields=sha256_hash,java_package_features&page_size=" .. PAGE

--- @implNote Linux's zips stand last, because every release has them and they
--- are read only for the first years of Java 8, which have no tar.gz.
local LISTINGS = {
  "&archive_type=tar.gz&os=linux", "&archive_type=tar.gz&os=macos", "&archive_type=zip&os=windows",
  "&archive_type=zip&os=linux",
}
local PLATFORMS = {
  linux_x64 = "linux/x86_64", linux_aarch64 = "linux/aarch64",
  linux_musl_x64 = "linux-musl/x86_64", linux_musl_aarch64 = "linux-musl/aarch64",
  macosx_x64 = "macos/x86_64", macosx_aarch64 = "macos/aarch64",
  win_x64 = "windows/x86_64", win_aarch64 = "windows/aarch64",
  x86lx64 = "linux/x86_64", macosx = "macos/x86_64", win64 = "windows/x86_64",
}
local SPECIAL_BUILDS = { headless = true, headfull = true, layered = true }

--- @implNote read from the archive's name, because the index calls a 32-bit
--- build x86 or arm as well and lists some even when asked for 64 bits alone.
local function platform_of(package)
  for _, feature in ipairs(package.java_package_features) do
    if SPECIAL_BUILDS[feature] then return nil end
  end
  return PLATFORMS[string.match(package.name, "%-(%l[%w_]*)%.[%a%.]+$")]
end

local function packages_of(web, listing)
  local packages = {}
  local page = 1
  while true do
    local listed = daukle.json_parse(web.text(API .. listing .. "&page=" .. page))
    for index = 1, #listed do packages[#packages + 1] = listed[index] end
    if #listed < PAGE then return packages end
    page = page + 1
  end
end

return function(web, add)
  local seen = {}
  for _, listing in ipairs(LISTINGS) do
    for _, package in ipairs(packages_of(web, listing)) do
      local platform, build = platform_of(package), versions.normalized(versions.of_list(package.distro_version))
      if platform ~= nil and not seen[platform .. build] then
        seen[platform .. build] = true
        add{ version = versions.normalized(versions.of_list(package.java_version)), build = build,
             platform = platform, url = package.download_url, sha256 = package.sha256_hash }
      end
    end
  end
end
