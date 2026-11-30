mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      client_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      subscription_id = "00000000-0000-0000-0000-000000000003"
      tenant_id       = "00000000-0000-0000-0000-000000000004"
    }
  }

  mock_data "azurerm_subscription" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000003"
      subscription_id = "00000000-0000-0000-0000-000000000003"
      tenant_id       = "00000000-0000-0000-0000-000000000004"
    }
  }
}

mock_provider "azapi" {}
mock_provider "local" {}
mock_provider "null" {}
mock_provider "time" {}
mock_provider "tls" {}

variables {
  environment_name     = "redis-link-test"
  location             = "eastus"
  public_root_domain   = "test.example.com"
  internal_root_domain = "test.internal"
  zones                = ["1"]
}

run "default_name_uses_vnet_name" {
  command = plan

  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.redis.name == "vnet-redis-link-test-redis-dns-link"
    error_message = "Redis DNS link name must default to <vnet name>-redis-dns-link."
  }
}

run "configured_name_is_used" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "example-redis-link_1"
  }

  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.redis.name == "example-redis-link_1"
    error_message = "Redis DNS link must use redis_private_dns_zone_link_name when set."
  }
}

run "single_character_name_is_accepted" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "a"
  }

  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.redis.name == "a"
    error_message = "A one-character alphanumeric name must be accepted."
  }
}

run "eighty_character_name_is_accepted" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "a${join("", [for _ in range(79) : "b"])}"
  }

  assert {
    condition     = length(azurerm_private_dns_zone_virtual_network_link.redis.name) == 80
    error_message = "An 80-character name must be accepted."
  }
}

run "name_ending_in_hyphen_is_rejected" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "example-link-"
  }

  expect_failures = [var.redis_private_dns_zone_link_name]
}

run "name_starting_with_period_is_rejected" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = ".example-link"
  }

  expect_failures = [var.redis_private_dns_zone_link_name]
}

run "name_with_invalid_character_is_rejected" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "example/link"
  }

  expect_failures = [var.redis_private_dns_zone_link_name]
}

run "empty_name_is_rejected" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = ""
  }

  expect_failures = [var.redis_private_dns_zone_link_name]
}

run "name_longer_than_eighty_characters_is_rejected" {
  command = plan

  variables {
    redis_private_dns_zone_link_name = "a${join("", [for _ in range(80) : "b"])}"
  }

  expect_failures = [var.redis_private_dns_zone_link_name]
}
