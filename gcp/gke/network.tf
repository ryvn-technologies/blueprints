# The network the cluster runs in: the one vpc.tf creates, or the caller's subnet when existing_network
# is set. The other files read it through the locals at the end of this file.

locals {
  uses_existing_network = var.existing_network != null

  existing_subnet_path = local.uses_existing_network ? regex(
    "^projects/(?P<project>[^/]+)/regions/(?P<region>[^/]+)/subnetworks/(?P<name>[^/]+)$",
    var.existing_network.subnetwork,
  ) : null
}

data "google_compute_subnetwork" "existing" {
  count   = local.uses_existing_network ? 1 : 0
  project = local.existing_subnet_path.project
  region  = local.existing_subnet_path.region
  name    = local.existing_subnet_path.name

  lifecycle {
    precondition {
      condition     = local.existing_subnet_path.region == var.region
      error_message = "existing_network.subnetwork must be in region ${var.region}."
    }
    precondition {
      condition     = !local.egress_firewall_enabled
      error_message = "egress_firewall.enabled is not supported with existing_network."
    }
    precondition {
      condition     = length(var.additional_subnet_groups) == 0 && length(var.egress_attachments) == 0
      error_message = "additional_subnet_groups and egress_attachments are not supported with existing_network."
    }

    # Pointing at the network this module created would plan its deletion.
    postcondition {
      condition     = !(local.existing_subnet_path.project == var.project_id && basename(self.network) == local.created_network_name)
      error_message = "existing_network.subnetwork is in ${local.created_network_name}, the network this module created. Use a subnet in another network."
    }
    postcondition {
      condition     = contains(self.secondary_ip_range[*].range_name, var.existing_network.pods_range_name)
      error_message = "existing_network.pods_range_name ${var.existing_network.pods_range_name} is not a secondary range of ${var.existing_network.subnetwork}. Secondary ranges on the subnet: ${join(", ", self.secondary_ip_range[*].range_name)}."
    }
    postcondition {
      condition     = var.existing_network.services_range_name == null ? true : contains(self.secondary_ip_range[*].range_name, var.existing_network.services_range_name)
      error_message = "existing_network.services_range_name is not a secondary range of ${var.existing_network.subnetwork}. Secondary ranges on the subnet: ${join(", ", self.secondary_ip_range[*].range_name)}."
    }
    # GKE turns on Private Google Access itself, except on a Shared VPC subnet.
    postcondition {
      condition     = local.existing_subnet_path.project == var.project_id || self.private_ip_google_access
      error_message = "Private Google Access is off on ${var.existing_network.subnetwork}. Turn it on."
    }
  }
}

locals {
  existing_subnet = one(data.google_compute_subnetwork.existing[*])
  existing_secondary_ranges = local.uses_existing_network ? {
    for range in local.existing_subnet.secondary_ip_range : range.range_name => range.ip_cidr_range
  } : {}

  network_project_id = local.uses_existing_network ? local.existing_subnet_path.project : var.project_id
  network_self_link  = local.uses_existing_network ? local.existing_subnet.network : module.gcp-network[0].network_self_link
  network_name       = local.uses_existing_network ? basename(local.existing_subnet.network) : module.gcp-network[0].network_name
  network_id         = local.uses_existing_network ? "projects/${local.network_project_id}/global/networks/${local.network_name}" : module.gcp-network[0].network_id

  subnet_name      = local.uses_existing_network ? local.existing_subnet.name : module.gcp-network[0].subnets_names[0]
  subnet_id        = local.uses_existing_network ? local.existing_subnet.id : module.gcp-network[0].subnets_ids[0]
  subnet_self_link = local.uses_existing_network ? local.existing_subnet.self_link : module.gcp-network[0].subnets_self_links[0]
  subnet_ip_cidr   = local.uses_existing_network ? local.existing_subnet.ip_cidr_range : module.gcp-network[0].subnets_ips[0]

  pods_range_name = local.uses_existing_network ? var.existing_network.pods_range_name : local.created_pods_range_name
  svc_range_name  = local.uses_existing_network ? var.existing_network.services_range_name : local.created_svc_range_name
  pods_cidr       = local.uses_existing_network ? lookup(local.existing_secondary_ranges, var.existing_network.pods_range_name, null) : var.pod_cidr
  svc_cidr        = local.uses_existing_network ? try(local.existing_secondary_ranges[var.existing_network.services_range_name], null) : var.service_cidr

  # Tags that the network's own routes and firewall rules select nodes by.
  node_network_tags = local.uses_existing_network ? var.existing_network.network_tags : []
}
