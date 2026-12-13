local MiniTest = require("mini.test")
local H = require("tests.helpers")

local T = MiniTest.new_set()
local expect = MiniTest.expect

T["resolver builds URL with anchor"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    enable_anchor = true,
    anchor_providers_allowlist = { "hashicorp/aws" },
    default_version = "9.9.9",
  })

  local resolver = require("tf-docs.resolver")
  local resolved_url, trace = resolver.resolve(0, {
    context = {
      kind = "resource",
      type = "aws_instance",
      anchor_candidate = "tags",
    },
  })

  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/resources/instance#tags-1"
  )
  expect.equality(trace.provider_source, "hashicorp/aws")
  expect.equality(trace.provider_version, "9.9.9")
end

T["resolver infers provider prefix using first underscore"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    default_version = "9.9.9",
  })

  local resolver = require("tf-docs.resolver")
  local resolved_url, trace = resolver.resolve(0, {
    context = {
      kind = "resource",
      type = "aws_security_group_rule",
      anchor_candidate = nil,
    },
  })

  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/resources/security_group_rule"
  )
  expect.equality(trace.provider_source, "hashicorp/aws")
end

T["resolver supports every provider-backed block kind"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    default_version = "9.9.9",
  })

  local resolver = require("tf-docs.resolver")
  local cases = {
    { kind = "resource", type = "aws_instance", path = "resources/instance" },
    { kind = "data", type = "aws_ami", path = "data-sources/ami" },
    { kind = "ephemeral", type = "aws_ssm_parameter", path = "ephemeral-resources/ssm_parameter" },
    { kind = "action", type = "aws_events_put_events", path = "actions/events_put_events" },
    { kind = "list", type = "aws_vpc", path = "list-resources/vpc" },
  }
  for _, case in ipairs(cases) do
    local resolved_url, trace = resolver.resolve(0, {
      context = {
        kind = case.kind,
        type = case.type,
        anchor_candidate = nil,
      },
    })

    expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/" .. case.path)
    expect.equality(trace.kind, case.kind)
    expect.equality(trace.provider_source, "hashicorp/aws")
  end
end

T["resolver supports provider_overrides without breaking type prefix stripping"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    default_version = "9.9.9",
    provider_overrides = { google = "google-beta" },
  })

  local resolver = require("tf-docs.resolver")
  local resolved_url, trace = resolver.resolve(0, {
    context = {
      kind = "resource",
      type = "google_compute_instance",
      anchor_candidate = nil,
    },
  })

  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/google-beta/9.9.9/docs/resources/compute_instance"
  )
  expect.equality(trace.provider_source, "hashicorp/google-beta")
end

T["anchor allowlist OFF keeps URL without anchor"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    enable_anchor = true,
    anchor_providers_allowlist = {},
    default_version = "9.9.9",
  })

  local resolver = require("tf-docs.resolver")
  local resolved_url, _ = resolver.resolve(0, {
    context = { kind = "resource", type = "aws_instance", anchor_candidate = "tags" },
  })

  expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/resources/instance")
end

T["resolver redacts HTTP, SSH, and SCP credentials from module URL and trace"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")
  local cases = {
    {
      source = "https://user:secret@example.com/org/repo.git?token=secret",
      expected = "https://example.com/org/repo",
    },
    {
      source = "git::ssh://user:secret@example.com:22/org/repo.git//module?token=secret",
      expected = "https://example.com/org/repo",
    },
    {
      source = "secret@example.com:org/repo.git//module?token=secret",
      expected = "https://example.com/org/repo",
    },
  }

  for _, case in ipairs(cases) do
    local resolved_url, trace = resolver.resolve(0, {
      context = {
        kind = "module",
        module_source = case.source,
      },
    })

    expect.equality(resolved_url, case.expected)
    expect.equality(trace.module_source, case.expected)
    expect.equality(trace.url, case.expected)
  end
end

T["integration: resolver.resolve() works end-to-end with workspace discovery + ts.get_context"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  config.setup({
    default_version = "9.9.9",
    provider_overrides = { google = "google-beta" },
    enable_anchor = true,
    anchor_providers_allowlist = { "hashicorp/google-beta" },
  })

  local resolver = require("tf-docs.resolver")
  local file = H.fixture_path("integration_project", "main.tf")

  local resolved_url, trace = H.with_scratch_buf({
    name = file,
    lines = {
      'resource "google_compute_instance" "x" {',
      "  provider = google.foo",
      "  labels = {",
      '    env = "dev"',
      "  }",
      "}",
    },
    cursor = { 3, 2 },
  }, function(_)
    return resolver.resolve(0)
  end)

  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/google-beta/4.80.0/docs/resources/compute_instance#labels-1"
  )
  expect.equality(trace.module_dir, H.fixture_path("integration_project"))
  expect.equality(trace.workspace_root, H.fixture_path("integration_project"))
  expect.equality(trace.provider_source, "hashicorp/google-beta")
  expect.equality(trace.provider_version, "4.80.0")
end

T["resolver preserves the explicit reason for a module source expression"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")
  local resolved_url, trace = resolver.resolve(0, {
    context = {
      kind = "module",
      module_source = nil,
      module_source_reason = "module-source-expression",
    },
  })

  expect.equality(resolved_url, nil)
  expect.equality(trace.module_source_reason, "module-source-expression")
  expect.equality(trace.reason, "module-source-expression")
end

---@param workspace_root string
---@param modules table[]
---@param data_dir string|nil
local function write_module_manifest(workspace_root, modules, data_dir)
  local dir = vim.fs.joinpath(workspace_root, data_dir or ".terraform", "modules")
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ vim.json.encode({ Modules = modules }) }, vim.fs.joinpath(dir, "modules.json"))
end

---@param context table
---@param scopes table
---@return string|nil, TfDocsTrace
local function resolve_module(context, scopes)
  context.kind = "module"
  context.module_name = context.module_name or "vpc"
  context.module_source = context.module_source or "terraform-aws-modules/vpc/aws"
  return require("tf-docs.resolver").resolve(0, vim.tbl_extend("force", scopes, { context = context }))
end

local VPC_URL = "https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws"

T["resolver pins a Registry module to an exact version argument"] = function()
  H.reset_state()
  local scopes = { module_dir = vim.fn.tempname(), workspace_root = vim.fn.tempname() }

  local resolved_url, trace = resolve_module({ module_version = "= 5.1.2" }, scopes)
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
  expect.equality(trace.module_version, "5.1.2")
  expect.equality(trace.module_version_from, "version")

  resolved_url = resolve_module({ module_version = "~> 5.1" }, scopes)
  expect.equality(resolved_url, VPC_URL)

  -- Only a Registry module has versioned docs.
  resolved_url = resolve_module({ module_source = "github.com/org/repo", module_version = "1.0.0" }, scopes)
  expect.equality(resolved_url, "https://github.com/org/repo")
end

T["resolver evaluates a module version expression"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    'variable "vpc_version" {',
    '  default = "5.1.2"',
    "}",
  }, vim.fs.joinpath(workspace_root, "variables.tf"))

  local resolved_url, trace = resolve_module(
    { module_version_expression = "var.vpc_version" },
    { module_dir = workspace_root, workspace_root = workspace_root }
  )
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
  expect.equality(trace.module_version_expression, "var.vpc_version")
  expect.equality(trace.module_version_from, "version")
end

T["resolver uses the version terraform init installed for a module"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    {
      Key = "vpc",
      Source = "registry.terraform.io/terraform-aws-modules/vpc/aws",
      Version = "5.1.2",
      Dir = ".terraform/modules/vpc",
    },
  })
  local scopes = { module_dir = workspace_root, workspace_root = workspace_root }

  local resolved_url, trace = resolve_module({ module_version = "~> 5.1" }, scopes)
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
  expect.equality(trace.module_version_from, "modules.json")

  resolved_url = resolve_module({}, scopes)
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")

  -- The installed module no longer matches the source: init has not run yet.
  resolved_url = resolve_module({ module_source = "terraform-aws-modules/eks/aws" }, scopes)
  expect.equality(resolved_url, "https://registry.terraform.io/modules/terraform-aws-modules/eks/aws")

  resolved_url = resolve_module({ module_name = "other" }, scopes)
  expect.equality(resolved_url, VPC_URL)
end

T["resolver finds the installed version of a call inside a child module"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  local module_dir = vim.fs.joinpath(workspace_root, "modules", "network")
  vim.fn.mkdir(module_dir, "p")
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "network", Source = "./modules/network", Dir = "modules/network" },
    {
      Key = "network.vpc",
      Source = "registry.opentofu.org/Terraform-AWS-Modules/vpc/aws",
      Version = "5.1.2",
      Dir = ".terraform/modules/network.vpc",
    },
  })

  local resolved_url = resolve_module({}, { module_dir = module_dir, workspace_root = workspace_root })
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")

  -- A child module with its own main.tf is detected as a workspace of its
  -- own; the manifest is still found in the directory above.
  resolved_url = resolve_module({}, { module_dir = module_dir, workspace_root = module_dir })
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
end

T["resolver ignores an installed version the constraint excludes"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "vpc", Source = "terraform-aws-modules/vpc/aws", Version = "5.1.2", Dir = ".terraform/modules/vpc" },
  })
  local scopes = { module_dir = workspace_root, workspace_root = workspace_root }

  -- The constraint changed and init has not run again.
  expect.equality(resolve_module({ module_version = "~> 6.0" }, scopes), VPC_URL)
  expect.equality(resolve_module({ module_version = ">= 5.0, < 5.1" }, scopes), VPC_URL)
  expect.equality(resolve_module({ module_version = "~> 5.1.0" }, scopes), VPC_URL .. "/5.1.2")
end

T["resolver prefers the installed version over an evaluated version expression"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    'variable "vpc_version" {',
    '  default = "5.0.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, "variables.tf"))
  local scopes = { module_dir = workspace_root, workspace_root = workspace_root }
  local context = { module_version_expression = "var.vpc_version" }

  -- Without a manifest the evaluated default is the best guess.
  expect.equality(resolve_module(vim.deepcopy(context), scopes), VPC_URL .. "/5.0.0")

  -- init ran with another value, e.g. from -var or a caller.
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "vpc", Source = "terraform-aws-modules/vpc/aws", Version = "5.1.2", Dir = ".terraform/modules/vpc" },
  })
  local resolved_url, trace = resolve_module(vim.deepcopy(context), scopes)
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
  expect.equality(trace.module_version_from, "modules.json")
end

T["resolver checks the installed module's full source and a parenthesized constraint"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    {
      Key = "vpc",
      Source = "registry.terraform.io/terraform-aws-modules/vpc/aws//modules/vpc-endpoints",
      Version = "5.1.2",
      Dir = ".terraform/modules/vpc/modules/vpc-endpoints",
    },
  })
  local scopes = { module_dir = workspace_root, workspace_root = workspace_root }

  local source = "terraform-aws-modules/vpc/aws//modules/vpc-endpoints"
  expect.equality(resolve_module({ module_source = source }, scopes), VPC_URL .. "/5.1.2")
  -- The subdirectory changed and init has not run again.
  expect.equality(resolve_module({ module_source = "terraform-aws-modules/vpc/aws//modules/other" }, scopes), VPC_URL)
  expect.equality(resolve_module({ module_source = source, module_version_expression = '("~> 6.0")' }, scopes), VPC_URL)
end

T["resolver does not read a manifest under an absolute TF_DATA_DIR"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  local data_dir = vim.fn.tempname()
  vim.fn.mkdir(vim.fs.joinpath(data_dir, "modules"), "p")
  vim.fn.writefile({
    vim.json.encode({
      Modules = {
        { Key = "", Source = "", Dir = "." },
        { Key = "vpc", Source = "terraform-aws-modules/vpc/aws", Version = "5.1.2", Dir = "x" },
      },
    }),
  }, vim.fs.joinpath(data_dir, "modules", "modules.json"))
  vim.fn.mkdir(workspace_root, "p")

  local saved = vim.env.TF_DATA_DIR
  vim.env.TF_DATA_DIR = data_dir
  local ok, resolved_url = pcall(resolve_module, {}, { module_dir = workspace_root, workspace_root = workspace_root })
  vim.env.TF_DATA_DIR = saved
  expect.equality(ok, true)
  expect.equality(resolved_url, VPC_URL)
end

T["resolver finds the manifest above a module linked from outside the tree"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  local shared = vim.fn.tempname()
  vim.fn.mkdir(vim.fs.joinpath(workspace_root, "modules"), "p")
  vim.fn.mkdir(shared, "p")
  local link = vim.fs.joinpath(workspace_root, "modules", "network")
  vim.uv.fs_symlink(shared, link)
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "network", Source = "./modules/network", Dir = "modules/network" },
    { Key = "network.vpc", Source = "terraform-aws-modules/vpc/aws", Version = "5.1.2", Dir = ".terraform/modules/n" },
  })

  local resolved_url = resolve_module({}, { module_dir = link, workspace_root = link })
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
end

T["resolver ignores an installed version that depends on the caller"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  local module_dir = vim.fs.joinpath(workspace_root, "modules", "network")
  vim.fn.mkdir(module_dir, "p")
  local source = "registry.terraform.io/terraform-aws-modules/vpc/aws"
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "a", Source = "./modules/network", Dir = "modules/network" },
    { Key = "b", Source = "./modules/network", Dir = "modules/network" },
    { Key = "a.vpc", Source = source, Version = "5.1.2", Dir = ".terraform/modules/a.vpc" },
    { Key = "b.vpc", Source = source, Version = "5.0.0", Dir = ".terraform/modules/b.vpc" },
  })

  local resolved_url = resolve_module({}, { module_dir = module_dir, workspace_root = workspace_root })
  expect.equality(resolved_url, VPC_URL)
end

T["resolver reads the module manifest from TF_DATA_DIR"] = function()
  H.reset_state()
  local workspace_root = vim.fn.tempname()
  write_module_manifest(workspace_root, {
    { Key = "", Source = "", Dir = "." },
    { Key = "vpc", Source = "terraform-aws-modules/vpc/aws", Version = "5.1.2", Dir = "data/modules/vpc" },
  }, "data")

  local saved = vim.env.TF_DATA_DIR
  vim.env.TF_DATA_DIR = "data"
  local ok, resolved_url = pcall(resolve_module, {}, { module_dir = workspace_root, workspace_root = workspace_root })
  vim.env.TF_DATA_DIR = saved
  expect.equality(ok, true)
  expect.equality(resolved_url, VPC_URL .. "/5.1.2")
end

---@param files table<string, string[]>
---@return string module_dir
local function write_module(files)
  local module_dir = vim.fn.tempname()
  vim.fn.mkdir(module_dir, "p")
  for name, lines in pairs(files) do
    vim.fn.writefile(lines, vim.fs.joinpath(module_dir, name))
  end
  return module_dir
end

T["resolver follows a reference to the block it names"] = function()
  H.reset_state()
  require("tf-docs.config").setup({
    default_version = "9.9.9",
    anchor_providers_allowlist = { "hashicorp/aws", "hashicorp/google-beta" },
  })
  local resolver = require("tf-docs.resolver")
  local module_dir = write_module({
    ["main.tf"] = {
      'resource "google_compute_instance" "vm" {',
      "  provider = google-beta",
      "}",
      'data "aws_ami" "ubuntu" {}',
      'module "vpc" {',
      '  source  = "terraform-aws-modules/vpc/aws"',
      '  version = "5.1.2"',
      "}",
    },
  })
  local scopes = { module_dir = module_dir, workspace_root = module_dir }
  local function resolve(context)
    return resolver.resolve(0, vim.tbl_extend("force", scopes, { context = context }))
  end

  local resolved_url, trace = resolve({
    kind = "resource",
    type = "google_compute_instance",
    reference_name = "vm",
    anchor_candidate = "self_link",
  })
  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/google-beta/9.9.9/docs/resources/compute_instance#self_link-1"
  )
  expect.equality(trace.reference, "google_compute_instance.vm")

  resolved_url, trace = resolve({ kind = "data", type = "aws_ami", reference_name = "ubuntu", anchor_candidate = "id" })
  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/data-sources/ami#id-1"
  )
  expect.equality(trace.reference, "data.aws_ami.ubuntu")

  resolved_url, trace = resolve({ kind = "module", module_name = "vpc", reference_name = "vpc" })
  expect.equality(resolved_url, "https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/5.1.2")
  expect.equality(trace.reference, "module.vpc")
end

T["resolver falls back to the enclosing block for an undeclared reference"] = function()
  H.reset_state()
  require("tf-docs.config").setup({ default_version = "9.9.9" })
  local resolver = require("tf-docs.resolver")
  local module_dir = write_module({ ["main.tf"] = { 'resource "aws_instance" "web" {}' } })
  local scopes = { module_dir = module_dir, workspace_root = module_dir }
  local enclosing = { kind = "resource", type = "aws_instance" }

  -- e.g. the iterator of `dynamic "ingress_rule"`: ingress_rule.value
  local resolved_url, trace = resolver.resolve(
    0,
    vim.tbl_extend("force", scopes, {
      context = { kind = "resource", type = "ingress_rule", reference_name = "value", enclosing = enclosing },
    })
  )
  expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/aws/9.9.9/docs/resources/instance")
  expect.equality(trace.reference, nil)

  resolved_url, trace = resolver.resolve(
    0,
    vim.tbl_extend("force", scopes, {
      context = { kind = "module", module_name = "missing", reference_name = "missing" },
    })
  )
  expect.equality(resolved_url, nil)
  expect.equality(trace.reason, "no-context")
end

T["resolver follows a prefixed reference without a declaration"] = function()
  H.reset_state()
  require("tf-docs.config").setup({ default_version = "9.9.9" })
  local resolver = require("tf-docs.resolver")
  local module_dir = write_module({ ["main.tf"] = { 'check "health" {', '  data "http" "endpoint" {}', "}" } })

  -- A data source scoped to a check block is not indexed.
  local resolved_url, trace = resolver.resolve(0, {
    module_dir = module_dir,
    workspace_root = module_dir,
    context = { kind = "data", type = "http", reference_name = "endpoint", reference_prefixed = true },
  })
  expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/http/9.9.9/docs/data-sources/http")
  expect.equality(trace.reference, "data.http.endpoint")
end

T["resolver reads declarations from JSON and override files"] = function()
  H.reset_state()
  require("tf-docs.config").setup({ default_version = "9.9.9" })
  local resolver = require("tf-docs.resolver")
  local module_dir = write_module({
    ["main.tf.json"] = {
      vim.json.encode({
        module = { vpc = { source = "terraform-aws-modules/vpc/aws" } },
        resource = { google_compute_instance = { { vm = { provider = "google-beta.west" } } } },
      }),
    },
    ["override.tf"] = {
      'module "vpc" {',
      '  source = "terraform-aws-modules/eks/aws"',
      "}",
    },
    ["z_override.tf.json"] = {
      vim.json.encode({ module = { vpc = { { version = "1.0.0" }, { version = "2.0.0" } } } }),
    },
  })
  local scopes = { module_dir = module_dir, workspace_root = module_dir }

  local resolved_url = resolver.resolve(
    0,
    vim.tbl_extend("force", scopes, {
      context = { kind = "module", module_name = "vpc", reference_name = "vpc" },
    })
  )
  expect.equality(resolved_url, "https://registry.terraform.io/modules/terraform-aws-modules/eks/aws/2.0.0")

  resolved_url = resolver.resolve(
    0,
    vim.tbl_extend("force", scopes, {
      context = { kind = "resource", type = "google_compute_instance", reference_name = "vm" },
    })
  )
  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/google-beta/9.9.9/docs/resources/compute_instance"
  )
end

T["resolver reads provider source from the module and version from the workspace"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")
  local file = H.fixture_path("workspace_scope", "modules", "network", "resource.tf")

  local resolved_url, trace = H.with_scratch_buf(
    { name = file, lines = { 'resource "aws_instance" "x" {}' } },
    function(bufnr)
      return resolver.resolve(bufnr, {
        context = { kind = "resource", type = "aws_instance" },
      })
    end
  )

  expect.equality(resolved_url, "https://registry.terraform.io/providers/acme/aws/7.8.9/docs/resources/instance")
  expect.equality(trace.module_dir, H.fixture_path("workspace_scope", "modules", "network"))
  expect.equality(trace.workspace_root, H.fixture_path("workspace_scope"))
  expect.equality(trace.provider_source, "acme/aws")
  expect.equality(trace.provider_version, "7.8.9")
end

T["source-less override uses the implied provider instead of a stale lockfile source"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  local resolver = require("tf-docs.resolver")
  config.setup({ default_version = "9.9.9" })

  local workspace_root = vim.fn.tempname()
  local module_dir = vim.fs.joinpath(workspace_root, "module")
  vim.fn.mkdir(module_dir, "p")
  vim.fn.writefile({
    'terraform { required_providers { google = { source = "acme/google" } } }',
  }, vim.fs.joinpath(module_dir, "dependencies.tf"))
  vim.fn.writefile({
    'terraform { required_providers { google = { version = "~> 6.0" } } }',
  }, vim.fs.joinpath(module_dir, "override.tf"))
  vim.fn.writefile({
    'provider "registry.terraform.io/acme/google" {',
    '  version = "1.0.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, ".terraform.lock.hcl"))

  local resolved_url, trace = resolver.resolve(0, {
    context = { kind = "resource", type = "google_compute_instance" },
    module_dir = module_dir,
    workspace_root = workspace_root,
  })

  expect.equality(
    resolved_url,
    "https://registry.terraform.io/providers/hashicorp/google/9.9.9/docs/resources/compute_instance"
  )
  expect.equality(trace.provider_source, "hashicorp/google")
  expect.equality(trace.provider_version, "9.9.9")

  vim.fn.delete(workspace_root, "rf")
end

T["resolver falls back to the lock file for a source expression without a static value"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")

  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    "terraform { required_providers {",
    "  aws    = { source = var.aws_source }",
    "  google = { source = var.google_source }",
    "  http   = { source = var.http_source }",
    "} }",
  }, vim.fs.joinpath(workspace_root, "main.tf"))
  vim.fn.writefile({
    'provider "registry.terraform.io/acme/aws" {',
    '  version = "1.2.3"',
    "}",
    'provider "registry.terraform.io/hashicorp/http" {',
    '  version = "3.0.0"',
    "}",
    'provider "registry.terraform.io/acme/http" {',
    '  version = "1.0.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, ".terraform.lock.hcl"))
  local scope = { module_dir = workspace_root, workspace_root = workspace_root }

  local resolved_url, trace =
    resolver.resolve(0, vim.tbl_extend("force", scope, { context = { kind = "resource", type = "aws_instance" } }))
  expect.equality(resolved_url, "https://registry.terraform.io/providers/acme/aws/1.2.3/docs/resources/instance")
  expect.equality(trace.provider_source, "acme/aws")

  local unresolved_url, unresolved = resolver.resolve(
    0,
    vim.tbl_extend("force", scope, { context = { kind = "resource", type = "google_compute_instance" } })
  )
  expect.equality(unresolved_url, nil)
  expect.equality(unresolved.provider, "google")
  expect.equality(unresolved.reason, "provider-source-expression")

  -- Two locked namespaces: the expression may pick either, so none is guessed.
  local ambiguous_url, ambiguous = resolver.resolve(
    0,
    vim.tbl_extend("force", scope, { context = { kind = "data", type = "http", provider_hint = "http" } })
  )
  expect.equality(ambiguous_url, nil)
  expect.equality(ambiguous.reason, "provider-source-expression")

  vim.fn.delete(workspace_root, "rf")
end

T["resolver opens the provider docs index for provider blocks"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")

  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    'terraform { required_providers { cloud = { source = "Acme/Cloud" } } }',
  }, vim.fs.joinpath(workspace_root, "main.tf"))
  vim.fn.writefile({
    'provider "registry.terraform.io/acme/cloud" {',
    '  version = "2.0.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, ".terraform.lock.hcl"))

  local resolved_url, trace = resolver.resolve(0, {
    context = { kind = "provider", provider_hint = "cloud" },
    module_dir = workspace_root,
    workspace_root = workspace_root,
  })

  expect.equality(resolved_url, "https://registry.terraform.io/providers/acme/cloud/2.0.0/docs")
  expect.equality(trace.provider, "cloud")
  expect.equality(trace.provider_source, "acme/cloud")
  expect.equality(trace.provider_version, "2.0.0")
  expect.equality(trace.version_fallback, nil)

  vim.fn.delete(workspace_root, "rf")
end

T["resolver opens provider-defined function docs"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")

  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    'provider "registry.terraform.io/hashicorp/aws" {',
    '  version = "6.1.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, ".terraform.lock.hcl"))
  local scope = { module_dir = workspace_root, workspace_root = workspace_root }

  local resolved_url, trace = resolver.resolve(
    0,
    vim.tbl_extend("force", scope, {
      context = { kind = "function", type = "arn_parse", provider_hint = "aws", anchor_candidate = nil },
    })
  )
  expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/aws/6.1.0/docs/functions/arn_parse")
  expect.equality(trace.provider_source, "hashicorp/aws")

  local function function_url(provider, name)
    return (
      resolver.resolve(
        0,
        vim.tbl_extend("force", scope, { context = { kind = "function", type = name, provider_hint = provider } })
      )
    )
  end
  local builtin = "https://developer.hashicorp.com/terraform/language/functions/terraform-encode_tfvars"

  -- An undeclared `terraform` can only be the built-in provider.
  expect.equality(function_url("terraform", "encode_tfvars"), builtin)

  -- Otherwise the declared source decides, whatever the local name.
  vim.fn.writefile({
    "terraform { required_providers {",
    '  tf        = { source = "terraform.io/builtin/terraform" }',
    '  terraform = { source = "acme/terraform" }',
    "} }",
  }, vim.fs.joinpath(workspace_root, "main.tf"))
  expect.equality(function_url("tf", "encode_tfvars"), builtin)
  expect.equality(
    function_url("terraform", "encode_tfvars"),
    "https://registry.terraform.io/providers/acme/terraform/latest/docs/functions/encode_tfvars"
  )

  vim.fn.delete(workspace_root, "rf")
end

T["resolver uses versions from an OpenTofu dependency lock file"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")

  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  vim.fn.writefile({
    'provider "registry.opentofu.org/hashicorp/aws" {',
    '  version = "5.80.0"',
    "}",
  }, vim.fs.joinpath(workspace_root, ".terraform.lock.hcl"))

  local resolved_url, trace = resolver.resolve(0, {
    context = { kind = "resource", type = "aws_instance" },
    module_dir = workspace_root,
    workspace_root = workspace_root,
  })

  expect.equality(resolved_url, "https://registry.terraform.io/providers/hashicorp/aws/5.80.0/docs/resources/instance")
  expect.equality(trace.provider_source, "hashicorp/aws")
  expect.equality(trace.provider_version, "5.80.0")

  vim.fn.delete(workspace_root, "rf")
end

T["resolver records why the provider version is a fallback"] = function()
  H.reset_state()
  local config = require("tf-docs.config")
  local resolver = require("tf-docs.resolver")
  config.setup({ default_version = "9.9.9" })

  local workspace_root = vim.fn.tempname()
  vim.fn.mkdir(workspace_root, "p")
  local lock_path = vim.fs.joinpath(workspace_root, ".terraform.lock.hcl")

  local function resolve(type_name)
    local _, trace = resolver.resolve(0, {
      context = { kind = "resource", type = type_name },
      module_dir = workspace_root,
      workspace_root = workspace_root,
    })
    return trace
  end

  local trace = resolve("aws_instance")
  expect.equality(trace.provider_version, "9.9.9")
  expect.equality(trace.version_fallback, "lockfile-missing")

  -- A directory in place of the lock file exists but cannot be read.
  vim.fn.mkdir(lock_path, "p")
  trace = resolve("aws_instance")
  expect.equality(trace.version_fallback, "lockfile-unreadable")
  vim.fn.delete(lock_path, "rf")

  vim.fn.writefile({
    'provider "registry.terraform.io/hashicorp/aws" {',
    '  version = "5.0.0"',
    "}",
    'provider "registry.terraform.io/hashicorp/google" {',
    "}",
    'provider "registry.terraform.io/hashicorp/azurerm" {',
    '  version = "4.0.0"',
    '  version = "4.1.0"',
    "}",
  }, lock_path)

  trace = resolve("aws_instance")
  expect.equality(trace.provider_version, "5.0.0")
  expect.equality(trace.version_fallback, nil)

  trace = resolve("google_compute_instance")
  expect.equality(trace.provider_version, "9.9.9")
  expect.equality(trace.version_fallback, "lockfile-version-missing")

  trace = resolve("azurerm_resource_group")
  expect.equality(trace.provider_version, "4.0.0")
  expect.equality(trace.version_fallback, "lockfile-version-multiple")

  trace = resolve("random_id")
  expect.equality(trace.provider_version, "9.9.9")
  expect.equality(trace.version_fallback, "lockfile-provider-missing")

  vim.fn.delete(workspace_root, "rf")
end

T["resolver refuses providers outside the public registries"] = function()
  H.reset_state()
  local resolver = require("tf-docs.resolver")

  local module_dir = vim.fn.tempname()
  vim.fn.mkdir(module_dir, "p")
  vim.fn.writefile({
    'terraform { required_providers { custom = { source = "app.terraform.io/acme/custom" } } }',
  }, vim.fs.joinpath(module_dir, "versions.tf"))

  local resolved_url, trace = resolver.resolve(0, {
    context = { kind = "resource", type = "custom_thing" },
    module_dir = module_dir,
    workspace_root = module_dir,
  })

  expect.equality(resolved_url, nil)
  expect.equality(trace.provider_source, "app.terraform.io/acme/custom")
  expect.equality(trace.reason, "provider-source-unsupported")
  expect.equality(trace.url, nil)

  vim.fn.delete(module_dir, "rf")
end

T["resolver sends Terraform built-ins directly to Developer documentation"] = function()
  H.reset_state()
  local lockfile = require("tf-docs.lockfile")
  local required_providers = require("tf-docs.required_providers")
  local resolver = require("tf-docs.resolver")

  local cases = {
    {
      kind = "resource",
      type = "terraform_data",
      url = "https://developer.hashicorp.com/terraform/language/resources/terraform-data",
    },
    {
      kind = "data",
      type = "terraform_remote_state",
      url = "https://developer.hashicorp.com/terraform/language/state/remote-state-data",
    },
  }

  H.with_patches({
    {
      target = required_providers,
      key = "resolve",
      value = function()
        error("built-in resolution must not inspect required_providers")
      end,
    },
    {
      target = lockfile,
      key = "resolve",
      value = function()
        error("built-in resolution must not inspect the dependency lock file")
      end,
    },
  }, function()
    for _, case in ipairs(cases) do
      local resolved_url, trace = resolver.resolve(0, {
        context = { kind = case.kind, type = case.type, anchor_candidate = "id" },
        module_dir = "/tmp/module",
        workspace_root = "/tmp/workspace",
      })
      expect.equality(resolved_url, case.url)
      expect.equality(trace.provider, "terraform")
      expect.equality(trace.provider_source, "terraform.io/builtin/terraform")
      expect.equality(trace.provider_version, nil)
    end
  end)
end

return T
