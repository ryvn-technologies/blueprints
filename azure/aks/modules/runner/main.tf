data "azurerm_client_config" "provisioner" {}

locals {
  # Custom role names are tenant-wide, even when the assignment covers one resource group.
  cluster_fingerprint = substr(sha256("${data.azurerm_client_config.provisioner.subscription_id}/${var.cluster_name}"), 0, 16)
}

resource "azurerm_resource_group" "runner" {
  name     = "runner-${var.cluster_name}"
  location = var.location
  tags     = var.tags
}

resource "azurerm_user_assigned_identity" "runner" {
  name                = azurerm_resource_group.runner.name
  resource_group_name = azurerm_resource_group.runner.name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "runner_cluster_admin" {
  scope                = var.cluster_id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = azurerm_user_assigned_identity.runner.principal_id
  principal_type       = "ServicePrincipal"
}

# Azure creates the OS disk with the VM. Cleanup also handles a disk left behind by a failed launch.
resource "azurerm_role_definition" "runner_machines" {
  name        = "runner-machines-${local.cluster_fingerprint}"
  scope       = azurerm_resource_group.runner.id
  description = "Create and delete the short-lived VMs that install the agent from inside the network"

  permissions {
    actions = [
      "Microsoft.Compute/disks/delete",
      "Microsoft.Compute/disks/read",
      "Microsoft.Compute/virtualMachines/delete",
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/write",
      "Microsoft.Network/networkInterfaces/delete",
      "Microsoft.Network/networkInterfaces/join/action",
      "Microsoft.Network/networkInterfaces/read",
      "Microsoft.Network/networkInterfaces/write",
    ]
  }

  assignable_scopes = [azurerm_resource_group.runner.id]
}

# The provisioner's subscription role already grants subnet join and identity assignment.
# Keep its VM permissions scoped to this environment's runner resource group.
resource "azurerm_role_assignment" "provisioner_runner_machines" {
  scope              = azurerm_resource_group.runner.id
  role_definition_id = azurerm_role_definition.runner_machines.role_definition_resource_id
  principal_id       = data.azurerm_client_config.provisioner.object_id
}
