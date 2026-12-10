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

run "web_acl_always_redacts_credentials" {
  command = plan

  variables {
    waf = {
      managed_rules = true
    }
  }

  assert {
    condition     = local.waf_data_protection_config.data_protection[0].field.field_keys == tolist(["authorization", "cookie"])
    error_message = "Every WebACL the module creates must redact the authorization and cookie headers."
  }
}

run "web_acl_merges_redacted_headers" {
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
            field_keys = ["Authorization", "x-api-key"]
          }
        }]
      }
    }
  }

  assert {
    condition     = length(local.waf_data_protection_config.data_protection) == 1
    error_message = "Listed headers must join the always-redacted headers in one data protection entry."
  }

  assert {
    condition     = local.waf_data_protection_config.data_protection[0].field.field_keys == tolist(["authorization", "cookie", "x-api-key"])
    error_message = "Listing authorization again must not duplicate it, and extra headers must be added."
  }
}

run "web_acl_keeps_exceptions_off_credentials" {
  command = plan

  variables {
    waf = {
      managed_rules = true
    }
    waf_advanced = {
      data_protection_config = {
        data_protection = [{
          action                     = "SUBSTITUTION"
          exclude_rate_based_details = true
          field = {
            field_type = "SINGLE_HEADER"
            field_keys = ["x-debug"]
          }
        }]
      }
    }
  }

  assert {
    condition     = local.waf_data_protection_config.data_protection[0].exclude_rate_based_details == null
    error_message = "An exception on another header must not apply to the authorization and cookie headers."
  }

  assert {
    condition     = local.waf_data_protection_config.data_protection[1].field.field_keys == tolist(["x-debug"])
    error_message = "A header entry with an exception must stay a separate entry."
  }
}

run "data_protection_rejects_weaker_credential_entry" {
  command = plan

  variables {
    waf = {
      managed_rules = true
    }
    waf_advanced = {
      data_protection_config = {
        data_protection = [{
          action = "HASH"
          field = {
            field_type = "SINGLE_HEADER"
            field_keys = ["Authorization"]
          }
        }]
      }
    }
  }

  expect_failures = [var.waf_advanced]
}
