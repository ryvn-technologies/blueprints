mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_partition" {
    defaults = {
      partition          = "aws"
      dns_suffix         = "amazonaws.com"
      reverse_dns_prefix = "com.amazonaws"
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:role/test"
    }
  }
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::123456789012:role/test" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_subnets" {
    defaults = { ids = [] }
  }
}

mock_provider "random" {}
mock_provider "tls" {}
mock_provider "time" {}
mock_provider "null" {}
mock_provider "cloudinit" {}

variables {
  environment_name     = "test"
  account_id           = "123456789012"
  internal_root_domain = "internal.example.com"
  public_root_domain   = "example.com"
  ryvn_init_image      = "ryvn/init:test"
  cilium_chart_version = "1.20.2"
  cilium_values        = {}
}

run "no_cluster_plans_the_configured_version" {
  command = plan
  variables {
    cluster_version = "1.36"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = [] }
  }

  assert {
    condition     = local.planned_cluster_version == "1.36"
    error_message = "Without an existing cluster the configured version must be planned."
  }
}

run "equal_version_is_unchanged" {
  command = plan
  variables {
    cluster_version = "1.34"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.34" }
  }

  assert {
    condition     = local.planned_cluster_version == "1.34"
    error_message = "A configured version equal to the live version must be planned unchanged."
  }
}

run "next_minor_version_is_planned_as_is" {
  command = plan
  variables {
    cluster_version = "1.35"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.34" }
  }

  assert {
    condition     = local.planned_cluster_version == "1.35"
    error_message = "The next minor version must be planned as configured."
  }
}

run "skipping_a_minor_version_fails" {
  command = plan
  variables {
    cluster_version = "1.36"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.34" }
  }

  expect_failures = [data.aws_eks_cluster.current[0]]
}

run "lower_version_keeps_the_live_version" {
  command = plan
  variables {
    cluster_version = "1.34"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.35" }
  }

  assert {
    condition     = local.planned_cluster_version == "1.35"
    error_message = "A version below the live one must keep the live version."
  }

  expect_failures = [check.cluster_version_below_live]
}

run "major_version_change_fails" {
  command = plan
  variables {
    cluster_version = "2.34"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.34" }
  }

  expect_failures = [data.aws_eks_cluster.current[0]]
}

run "targeted_plan_skipping_a_minor_version_fails" {
  command = plan
  plan_options {
    target = [module.eks.aws_eks_cluster.this]
  }
  variables {
    cluster_version = "1.36"
  }

  override_data {
    target          = data.aws_security_groups.eks_cluster
    override_during = plan
    values          = { ids = ["sg-00000000000000001"] }
  }

  override_data {
    target          = data.aws_eks_cluster.current[0]
    override_during = plan
    values          = { version = "1.34" }
  }

  expect_failures = [data.aws_eks_cluster.current[0]]
}
