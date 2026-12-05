output "service_account_email" {
  description = "Service account that runner VMs run as."
  value       = google_service_account.runner.email
}

output "image" {
  description = "Boot disk image of runner VMs."
  value       = "projects/debian-cloud/global/images/family/debian-12"
}

output "provisioner_binding" {
  description = "The provisioner's grant for runner VMs."
  value       = google_project_iam_member.provisioner_runner_machines
}

output "cluster_binding" {
  description = "The runner's grant for its cluster."
  value       = google_project_iam_member.runner_cluster_admin
}
