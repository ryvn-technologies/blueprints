variable "cluster_name" {
  description = "AKS cluster name used to name the runner resources."
  type        = string
}

variable "cluster_id" {
  description = "Resource ID of the AKS cluster the runner can administer."
  type        = string
}

variable "location" {
  description = "Azure region of the cluster and its runner VMs."
  type        = string
}

variable "tags" {
  description = "Tags for the runner resource group and managed identity."
  type        = map(string)
  default     = {}
}
