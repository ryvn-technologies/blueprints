mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
    }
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
    defaults = {
      issuer_arn = "arn:aws:iam::123456789012:role/test"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_subnets" {
    defaults = {
      ids = []
    }
  }

  mock_data "aws_subnet" {
    defaults = {
      vpc_id                     = "vpc-0123456789abcdef0"
      owner_id                   = "123456789012"
      available_ip_address_count = 4000
      tags                       = {}
    }
  }

  mock_data "aws_vpc" {
    defaults = {
      cidr_block = "10.0.0.0/16"
      cidr_block_associations = [{
        association_id = "vpc-cidr-assoc-0123456789abcdef0"
        cidr_block     = "10.0.0.0/16"
        state          = "associated"
      }]
    }
  }

  mock_data "aws_route_table" {
    defaults = {
      routes = [{ cidr_block = "0.0.0.0/0" }]
    }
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
  internal_root_domain = "internal.example.invalid"
  public_root_domain   = "example.invalid"
}

run "split_layout_5_azs" {
  command = plan

  variables {
    subnet_layout = "split"
  }

  override_resource {
    target          = module.vpc[0].aws_subnet.private
    override_during = plan
    values          = { id = "subnet-private" }
  }

  assert {
    condition     = jsonencode(output.vpc.azs) == jsonencode(["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"])
    error_message = "Expected all 5 AZs, got ${jsonencode(output.vpc.azs)}"
  }

  assert {
    condition     = jsonencode(output.vpc.private_subnet_cidr_blocks) == jsonencode(["10.0.0.0/21", "10.0.8.0/21", "10.0.16.0/21", "10.0.24.0/21", "10.0.32.0/21"])
    error_message = "Unexpected split private CIDRs: ${jsonencode(output.vpc.private_subnet_cidr_blocks)}"
  }

  assert {
    condition     = jsonencode(output.vpc.public_subnet_cidr_blocks) == jsonencode(["10.0.128.0/21", "10.0.136.0/21", "10.0.144.0/21", "10.0.152.0/21", "10.0.160.0/21"])
    error_message = "Unexpected split public CIDRs: ${jsonencode(output.vpc.public_subnet_cidr_blocks)}"
  }

  assert {
    condition     = length(module.vpc[0].intra_subnets) == 0
    error_message = "Split layout must create no intra subnets."
  }

  assert {
    condition     = length(local.control_plane_subnet_ids) == 5 && local.control_plane_subnet_ids == local.private_subnet_ids
    error_message = "Split layout must place control plane ENIs on the private subnets."
  }
}

run "split_layout_4_azs" {
  command = plan

  variables {
    region        = "us-west-2"
    subnet_layout = "split"
  }

  override_data {
    target = data.aws_availability_zones.available
    values = {
      names = ["us-west-2a", "us-west-2b", "us-west-2c", "us-west-2d"]
    }
  }

  override_resource {
    target          = module.vpc[0].aws_subnet.private
    override_during = plan
    values          = { id = "subnet-private" }
  }

  assert {
    condition     = jsonencode(output.vpc.azs) == jsonencode(["us-west-2a", "us-west-2b", "us-west-2c", "us-west-2d"])
    error_message = "Expected all 4 AZs, got ${jsonencode(output.vpc.azs)}"
  }

  assert {
    condition     = jsonencode(output.vpc.private_subnet_cidr_blocks) == jsonencode(["10.0.0.0/21", "10.0.8.0/21", "10.0.16.0/21", "10.0.24.0/21"])
    error_message = "Unexpected split private CIDRs: ${jsonencode(output.vpc.private_subnet_cidr_blocks)}"
  }

  assert {
    condition     = jsonencode(output.vpc.public_subnet_cidr_blocks) == jsonencode(["10.0.128.0/21", "10.0.136.0/21", "10.0.144.0/21", "10.0.152.0/21"])
    error_message = "Unexpected split public CIDRs: ${jsonencode(output.vpc.public_subnet_cidr_blocks)}"
  }

  assert {
    condition     = length(module.vpc[0].intra_subnets) == 0
    error_message = "Split layout must create no intra subnets."
  }

  assert {
    condition     = length(local.control_plane_subnet_ids) == 4 && local.control_plane_subnet_ids == local.private_subnet_ids
    error_message = "Split layout must place control plane ENIs on the private subnets."
  }
}

run "standard_layout_unchanged_with_5_azs" {
  command = plan

  override_resource {
    target          = module.vpc[0].aws_subnet.intra
    override_during = plan
    values          = { id = "subnet-intra" }
  }

  override_resource {
    target          = module.vpc[0].aws_subnet.private
    override_during = plan
    values          = { id = "subnet-private" }
  }

  assert {
    condition     = jsonencode(output.vpc.azs) == jsonencode(["us-east-1a", "us-east-1b", "us-east-1c"])
    error_message = "Standard layout must stay on the first 3 AZs: ${jsonencode(output.vpc.azs)}"
  }

  assert {
    condition     = jsonencode(output.vpc.private_subnet_cidr_blocks) == jsonencode(["10.0.0.0/20", "10.0.16.0/20", "10.0.32.0/20"])
    error_message = "Unexpected standard private CIDRs: ${jsonencode(output.vpc.private_subnet_cidr_blocks)}"
  }

  assert {
    condition     = jsonencode(output.vpc.public_subnet_cidr_blocks) == jsonencode(["10.0.48.0/24", "10.0.49.0/24", "10.0.50.0/24"])
    error_message = "Unexpected standard public CIDRs: ${jsonencode(output.vpc.public_subnet_cidr_blocks)}"
  }

  assert {
    condition     = length(module.vpc[0].intra_subnets) == 3 && jsonencode(local.control_plane_subnet_ids) == jsonencode(module.vpc[0].intra_subnets)
    error_message = "Standard layout must place control plane ENIs on the 3 intra subnets."
  }

  assert {
    condition     = length(terraform_data.split_layout_validation) == 0
    error_message = "Standard layout must not create split_layout_validation."
  }
}

run "rejects_unknown_subnet_layout" {
  command = plan

  variables {
    subnet_layout = "custom"
  }

  expect_failures = [var.subnet_layout]
}

run "split_rejects_existing_vpc_id" {
  command = plan

  variables {
    subnet_layout   = "split"
    existing_vpc_id = "vpc-0123456789abcdef0"
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "split_rejects_workload_subnets_per_az_above_one" {
  command = plan

  variables {
    subnet_layout           = "split"
    workload_subnets_per_az = 2
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "split_rejects_enable_transit_gateway_subnets" {
  command = plan

  variables {
    subnet_layout                  = "split"
    enable_transit_gateway_subnets = true
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "split_rejects_custom_transit_gateway_subnets" {
  command = plan

  variables {
    subnet_layout           = "split"
    transit_gateway_subnets = ["10.0.255.0/28"]
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "split_rejects_egress_firewall" {
  command = plan

  variables {
    subnet_layout        = "split"
    cni                  = "cilium"
    ryvn_init_image      = "ryvn/init:test"
    cilium_chart_version = "1.20.2"
    cilium_values        = {}
    egress_firewall = {
      enabled  = true
      policies = { cluster = {} }
    }
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "split_rejects_additional_subnet_groups" {
  command = plan

  variables {
    subnet_layout            = "split"
    additional_subnet_groups = [{ name = "external", ipv4_prefix_length = 24, availability_zones = ["us-east-1a"] }]
  }

  expect_failures = [terraform_data.split_layout_validation]
}

run "guard_fails_on_split_vpc_with_default_layout" {
  command = plan

  override_data {
    target = data.aws_subnets.cluster_existing[0]
    values = {
      ids = ["subnet-0a1", "subnet-0b1"]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-0a1"]
    values = {
      id         = "subnet-0a1"
      cidr_block = "10.0.0.0/21"
      tags       = { Cluster = "ryvn-eks-test" }
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-0b1"]
    values = {
      id         = "subnet-0b1"
      cidr_block = "10.0.128.0/21"
      tags       = { Cluster = "ryvn-eks-test" }
    }
  }

  expect_failures = [data.aws_subnet.cluster_existing]
}

run "guard_fails_on_standard_vpc_with_split_layout" {
  command = plan

  variables {
    subnet_layout = "split"
  }

  override_data {
    target = data.aws_subnets.cluster_existing[0]
    values = {
      ids = ["subnet-0a1"]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-0a1"]
    values = {
      id         = "subnet-0a1"
      cidr_block = "10.0.0.0/20"
      tags       = { Cluster = "ryvn-eks-test" }
    }
  }

  expect_failures = [data.aws_subnet.cluster_existing]
}

run "guard_passes_on_split_vpc_with_split_layout" {
  command = plan

  variables {
    subnet_layout = "split"
  }

  override_data {
    target = data.aws_subnets.cluster_existing[0]
    values = {
      ids = [
        "subnet-priv-0", "subnet-priv-1", "subnet-priv-2", "subnet-priv-3", "subnet-priv-4",
        "subnet-pub-0", "subnet-pub-1", "subnet-pub-2", "subnet-pub-3", "subnet-pub-4",
      ]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-0"]
    values = { id = "subnet-priv-0", cidr_block = "10.0.0.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-1"]
    values = { id = "subnet-priv-1", cidr_block = "10.0.8.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-2"]
    values = { id = "subnet-priv-2", cidr_block = "10.0.16.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-3"]
    values = { id = "subnet-priv-3", cidr_block = "10.0.24.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-4"]
    values = { id = "subnet-priv-4", cidr_block = "10.0.32.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-0"]
    values = { id = "subnet-pub-0", cidr_block = "10.0.128.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-1"]
    values = { id = "subnet-pub-1", cidr_block = "10.0.136.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-2"]
    values = { id = "subnet-pub-2", cidr_block = "10.0.144.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-3"]
    values = { id = "subnet-pub-3", cidr_block = "10.0.152.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-4"]
    values = { id = "subnet-pub-4", cidr_block = "10.0.160.0/21", tags = { Cluster = "ryvn-eks-test" } }
  }
}

run "guard_passes_on_standard_vpc_with_legitimate_added_subnets" {
  command = plan

  variables {
    workload_subnets_per_az        = 2
    enable_transit_gateway_subnets = true
    additional_subnet_groups       = [{ name = "external", ipv4_prefix_length = 24, availability_zones = ["us-east-1a"] }]
  }

  override_data {
    target = data.aws_subnets.cluster_existing[0]
    values = {
      ids = [
        "subnet-priv-0", "subnet-pub-0", "subnet-intra-0",
        "subnet-extra-0", "subnet-tgw-0", "subnet-group-0",
        "subnet-nat-0", "subnet-fw-0",
      ]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-priv-0"]
    values = { id = "subnet-priv-0", cidr_block = "10.0.0.0/20", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-pub-0"]
    values = { id = "subnet-pub-0", cidr_block = "10.0.48.0/24", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-intra-0"]
    values = { id = "subnet-intra-0", cidr_block = "10.0.52.0/24", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-extra-0"]
    values = { id = "subnet-extra-0", cidr_block = "10.0.64.0/20", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-tgw-0"]
    values = { id = "subnet-tgw-0", cidr_block = "10.0.255.0/28", tags = { Cluster = "ryvn-eks-test", Type = "TransitGateway" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-group-0"]
    values = { id = "subnet-group-0", cidr_block = "10.0.208.0/24", tags = { Cluster = "ryvn-eks-test", "ryvn.ai/workload-subnet-group" = "external" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-nat-0"]
    values = { id = "subnet-nat-0", cidr_block = "10.0.56.0/24", tags = { Cluster = "ryvn-eks-test" } }
  }
  override_data {
    target = data.aws_subnet.cluster_existing["subnet-fw-0"]
    values = { id = "subnet-fw-0", cidr_block = "10.0.60.0/28", tags = { Cluster = "ryvn-eks-test" } }
  }
}

run "guard_fails_on_split_slash17_public_subnet_with_standard_layout" {
  command = plan

  variables {
    vpc_cidr                = "10.0.0.0/17"
    workload_subnets_per_az = 4
  }

  override_data {
    target = data.aws_availability_zones.available
    values = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }

  override_data {
    target = data.aws_subnets.cluster_existing[0]
    values = {
      ids = ["subnet-split-pub-0"]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_existing["subnet-split-pub-0"]
    values = {
      id         = "subnet-split-pub-0"
      cidr_block = "10.0.64.0/21"
      tags = {
        Cluster                  = "ryvn-eks-test"
        "kubernetes.io/role/elb" = "1"
      }
    }
  }

  expect_failures = [data.aws_subnet.cluster_existing]
}
