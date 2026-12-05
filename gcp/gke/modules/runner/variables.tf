variable "project_id" {
  description = "Project of the cluster and of the runner VMs."
  type        = string
}

variable "environment" {
  description = "Name of the environment. The runner access tag key has it."
  type        = string
}

variable "cluster_name" {
  description = "Name of the GKE cluster the runner can access."
  type        = string
}

variable "cluster_id" {
  description = "ID of the cluster, projects/<project>/locations/<location>/clusters/<name>. Only the tag binding waits for it."
  type        = string
}

variable "cluster_location" {
  description = "Location of the cluster."
  type        = string
}

variable "provisioner_service_account_email" {
  description = "Service account that creates and deletes the runner VMs. It is the identity that applies this module."
  type        = string
}
