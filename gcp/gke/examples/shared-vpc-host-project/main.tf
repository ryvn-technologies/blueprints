# Prepares a Shared VPC host project for GKE clusters that run in service projects.
# One configuration covers the host project and every cluster on it.
# Apply it as a Shared VPC Admin with the Owner role on the host project.

terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0"
    }
  }
}

variable "host_project_id" {
  description = "Project that owns the Shared VPC network."
  type        = string
}

variable "clusters" {
  description = "Clusters that use the host project's subnets, keyed by a name of your choice. service_project_id is the project that the cluster runs in. provisioning_service_account is the email of the service account that creates the cluster."
  type = map(object({
    service_project_id           = string
    region                       = string
    subnet_name                  = string
    provisioning_service_account = string
  }))
}

locals {
  service_project_ids           = toset([for cluster in var.clusters : cluster.service_project_id])
  provisioning_service_accounts = toset([for cluster in var.clusters : cluster.provisioning_service_account])
}

# Google names a service project's service agents after its project number.
data "google_project" "service" {
  for_each   = local.service_project_ids
  project_id = each.value
}

locals {
  gke_service_agents = {
    for project_id, project in data.google_project.service :
    project_id => "serviceAccount:service-${project.number}@container-engine-robot.iam.gserviceaccount.com"
  }
  google_apis_service_agents = {
    for project_id, project in data.google_project.service :
    project_id => "serviceAccount:${project.number}@cloudservices.gserviceaccount.com"
  }

  # One grant for each subnet and member. Clusters that share a subnet and a member share the grant.
  subnet_grants = merge([
    for cluster in var.clusters : {
      "${cluster.region}/${cluster.subnet_name}/gke-service-agent/${cluster.service_project_id}" = {
        region = cluster.region
        subnet = cluster.subnet_name
        member = local.gke_service_agents[cluster.service_project_id]
      }
      "${cluster.region}/${cluster.subnet_name}/google-apis-service-agent/${cluster.service_project_id}" = {
        region = cluster.region
        subnet = cluster.subnet_name
        member = local.google_apis_service_agents[cluster.service_project_id]
      }
      "${cluster.region}/${cluster.subnet_name}/${cluster.provisioning_service_account}" = {
        region = cluster.region
        subnet = cluster.subnet_name
        member = "serviceAccount:${cluster.provisioning_service_account}"
      }
    }
  ]...)
}

# Once for the host project

# Without the Kubernetes Engine API in the host project, cluster creation fails.
resource "google_project_service" "kubernetes_engine" {
  project            = var.host_project_id
  service            = "container.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_iam_custom_role" "private_dns_zone_bind" {
  project     = var.host_project_id
  role_id     = "privateDnsZoneBind"
  title       = "Private DNS zone bind"
  permissions = ["dns.networks.bindPrivateDNSZone"]
}

resource "google_project_iam_custom_role" "load_balancer_firewall" {
  project = var.host_project_id
  role_id = "gkeLoadBalancerFirewall"
  title   = "GKE load balancer firewall"
  permissions = [
    "compute.firewalls.create",
    "compute.firewalls.delete",
    "compute.firewalls.get",
    "compute.firewalls.list",
    "compute.firewalls.update",
    "compute.networks.updatePolicy",
  ]
}

# For each service project

# A cluster can use a host project's subnets only from an attached project.
resource "google_compute_shared_vpc_service_project" "cluster" {
  for_each        = local.service_project_ids
  host_project    = var.host_project_id
  service_project = each.value
}

# GKE manages the cluster's network resources in the host project.
resource "google_project_iam_member" "host_service_agent_user" {
  for_each = local.gke_service_agents
  project  = var.host_project_id
  role     = "roles/container.hostServiceAgentUser"
  member   = each.value
}

# GKE creates the firewall rules for the cluster's load balancers. Without this role, no load balancer gets traffic.
resource "google_project_iam_member" "load_balancer_firewall" {
  for_each = local.gke_service_agents
  project  = var.host_project_id
  role     = google_project_iam_custom_role.load_balancer_firewall.id
  member   = each.value
}

# For each cluster

# The cluster, its nodes and its load balancers use the subnet.
resource "google_compute_subnetwork_iam_member" "network_user" {
  for_each   = local.subnet_grants
  project    = var.host_project_id
  region     = each.value.region
  subnetwork = each.value.subnet
  role       = "roles/compute.networkUser"
  member     = each.value.member
}

# The provisioning service account attaches the cluster's private DNS zone to the network.
resource "google_project_iam_member" "private_dns_zone_bind" {
  for_each = local.provisioning_service_accounts
  project  = var.host_project_id
  role     = google_project_iam_custom_role.private_dns_zone_bind.id
  member   = "serviceAccount:${each.value}"
}
