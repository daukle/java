daukle.plugin{ api = 1, uses = { "env", "exec", "read", "tool", "write" }, env = { "GITHUB_TOKEN" } }

local downloads = daukle.require("lib/downloads")

daukle.toolchain{ name = "probe", generate = function() return {} end }

daukle.task{
  name = "probe:hostile-address",
  run = function() downloads.files({ 'https://example.com/"\noutput = "../../../../written' }) end,
}
