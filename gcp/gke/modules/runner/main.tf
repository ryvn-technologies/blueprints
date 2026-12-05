locals {
  # Service account IDs and role IDs are project-wide. Derive both from the cluster.
  cluster_fingerprint = substr(sha256(var.cluster_name), 0, 16)

  # Each install's VM and its boot disk have the name runner-<task ID>.
  runner_name_prefix = "runner-"
}

# The identity of runner VMs. Its only grant is the cluster access below.
resource "google_service_account" "runner" {
  project      = var.project_id
  account_id   = "runner-${local.cluster_fingerprint}"
  display_name = "Runner VMs of ${var.cluster_name}"
}

# GKE has no access entry for one cluster. The grant is on the project, but
# its condition matches only resources with this tag, and only the cluster has it.
# A tag key is unique in the project and each environment has its own state, so
# the environment's name is in the key. Environments cannot share one key.
resource "google_tags_tag_key" "runner_access" {
  parent      = "projects/${var.project_id}"
  short_name  = "runner-access-${var.environment}"
  description = "Access of the runner VMs of the environment ${var.environment}"
}

resource "google_tags_tag_value" "runner_access" {
  parent      = google_tags_tag_key.runner_access.id
  short_name  = "true"
  description = "Runner VMs of the environment ${var.environment} can access this resource"
}

resource "google_tags_location_tag_binding" "cluster" {
  parent    = "//container.googleapis.com/${var.cluster_id}"
  location  = var.cluster_location
  tag_value = google_tags_tag_value.runner_access.id

  # The provisioner's permission to bind the tag value comes from this grant.
  depends_on = [google_project_iam_member.provisioner_runner_machines]
}

resource "google_project_iam_member" "runner_cluster_admin" {
  project = var.project_id
  role    = "roles/container.admin"
  member  = google_service_account.runner.member

  condition {
    title       = "runner-access"
    description = "Only where the tag ${google_tags_tag_key.runner_access.short_name} is ${google_tags_tag_value.runner_access.short_name}"
    expression  = "resource.matchTagId('${google_tags_tag_key.runner_access.id}', '${google_tags_tag_value.runner_access.id}')"
  }
}

# What the provisioner needs to create and delete a runner VM, and to bind the
# tag above. It already has compute.subnetworks.use, compute.zoneOperations.get,
# iam.serviceAccounts.actAs and container.clusters.createTagBinding.
resource "google_project_iam_custom_role" "runner_machines" {
  project     = var.project_id
  role_id     = "runner_machines_${local.cluster_fingerprint}"
  title       = "Runner VMs of ${var.cluster_name}"
  description = "Create and delete the short-lived VMs that install the agent from inside the network"
  permissions = [
    "compute.disks.create",
    "compute.instances.create",
    "compute.instances.delete",
    "compute.instances.setLabels",
    "compute.instances.setMetadata",
    "compute.instances.setServiceAccount",
    "compute.instances.setTags",
    "resourcemanager.tagValueBindings.create",
    "resourcemanager.tagValueBindings.delete",
  ]
}

# Granted here, so an existing provisioner role needs no update. The VM part of
# the condition covers the project: it names no cluster.
resource "google_project_iam_member" "provisioner_runner_machines" {
  project = var.project_id
  role    = google_project_iam_custom_role.runner_machines.id
  member  = "serviceAccount:${var.provisioner_service_account_email}"

  condition {
    title       = "runner-vms"
    description = "Only VMs and boot disks named ${local.runner_name_prefix}*, and the runner access tag value"
    expression  = <<-EOT
      (resource.type == "compute.googleapis.com/Instance" && resource.name.extract("/instances/{name}").startsWith("${local.runner_name_prefix}")) ||
      (resource.type == "compute.googleapis.com/Disk" && resource.name.extract("/disks/{name}").startsWith("${local.runner_name_prefix}")) ||
      resource.name == "${google_tags_tag_value.runner_access.id}"
    EOT
  }
}
