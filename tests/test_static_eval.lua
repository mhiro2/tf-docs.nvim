local MiniTest = require("mini.test")
local H = require("tests.helpers")

local T = MiniTest.new_set()
local expect = MiniTest.expect

---@param files table<string, string[]>
---@return string
local function module_dir_with(files)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  for name, lines in pairs(files) do
    vim.fn.writefile(lines, vim.fs.joinpath(dir, name))
  end
  return dir
end

T["static_eval.evaluate resolves references and templates"] = function()
  local static_eval = require("tf-docs.static_eval")
  local scope = {
    defaults = { namespace = "acme", empty = "", unset = false },
    assigned = {},
    locals = {
      registry = '"app.terraform.io/${var.namespace}"',
      source = '"${local.registry}/vpc/aws"',
      alias = "local.source",
      loop_a = "local.loop_b",
      loop_b = "local.loop_a",
      call = 'lower("X")',
    },
  }

  local cases = {
    { "var.namespace", "acme" },
    { " var . namespace ", "acme" },
    { "local.alias", "app.terraform.io/acme/vpc/aws" },
    { '"${ var.namespace }/vpc/aws"', "acme/vpc/aws" },
    { '"${~var.namespace~}"', "acme" },
    { '"  ${~ var.namespace ~}  /vpc/aws"', "acme/vpc/aws" },
    { '" ${var.namespace} /vpc"', " acme /vpc" },
    { "var.unset", nil },
    { '"pre${var.empty}post"', "prepost" },
    { '"$${var.namespace}"', "${var.namespace}" },
    { '"a\\"b"', 'a"b' },
    { "var.missing", nil },
    { "local.missing", nil },
    { "local.loop_a", nil },
    { "local.call", nil },
    { '"${var.missing}/vpc/aws"', nil },
    { '"%{ if true }x%{ endif }"', nil },
    { '"a" == "b" ? "c" : "d"', nil },
    { "data.x.y", nil },
  }
  for _, case in ipairs(cases) do
    expect.equality({ case[1], static_eval.evaluate(case[1], scope) }, { case[1], case[2] })
  end
end

T["static_eval.json_template keeps JSON strings as templates"] = function()
  local static_eval = require("tf-docs.static_eval")
  local scope = { defaults = { ns = "acme" }, assigned = {}, locals = {} }

  expect.equality(static_eval.evaluate(static_eval.json_template("${var.ns}/vpc/aws"), scope), "acme/vpc/aws")
  expect.equality(static_eval.evaluate(static_eval.json_template('a"b\\c\nd'), scope), 'a"b\\c\nd')
end

T["static_eval.scope reads variables and locals across files"] = function()
  H.reset_state()
  local static_eval = require("tf-docs.static_eval")
  local dir = module_dir_with({
    ["variables.tf"] = {
      'variable "namespace" {',
      "  type    = string",
      '  default = "base"',
      "}",
      'variable "computed" { default = upper("x") }',
      'variable "number" { default = 3 }',
      'variable "from_tfvars" {}',
    },
    ["locals.tf"] = {
      "locals {",
      '  source = "${var.namespace}/vpc/aws"',
      "  tags   = { a = 1, b = 2 }",
      "}",
    },
    ["more.tf.json"] = {
      '{"locals":{"json_source":"${var.namespace}/json/aws"},',
      ' "variable":{"json_var":{"default":"from-json"}}}',
    },
    ["override.tf"] = { 'variable "namespace" { default = "override" }' },
  })

  local scope = static_eval.scope(dir)
  expect.equality(scope.defaults, {
    namespace = "override",
    computed = false,
    number = false,
    from_tfvars = false,
    json_var = "from-json",
  })
  expect.equality(scope.locals.source, '"${var.namespace}/vpc/aws"')
  expect.equality(scope.locals.tags, "{ a = 1, b = 2 }")
  expect.equality(static_eval.evaluate("local.source", scope), "override/vpc/aws")
  expect.equality(static_eval.evaluate("local.json_source", scope), "override/json/aws")

  vim.fn.delete(dir, "rf")
end

---@param scope TfDocsStaticScope
---@param names string[]
---@return table<string, string|false>
local function values(scope, names)
  local static_eval = require("tf-docs.static_eval")
  local out = {}
  for _, name in ipairs(names) do
    out[name] = static_eval.evaluate("var." .. name, scope) or false
  end
  return out
end

T["static_eval.scope applies tfvars files in Terraform order"] = function()
  H.reset_state()
  local static_eval = require("tf-docs.static_eval")
  local dir = module_dir_with({
    ["main.tf"] = {
      'variable "a" { default = "default" }',
      'variable "b" { default = "default" }',
      'variable "c" { default = "default" }',
      'variable "d" { default = "default" }',
      'variable "e" { default = "default" }',
      'variable "f" { default = "default" }',
      'variable "g" { const = true }',
    },
    ["terraform.tfvars"] = { 'b = "tfvars"', 'c = "tfvars"', 'd = "tfvars"', 'e = "tfvars"' },
    ["terraform.tfvars.json"] = { '{"c":"tfvars.json","d":"tfvars.json","e":"tfvars.json"}' },
    ["a.auto.tfvars"] = { 'd = "a.auto"', 'e = "a.auto"' },
    ["b.auto.tfvars.json"] = { '{"e":"b.auto.json"}' },
    ["ignored.tfvars"] = { 'a = "ignored"' },
  })

  local names = { "a", "b", "c", "d", "e", "f", "g", "undeclared" }
  local got = H.with_patches({
    { target = vim.env, key = "TF_VAR_a", value = "env" },
    { target = vim.env, key = "TF_VAR_b", value = "env" },
    { target = vim.env, key = "TF_VAR_g", value = "env" },
    { target = vim.env, key = "TF_VAR_undeclared", value = "env" },
  }, function()
    return {
      root = values(static_eval.scope(dir, dir), names),
      -- A child module gets values from its caller, never from these.
      child = values(static_eval.scope(dir, vim.fs.dirname(dir)), names),
    }
  end)

  expect.equality(got.root, {
    a = "env",
    b = "tfvars",
    c = "tfvars.json",
    d = "a.auto",
    e = "b.auto.json",
    f = "default",
    g = "env",
    undeclared = false,
  })
  expect.equality(got.child, {
    a = "default",
    b = "default",
    c = "default",
    d = "default",
    e = "default",
    f = "default",
    g = false,
    undeclared = false,
  })

  vim.fn.delete(dir, "rf")
end

T["static_eval.scope follows edits to tfvars files"] = function()
  H.reset_state()
  local static_eval = require("tf-docs.static_eval")
  local dir = module_dir_with({
    ["main.tf"] = { 'variable "ns" { const = true }' },
  })
  expect.equality(static_eval.evaluate("var.ns", static_eval.scope(dir, dir)), nil)

  vim.fn.writefile({ 'ns = "late"' }, vim.fs.joinpath(dir, "terraform.tfvars"))
  expect.equality(static_eval.evaluate("var.ns", static_eval.scope(dir, dir)), "late")

  vim.fn.delete(dir, "rf")
end

T["resolver opens a module whose source is a variable or local"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")
  local dir = module_dir_with({
    ["main.tf"] = {
      'variable "namespace" {',
      "  const   = true",
      '  default = "terraform-aws-modules"',
      "}",
      'locals { vpc = "${var.namespace}/vpc/aws" }',
    },
  })

  local resolved_url, trace = resolver.resolve(0, {
    module_dir = dir,
    workspace_root = dir,
    context = {
      kind = "module",
      module_source_expression = "local.vpc",
      module_source_reason = "module-source-expression",
    },
  })
  expect.equality(resolved_url, "https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws")
  expect.equality(trace.module_source, "terraform-aws-modules/vpc/aws")
  expect.equality(trace.module_source_expression, "local.vpc")
  expect.equality(trace.module_source_reason, nil)
  expect.equality(trace.reason, nil)

  local unresolved_url, unresolved = resolver.resolve(0, {
    module_dir = dir,
    workspace_root = dir,
    context = {
      kind = "module",
      module_source_expression = "var.other",
      module_source_reason = "module-source-expression",
    },
  })
  expect.equality(unresolved_url, nil)
  expect.equality(unresolved.reason, "module-source-expression")
  expect.equality(unresolved.module_source_expression, "var.other")

  vim.fn.delete(dir, "rf")
end

return T
