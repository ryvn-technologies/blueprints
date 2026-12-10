mock_provider "aws" {}

mock_provider "aws" {
  alias = "us_east_1"
}

mock_provider "random" {}

variables {
  managed_public_dns_root  = "edge.example.invalid"
  managed_private_dns_root = "internal.edge.example.invalid"
  origin_type              = "vpc"
  vpc_origin = {
    existing_vpc_origin_id = "vpc-origin-test"
  }
  origin_request_policy_id = "origin-request-policy-test"
  wait_for_deployment      = false
}

run "data_protection_alone_creates_no_web_acl" {
  command = plan

  variables {
    waf_advanced = {
      data_protection_config = {
        data_protection = [{
          action = "SUBSTITUTION"
          field = {
            field_type = "SINGLE_HEADER"
            field_keys = ["authorization"]
          }
        }]
      }
    }
  }

  assert {
    condition     = length(module.waf) == 0
    error_message = "Data protection must not create a web ACL on its own."
  }
}

run "data_protection_rejects_padded_field_key" {
  command = plan

  variables {
    waf = {
      managed_rules = true
    }
    waf_advanced = {
      data_protection_config = {
        data_protection = [{
          action = "SUBSTITUTION"
          field = {
            field_type = "SINGLE_HEADER"
            field_keys = [" authorization"]
          }
        }]
      }
    }
  }

  expect_failures = [var.waf_advanced]
}

run "data_protection_rejects_external_web_acl" {
  command = plan

  variables {
    web_acl_arn = "arn:aws:wafv2:us-east-1:000000000000:global/webacl/example/00000000-0000-0000-0000-000000000000"
    waf_advanced = {
      data_protection_config = {
        data_protection = [{
          action = "SUBSTITUTION"
          field = {
            field_type = "SINGLE_HEADER"
            field_keys = ["authorization"]
          }
        }]
      }
    }
  }

  expect_failures = [var.web_acl_arn]
}

run "web_acl_protects_listed_headers" {
  command = plan

  module {
    source = "./modules/wafv2"
  }

  variables {
    name           = "edge-test-waf"
    scope          = "CLOUDFRONT"
    default_action = "allow"
    resource_arn   = []
    visibility_config = {
      cloudwatch_metrics_enabled = true
      metric_name                = "edge-test-waf"
      sampled_requests_enabled   = true
    }
    data_protection_config = {
      data_protection = [{
        action = "SUBSTITUTION"
        field = {
          field_type = "SINGLE_HEADER"
          field_keys = ["authorization", "cookie", "x-api-key"]
        }
      }]
    }
  }

  assert {
    condition     = toset(aws_wafv2_web_acl.this.data_protection_config[0].data_protection[0].field[0].field_keys) == toset(["authorization", "cookie", "x-api-key"])
    error_message = "The web ACL must protect every listed header."
  }
}

run "web_acl_omits_empty_data_protection" {
  command = plan

  module {
    source = "./modules/wafv2"
  }

  variables {
    name           = "edge-test-waf"
    scope          = "CLOUDFRONT"
    default_action = "allow"
    resource_arn   = []
    visibility_config = {
      cloudwatch_metrics_enabled = true
      metric_name                = "edge-test-waf"
      sampled_requests_enabled   = true
    }
    data_protection_config = {
      data_protection = []
    }
  }

  assert {
    condition     = length(aws_wafv2_web_acl.this.data_protection_config) == 0
    error_message = "An empty data protection list must send no block, because AWS rejects the block without entries."
  }
}
