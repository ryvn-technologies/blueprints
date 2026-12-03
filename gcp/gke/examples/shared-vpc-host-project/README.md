# Shared VPC host project setup

Example Terraform that prepares a Shared VPC host project for GKE clusters in service projects. One configuration
covers the host project and every cluster on it. Copy it and change it to fit your setup.

It creates, in the host project:

- Once:
  - The Kubernetes Engine API
  - A custom role with `dns.networks.bindPrivateDNSZone`
  - A custom role to manage firewall rules, so that GKE can create the rules for load balancers
- For each service project:
  - The attachment of the service project
  - Host Service Agent User for the service project's GKE service agent
  - The firewall role for the service project's GKE service agent
- For each cluster:
  - Compute Network User on the subnet for the GKE service agent, the Google APIs service agent and the
    provisioning service account
  - The DNS role for the provisioning service account

Every grant is additive. The example does not change or remove IAM bindings that already exist.

## Use

Each provisioning service account and each service project's Kubernetes Engine API must exist first. Apply as a
Shared VPC Admin with the Owner role on the host project.

```hcl
# terraform.tfvars
host_project_id = "network-project"

clusters = {
  production = {
    service_project_id           = "my-project-123"
    region                       = "us-east1"
    subnet_name                  = "my-subnet"
    provisioning_service_account = "provisioner@my-project-123.iam.gserviceaccount.com"
  }
}
```

```bash
terraform init
terraform apply
```

To check the result, list the subnets that GKE can use from the service project:

```bash
gcloud container subnets list-usable --project=my-project-123 --network-project=network-project
```

The output lists the subnet and its secondary ranges.

To add a cluster, add an entry to `clusters` and apply. To remove one, delete its entry and apply. The custom roles
and the grants that other clusters use stay.

## Change it to fit

- If your project setup already attaches the service projects, remove `google_compute_shared_vpc_service_project`.
  When two Terraform states own an attachment, a destroy of one detaches the project.
