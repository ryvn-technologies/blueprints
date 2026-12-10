# A cluster operation that fails part-way leaves no Terraform diff, so the module
# warns while AKS reports the cluster as Failed.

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

# AKS reports the cluster as Failed.
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { provisioningState = "Failed" } } }
  }
}
mock_provider "local" {}
mock_provider "null" {}
mock_provider "time" {}
mock_provider "tls" {}

variables {
  environment_name     = "cluster-state"
  location             = "eastus"
  public_root_domain   = "test.example.com"
  internal_root_domain = "test.internal"
  zones                = ["1"]
}

# The plan warns and does not fail.
run "plan_warns_while_the_cluster_reports_failed" {
  command = plan

  expect_failures = [check.cluster_state]
}
