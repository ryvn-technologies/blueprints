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
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003" }
  }
  mock_data "azurerm_virtual_network" {
    defaults = {
      id                  = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/existing"
      name                = "existing"
      resource_group_name = "network"
      location            = "eastus2"
      address_space       = ["10.0.0.0/16"]
      guid                = "00000000-0000-0000-0000-000000000005"
    }
  }

  # azurerm validates ID/scope shapes client-side, so computed IDs consumed by
  # other resources need real shapes.
  mock_resource "azurerm_resource_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg" }
  }
  mock_resource "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet" }
  }
  mock_resource "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/subnet" }
  }
  mock_resource "azurerm_public_ip" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/publicIPAddresses/pip" }
  }
  mock_resource "azurerm_route_table" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/routeTables/rt" }
  }
  mock_resource "azurerm_dns_zone" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/dnszones/zone" }
  }
  mock_resource "azurerm_private_dns_zone" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/zone" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uai" }
  }
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/law" }
  }
  mock_resource "azurerm_role_assignment" {
    defaults = { condition_version = "" }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      oidc_issuer_url        = "https://oidc.example.invalid/00000000-0000-0000-0000-000000000006/"
      node_resource_group    = "MC_rg_aks_eastus"
      node_resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/MC_rg_aks_eastus"
      id                     = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.ContainerService/managedClusters/aks"
      kube_config = [{
        host                   = "https://aks.example.invalid:443"
        username               = ""
        password               = ""
        client_certificate     = ""
        client_key             = ""
        cluster_ca_certificate = ""
      }]
    }
  }
  mock_resource "azurerm_kubernetes_cluster_node_pool" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg/providers/Microsoft.ContainerService/managedClusters/aks/agentPools/pool" }
  }
}
mock_provider "azapi" {}
mock_provider "local" {}
mock_provider "null" {}
mock_provider "time" {}
mock_provider "tls" {}

override_resource {
  target          = azurerm_subnet.existing_vnet_node_pool[0]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/existing/subnets/private-1" }
}

variables {
  environment_name     = "test-env"
  location             = "eastus2"
  public_root_domain   = "test.example.invalid"
  internal_root_domain = "test.internal"
  zones                = ["1", "2"]
}

run "runner_and_provisioner_have_separate_scoped_grants" {
  command = apply

  module {
    source = "./modules/runner"
  }

  variables {
    cluster_name = "test-env-aks"
    cluster_id   = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/ryvn-rg-test-env/providers/Microsoft.ContainerService/managedClusters/test-env-aks"
  }

  override_resource {
    target = azurerm_resource_group.runner
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/runner-test-env-aks" }
  }

  assert {
    condition = (
      azurerm_role_assignment.provisioner_runner_machines.principal_id == "00000000-0000-0000-0000-000000000002" &&
      azurerm_role_assignment.provisioner_runner_machines.role_definition_id == azurerm_role_definition.runner_machines.role_definition_resource_id &&
      azurerm_role_assignment.provisioner_runner_machines.scope == azurerm_resource_group.runner.id &&
      azurerm_role_definition.runner_machines.assignable_scopes == tolist([azurerm_resource_group.runner.id])
    )
    error_message = "The provisioner must receive the VM role only on the runner resource group."
  }

  assert {
    condition = (
      azurerm_role_assignment.runner_cluster_admin.principal_id == azurerm_user_assigned_identity.runner.principal_id &&
      azurerm_role_assignment.runner_cluster_admin.scope == var.cluster_id &&
      azurerm_role_assignment.runner_cluster_admin.role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin"
    )
    error_message = "The runner identity must receive Kubernetes administrator access on its own cluster."
  }
}

run "runner_uses_the_existing_network" {
  command = plan

  variables {
    existing_vnet_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/existing"
  }

  assert {
    condition     = output.runner.subnet_id == azurerm_subnet.existing_vnet_node_pool[0].id
    error_message = "In an existing network, the runner should use the system node pool's subnet there."
  }

  assert {
    condition     = azurerm_subnet.api_server[0].virtual_network_name == "existing" && azurerm_subnet.api_server[0].address_prefixes == tolist(["10.0.134.0/28"])
    error_message = "In an existing network, the API server subnet should be in that network's reserved range."
  }
}

run "encrypted_existing_vnet_keeps_the_public_api_server" {
  command = plan

  variables {
    existing_vnet_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/existing"
  }

  override_data {
    target = data.azapi_resource.existing_vnet[0]
    values = {
      output = { properties = { encryption = { enabled = true, enforcement = "AllowUnencrypted" } } }
    }
  }

  assert {
    condition     = length(azurerm_subnet.api_server) == 0 && output.cluster.api_server_private_ip == null
    error_message = "An encrypted existing VNet should get no API server subnet, and the runner the cluster's FQDN."
  }
}

# The conversion reimages every node, so an existing cluster converts only on request.
run "existing_cluster_keeps_the_public_api_server" {
  command = plan

  override_data {
    target = data.azapi_resource.cluster
    values = {
      exists = true
      output = { properties = { provisioningState = "Succeeded" } }
    }
  }

  assert {
    condition     = length(azurerm_subnet.api_server) == 0
    error_message = "A cluster without API Server VNet Integration should not get it unless the conversion is requested."
  }
}

run "existing_cluster_converts_on_request" {
  command = plan

  variables {
    convert_to_api_server_vnet_integration = true
  }

  override_data {
    target = data.azapi_resource.cluster
    values = {
      exists = true
      output = { properties = { provisioningState = "Succeeded" } }
    }
  }

  assert {
    condition     = length(azurerm_subnet.api_server) == 1
    error_message = "A requested conversion should create the API server subnet."
  }
}

# Removing the API server subnet replaces the cluster.
run "cluster_with_vnet_integration_keeps_it_when_its_vnet_is_encrypted_later" {
  command = plan

  variables {
    existing_vnet_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/existing"
  }

  override_data {
    target = data.azapi_resource.existing_vnet[0]
    values = {
      output = { properties = { encryption = { enabled = true, enforcement = "AllowUnencrypted" } } }
    }
  }

  override_data {
    target = data.azapi_resource.cluster
    values = {
      exists = true
      output = { properties = { provisioningState = "Succeeded", apiServerAccessProfile = { enableVnetIntegration = true } } }
    }
  }

  assert {
    condition     = length(azurerm_subnet.api_server) == 1
    error_message = "A cluster with API Server VNet Integration should keep its API server subnet."
  }
}

run "conversion_fails_where_aks_does_not_support_it" {
  command = plan

  variables {
    convert_to_api_server_vnet_integration = true
    vnet_cidr                              = "10.0.0.0/22"
  }

  override_data {
    target = data.azapi_resource.cluster
    values = {
      exists = true
      output = { properties = { provisioningState = "Succeeded" } }
    }
  }

  expect_failures = [var.convert_to_api_server_vnet_integration]
}

# The module reads the API server subnet only after a cluster change, so this
# applies against mocks.
run "cluster_output_has_the_address_aks_gave_the_api_server" {
  command = apply

  override_data {
    target = data.azapi_resource_action.api_server_subnet[0]
    values = {
      output = {
        properties = {
          ipConfigurations = [
            {
              id         = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/other/providers/Microsoft.Network/privateEndpoints/pe/ipConfigurations/pe"
              properties = { privateIPAddress = "10.0.134.5" }
            },
            {
              id         = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/MC_ryvn-rg-test-env_test-env-aks_eastus2/providers/Microsoft.Network/loadBalancers/kube-apiserver/frontendIPConfigurations/kube-apiserver-frontend"
              properties = { privateIPAddress = "10.0.134.9" }
            },
          ]
        }
      }
    }
  }

  assert {
    condition     = output.cluster.api_server_private_ip == "10.0.134.9"
    error_message = "The cluster output should have the address AKS gave the API server's internal load balancer, not a computed one."
  }
}
