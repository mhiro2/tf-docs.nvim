local MiniTest = require("mini.test")

local T = MiniTest.new_set()
local expect = MiniTest.expect

T["exact accepts only a constraint that pins one version"] = function()
  local version_constraint = require("tf-docs.version_constraint")
  local cases = {
    ["5.1.2"] = "5.1.2",
    ["= 5.1.2"] = "5.1.2",
    [" =5.1.2 "] = "5.1.2",
    ["v5.1.2"] = "5.1.2",
    ["= 5.1"] = "5.1.0",
    ["5.01.2"] = "5.1.2",
    ["1.0.0-beta.1"] = "1.0.0-beta.1",
    ["= 1.0.0+build.5"] = "1.0.0",
    ["1.2.3rc1"] = "1.2.3-rc1",
    ["1.2.3.4"] = "1.2.3.4",
    ["~> 5.1"] = false,
    [">= 5.0.0"] = false,
    ["5.1.2, < 6.0.0"] = false,
    ["!= 5.1.2"] = false,
    ["5.1.2.."] = false,
    ["5.1.2-"] = false,
    ["latest"] = false,
  }
  for constraint, expected in pairs(cases) do
    expect.equality({ constraint, version_constraint.exact(constraint) }, { constraint, expected or nil })
  end
end

T["allows follows Terraform's constraint operators"] = function()
  local version_constraint = require("tf-docs.version_constraint")
  local cases = {
    { "~> 1.0.4", "1.0.10", true },
    { "~> 1.0.4", "1.1.0", false },
    { "~> 1.0.4", "1.0.3", false },
    { "~> 1.1", "1.10.0", true },
    { "~> 1.1", "2.0.0", false },
    -- A one-segment bound fixes no segment, as in go-version.
    { "~> 1", "1.9.0", true },
    { "~> 1", "2.0.0", true },
    { "~> 1", "0.9.0", false },
    { ">= 1.2.3.4", "1.2.3", false },
    { ">= 1.2.3.4", "1.2.3.5", true },
    { ">= 1.2.0, < 2.0.0", "1.9.9", true },
    { ">= 1.2.0, < 2.0.0", "2.0.0", false },
    { "!= 1.2.0", "1.2.0", false },
    { "> 1.2", "1.2.1", true },
    { "<= 1.2", "1.2.0", true },
    { "1.2.3", "1.2.3", true },
    -- A prerelease matches only a bound with a prerelease of the same release.
    { ">= 1.0.0", "2.0.0-rc.1", false },
    { "= 2.0.0-rc.1", "2.0.0-rc.1", true },
    { ">= 1.2.3-rc.1", "1.2.3-rc.2", true },
    { ">= 1.2.3-rc.1", "1.2.4-rc.1", false },
    { ">= 1.2.3-rc.1", "1.2.3", true },
    { "~> 1.2.3-rc.1", "1.2.3", false },
    { "~> 1.0", "1.0.0+build", true },
  }
  for _, case in ipairs(cases) do
    expect.equality({ case[1], case[2], version_constraint.allows(case[1], case[2]) }, case)
  end
  expect.equality(version_constraint.allows("whatever", "1.0.0"), nil)
  expect.equality(version_constraint.allows(">= 1.0", "not a version"), nil)
end

return T
