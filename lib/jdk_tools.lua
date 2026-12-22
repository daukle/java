local jdks = daukle.require("lib/jdks")
local settings = daukle.require("lib/settings")

--- What the acquisition report calls a JDK, which is the only place a plugin
--- can say something to the person who builds.
local function label_of(pick)
  local build = pick.build ~= "" and "+" .. pick.build or ""
  local label = pick.vendor .. " " .. pick.version .. build
  if not pick.withdrawn then return label end
  return label .. ", withdrawn by its vendor" .. (pick.rebuild and ", which offers " .. pick.rebuild or "")
end

local function provision_jdk(context)
  local pick = jdks.for_host{ os = context.host.os, arch = context.host.arch,
                              libc = jdks.libc_of(context.host.os, daukle.tool, daukle.exec),
                              vendor = settings.vendor_of(context),
                              version = settings.version_of(context) }
  return daukle.provision{
    url = pick.url,
    sha256 = pick.sha256,
    as = label_of(pick),
  }, pick
end

local function executable(host_os, pick, name)
  local suffix = host_os == "windows" and ".exe" or ""
  return pick.home .. "/bin/" .. name .. suffix
end

--- The host variables that change what javac, java or jar does, so a build
--- would depend on the developer's shell rather than on the manifest.
---
--- @implNote blanked rather than removed, because daukle.exec's env can set a
--- variable and has no form that unsets one. Blank equals unset for CLASSPATH
--- and JDK_JAVAC_OPTIONS; for the three JVM ones the JVM still prints an empty
--- "Picked up" note, so only a variable the host actually sets is touched.
local HOST_VARIABLES = { "CLASSPATH", "JDK_JAVAC_OPTIONS", "JDK_JAVA_OPTIONS", "_JAVA_OPTIONS",
                         "JAVA_TOOL_OPTIONS" }

local function host_variables_blanked()
  local blanked = {}
  for _, name in ipairs(HOST_VARIABLES) do
    if daukle.env(name) ~= nil then blanked[name] = "" end
  end
  return blanked
end

local function run_tool(tool, argv, options)
  local isolated = { env = host_variables_blanked() }
  for name, value in pairs(options or {}) do isolated[name] = value end
  return daukle.exec(tool, argv, isolated)
end

--- The oldest JDK whose tools take long options, and whose javac takes --release.
local FIRST_WITH_LONG_OPTIONS = 9

--- Makes the folder javac writes classes to, which only Java 8's javac does not
--- make itself.
---
--- @implNote daukle.write makes a folder only around a file. A manifest is the
--- one file the jar tool leaves out of the archive it makes from that folder.
local function prepare_output(pick, folder)
  if pick.feature > 8 then return end
  daukle.write{ path = folder .. "/META-INF/MANIFEST.MF", text = "Manifest-Version: 1.0\n" }
end

--- The arguments that make jar write `file`, up to where its content starts.
local function jar_creation(pick, file, main_class)
  if pick.feature < FIRST_WITH_LONG_OPTIONS then
    if main_class ~= nil then return { "cfe", file, main_class } end
    return { "cf", file }
  end
  local argv = { "--create", "--file", file }
  if main_class ~= nil then
    argv[#argv + 1] = "--main-class"
    argv[#argv + 1] = main_class
  end
  return argv
end

local function jar_listing(pick, file)
  if pick.feature < FIRST_WITH_LONG_OPTIONS then return { "tf", file } end
  return { "--list", "--file", file }
end

--- The arguments that begin every javac, so that a compileArgs of the same
--- option still wins: the annotation processing and the `release`.
---
--- @implNote JDK 23 stopped running a processor it finds on the class path
--- unless processing is configured, so it is asked for; the older ones run it
--- by default, and refuse the option up to a late update of each. JDK 8 has
--- no --release, and its -source and -target do not hold back its own class
--- library.
local function compiler_arguments(pick, release)
  local argv = {}
  if pick.feature >= 21 then argv[1] = "-proc:full" end
  if release == nil then return argv end
  local options = pick.feature < FIRST_WITH_LONG_OPTIONS and { "-source", "-target" } or { "--release" }
  for _, option in ipairs(options) do
    argv[#argv + 1] = option
    argv[#argv + 1] = release
  end
  return argv
end

--[[ One argument per source would cap a project at about 250 files, and
     raising that would not help: Windows refuses a command line over 32767
     characters, which at ordinary path lengths is fewer sources still. An
     argfile turns the whole list into one argument. D-80.

     javac treats backslash as an escape INSIDE quotes, so an unescaped
     "C:\Users\..." arrives as "C:Users...". Quoting and doubling the
     backslashes is the one form that survives both a Windows path and a path
     containing a space; on POSIX the doubling matches nothing and the quoting
     is what carries the space. ]]
local function source_argfile(paths, name)
  local lines = {}
  for index = 1, #paths do
    lines[index] = '"' .. string.gsub(paths[index], "\\", "\\\\") .. '"'
  end
  return "@" .. daukle.write{ path = name, text = table.concat(lines, "\n") .. "\n" }
end

--[[ jar walks a tree recursively and prints it, which is the only enumeration
     available to a plugin: the sandbox has no directory verb and daukle.read
     takes one file. The tool is the JDK's own, already provisioned, so this
     costs no new acquisition and behaves the same on every platform.
     A nil return means the directory could not be read at all, which the
     caller reports as a missing source root rather than as a jar exit code. ]]
local function listed_entries(jar_tool, pick, archive, directory, suffix)
  local creation = jar_creation(pick, archive)
  for _, argument in ipairs{ "-C", directory, "." } do creation[#creation + 1] = argument end
  local created = run_tool(jar_tool, creation, { check = false })
  if created.code ~= 0 then return nil end
  local listed = run_tool(jar_tool, jar_listing(pick, archive), { capture = true })
  if listed.truncated then
    error('the listing of "' .. directory .. '" exceeded the 1 MiB daukle captures from a'
          .. ' tool, so it cannot be read in full: name "roots" explicitly for a tree'
          .. ' this large', 0)
  end
  local entries = {}
  for line in string.gmatch(listed.stdout, "[^\r\n]+") do
    if string.sub(line, -#suffix) == suffix then
      entries[#entries + 1] = line
    end
  end
  return entries
end

local function enumerated_sources(context, root, pick, source_root, archive)
  local jar_tool = root:tool(executable(context.host.os, pick, "jar"))
  local directory = context.root .. "/" .. source_root
  local entries = listed_entries(jar_tool, pick, archive, directory, ".java")
  if entries == nil then return nil end
  local paths = {}
  for index = 1, #entries do paths[index] = directory .. "/" .. entries[index] end
  return paths
end

local PROBE_ARCHIVE = ".daukle-probe.jar"

--[[ The sandbox has no directory verb, so presence is measured the only way a
     plugin can: jar refuses a directory that is not there and its exit code is
     the answer. A missing resource root must be OMITTED rather than passed,
     because "jar -C nosuchdir ." fails the whole invocation. D-81. ]]
local function readable_directory(context, root, pick, directory)
  local jar_tool = root:tool(executable(context.host.os, pick, "jar"))
  local absolute = context.root .. "/" .. directory
  local creation = jar_creation(pick, PROBE_ARCHIVE)
  for _, argument in ipairs{ "-C", absolute, "." } do creation[#creation + 1] = argument end
  local probed = run_tool(jar_tool, creation, { check = false })
  if probed.code ~= 0 then return nil end
  return absolute
end

local function resource_directories(context, root, pick, config, keys)
  local found = {}
  for index = 1, #keys do
    local directory = readable_directory(context, root, pick, keys[index](config))
    if directory ~= nil then found[#found + 1] = directory end
  end
  return found
end

return {
  provision_jdk = provision_jdk,
  executable = executable,
  prepare_output = prepare_output,
  jar_creation = jar_creation,
  compiler_arguments = compiler_arguments,
  source_argfile = source_argfile,
  run_tool = run_tool,
  enumerated_sources = enumerated_sources,
  readable_directory = readable_directory,
  resource_directories = resource_directories,
}
