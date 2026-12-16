# AWS EKS Platform Module

Provisions the AWS half of a Ryvn environment: a VPC (or a carve inside one you
already have), an EKS cluster with Karpenter for node autoscaling, Route 53
zones for the environment's public and internal domains, and the IAM roles the
in-cluster components assume.

This module is not meant to be consumed directly: it backs the `aws-platform`
blueprint, and Ryvn applies it once per environment with inputs taken from the
environment's configuration. It is published for review — so you can see exactly
what gets created in your account before you hand one over. To create an
environment, see the [AWS environment
docs](https://ryvn.ai/docs/iac/environments/aws); the variables below are the
knobs those docs expose.

## What's Included

- **Network**: three-AZ VPC with public, private and intra subnets, single NAT
  gateway, an S3 gateway endpoint on the private route table, optional flow
  logs and optional transit gateway landing-pad subnets.
- **Cluster**: EKS with a private API endpoint, control-plane logging, IRSA
  and Pod Identity, and envelope encryption with a customer-managed KMS key by
  default. The public API endpoint is off unless you list CIDRs in
  `cluster_endpoint_public_access_cidrs`.
- **Node groups**: a small `CriticalAddonsOnly` system group for the components
  Karpenter itself depends on; all other capacity comes from Karpenter.
- **Add-ons**: CoreDNS, kube-proxy, EBS CSI, EFS CSI, Pod Identity agent, and
  Karpenter's controller IAM role and interruption queue.
- **Cilium**: the CNI for new environments, installed by `ryvn-init` through
  CodeBuild inside the VPC. See [Cilium bootstrap](#cilium-bootstrap).
- **Ryvn agent** (`ryvn_agent`): the same CodeBuild run installs the agent
  once, with either CNI. See [Ryvn agent bootstrap](#ryvn-agent-bootstrap).
- **IAM**: roles for the Ryvn agent, external-dns, cert-manager, the AWS Load
  Balancer Controller, cluster-autoscaler (opt-in) and the Cilium operator
  (when `cni = "cilium"`). Every role can carry a permissions boundary.
- **DNS**: a public and a private Route 53 zone, with a CAA record on the
  public zone.
- **Agent runner resources** include a launch template for a short-lived EC2 instance in your VPC.
  The runner uses Kubernetes cluster-admin access to install or repair the Ryvn agent.
  Ryvn deletes the runner when the task ends.

## Control-plane logging

All five EKS control-plane log types remain enabled by default: `api`, `audit`,
`authenticator`, `controllerManager`, and `scheduler`. Set `enabled_log_types` in
the environment's `spec.config` to select which types EKS exports to CloudWatch.
The platform blueprint already forwards environment configuration to this module.

For a disposable internal test environment that does not need future Kubernetes
audit history, an explicit configuration can omit only `audit`:

```yaml
spec:
  config: |
    enabled_log_types:
      - api
      - authenticator
      - controllerManager
      - scheduler
```

This stops future audit export after the provisioning change is applied. It
preserves existing CloudWatch log history and does not change workload log
collection, CloudWatch retention, or VPC flow logs. Leave the default in place
where audit coverage is required. The `control_plane_logging` output reports the
selected types for audit-source discovery.

After `terraform init -backend=false`, run
`python3 tests/check_control_plane_logging.py` to check the mocked cluster plans
and audit-source metadata for the default and audit-free configurations, plus
rejection of unsupported log types. No AWS credentials are needed.

## Networking Modes

| Mode | Selected by | Module creates |
|------|-------------|----------------|
| Ryvn-provisioned VPC | neither `existing_vpc_id` nor subnet IDs | VPC, subnets, route tables, NAT |
| BYO VPC, carve | `existing_vpc_id` | subnets and route tables inside your VPC; NAT only when `egress_mode = "create_nat"` |
| BYO VPC, subnets | `existing_vpc_id` + `existing_workload_subnet_ids` | no network topology at all |

`network.tf` holds every conditional for these modes and normalizes them onto
one set of locals, so the rest of the module never learns which mode is active.
Its preconditions fail the plan (rather than a partial apply) when a carve would
overlap existing subnets, fall outside the VPC's CIDR associations, miss an AZ
covered by the transit gateway attachment, or land in subnets without a default
route.

### S3 gateway endpoint

S3 traffic from the nodes, including every ECR image layer, otherwise leaves
through the NAT gateway and pays its per-gigabyte fee. A gateway endpoint on the
private route table sends it over the AWS backbone instead, at no charge.
`vpc_endpoints.tf` creates one by default in a Ryvn-provisioned VPC, and never
in a BYO VPC: that network's design and egress path belong to the customer, who
adds the endpoint themselves from the account that owns it. Set
`create_s3_gateway_endpoint = false` to opt a Ryvn-provisioned VPC out; setting
it `true` alongside `existing_vpc_id` fails the plan.

Once the endpoint exists, S3 sees requests from this environment arriving from
the VPC rather than from `outbound_ips`. Bucket policies elsewhere that allow
the environment by NAT address must switch to an `aws:SourceVpc` condition.

### Managed egress firewall (`egress_firewall.enabled = true`)

Optional default-deny public IPv4 egress for a Ryvn-provisioned VPC: each
private subnet routes `0.0.0.0/0` through an AZ-local AWS Network Firewall
endpoint, then an AZ-local NAT gateway; exceptions are named hostname
(SNI/Host on 443/80) and narrow IP/port rules, compiled into one policy with a
cluster-only platform baseline. Ryvn-owned external subnet groups
(`additional_subnet_groups`) can be assigned a policy with
`egress_attachments`; nothing here accepts customer-chosen CIDRs.

The module ships with `enabled = false` and leaves the legacy network (single
NAT, one private route table, S3 gateway endpoint) alone. Enabled mode
requires `cni = "cilium"` and supports only a healthy Cilium ENI dataplane: a
new environment sets both from the first apply and bootstraps Cilium inside
the protected topology, an existing VPC-CNI environment needs a coordinated
CNI migration. `ryvn-init` installs Cilium in the same apply (see [Cilium
bootstrap](#cilium-bootstrap)). Enabling or disabling replaces NAT gateways,
public egress IPs and route ownership and removes the S3 gateway endpoint, so
on an existing environment it is a reviewed maintenance event, not a toggle.

- Feature and module reference (architecture, policy semantics, routing
  symmetry and drift warnings, `change_protection` scope, lifecycle and
  migration table, evidence boundaries, Tailscale example):
  [`egress_network/README.md`](egress_network/README.md).
- `additional_subnet_groups` sizing, allocation guard and deletion safeguards:
  [`workload_subnet_groups/README.md`](workload_subnet_groups/README.md)
  (the directory keeps its original name; the public input and output are
  `additional_subnet_groups`).
- Deployment-specific setup and verification procedures are maintained privately;
  review the [public module guide](egress_network/README.md) for limitations.

## Key Variables

| Name | Description | Default |
|------|-------------|---------|
| `environment_name` | Environment name, used as a suffix throughout | required |
| `account_id` | AWS account to provision into | required |
| `region` | AWS region | `"us-east-1"` |
| `public_root_domain` / `internal_root_domain` | Domains for the Route 53 zones | required |
| `cluster_version` | EKS Kubernetes version. On an existing cluster the plan fails if it skips a minor version or changes the major version, and keeps the current version if it is lower | `"1.35"` |
| `vpc_cidr` | CIDR for the VPC when the module creates it | `"10.0.0.0/16"` |
| `subnet_layout` | Subnet layout for a Ryvn-provisioned VPC: `"standard"` (3 AZs, `/20` private, `/24` public and intra, control plane on intra) or `"split"` (all available AZs, VPC split into two halves for private and public subnets, no intra subnets, control plane on private). `"split"` cannot be combined with `existing_vpc_id`, `workload_subnets_per_az > 1`, transit gateway subnets, `egress_firewall.enabled`, or `additional_subnet_groups` | `"standard"` |
| `workload_subnets_per_az` | Cluster workload subnets per AZ (1–4); raise it to add node/pod IP capacity inside the cluster's discovery, routing and policy | `1` |
| `existing_vpc_id` | Provision into an existing VPC | `null` |
| `existing_workload_subnet_ids` | Run nodes in pre-existing subnets, creating no topology | `[]` |
| `egress_mode` | `create_nat`, `nat_gateway` or `transit_gateway` | `"create_nat"` |
| `create_s3_gateway_endpoint` | Create an S3 gateway endpoint on the private route table; `null` means on for a Ryvn-provisioned VPC, off for BYO | `null` |
| `s3_gateway_endpoint_policy` | Endpoint policy JSON; `null` keeps AWS's allow-all default | `null` |
| `create_cluster_kms_key` | Use a customer-managed KMS key as the envelope-encryption KEK | `true` |
| `eks_managed_node_groups` | Node group overrides, merged with the defaults | `{}` |
| `cluster_addons` | Add-on overrides; `vpc-cni` settings are ignored when Cilium is enabled | `{}` |
| `cni` | Selected by `aws-platform`; existing installations retain their saved selection | `"vpc-cni"` (module fallback) |
| `ryvn_init_image` / `cilium_chart_version` | Bootstrap image (in `cilium` mode and with `ryvn_agent`) and Cilium chart version (in `cilium` mode) | `null`; required where used, set by the platform blueprint |
| `cilium_values` | Cilium Helm values used in `cilium` mode. The module adds the operator role, the `io.cilium/cluster-name` GC tag, the workload subnets and `AWS_DEFAULT_REGION`, and rejects values that set those or the API server address | `null`; required with `cilium`, set by the platform blueprint |
| `cilium_repair` | Force reinstall Cilium, even if a Ryvn installation has adopted it | `false` |
| `cilium_restart_pods_blocked_by_disruption_budgets` | When moving nodes to Cilium, delete pods whose PodDisruptionBudgets never allow evicting them instead of failing the apply. Bypasses those budgets and takes the workloads down; only for a move agreed with the customer | `false` |
| `ryvn_init_migration_timeout_seconds` | Extra time to move existing nodes from the VPC CNI to Cilium | `10800` |
| `ryvn_agent` | Agent chart `repository` URL, `chart` name, `chart_version` and `values` for `ryvn-init` to install once. The module adds `targetEnv` and the agent role's IRSA annotation, and rejects values that set them | `null`, which leaves the agent install to Ryvn |
| `egress_firewall` | Managed default-deny egress (`enabled`, `policies`, `cluster_policy_key`, `change_protection`); see [`egress_network/README.md`](egress_network/README.md) | `{ enabled = false }` |
| `platform_https_domains` | Extra exact HTTPS/443 hostnames the platform components reach (managing hub API/issuer/token, collector gateways, access tunnel). Added to the built-in AWS/registry baseline (never replacing it), cluster sources only; bare lower-case hostnames, no scheme/path/port/wildcard/IP. The Ryvn AWS blueprint fills this from the managing hub; standalone callers list them. Ignored while disabled | `[]` |
| `additional_subnet_groups` | Ordered list of named Ryvn-owned subnet groups for compute **outside** the cluster (`name`, `ipv4_prefix_length`, explicit `availability_zones`, `retired`); append and retain retired tombstones to preserve address history. One subnet + dedicated local-only route table per group and AZ, no cluster/Karpenter/Cilium discovery, created whether or not the firewall is enabled, allocated from a reserved area separate from the cluster's; see [`workload_subnet_groups/README.md`](workload_subnet_groups/README.md) for geometry and deletion safeguards | `[]` |
| `egress_attachments` | Named external compute classes: `{ subnet_group_key, policy_key }` assigns one group to one policy (inspected routes + source rules). No CIDRs, no subnet creation; requires the firewall to be enabled | `{}` |
| `cluster_access_entries` | Extra EKS access entries | `{}` |
| `pod_identity_associations` | Extra Pod Identity associations | `{}` |
| `terraform_executor_policies` | Replace the Ryvn agent's default IAM policy | `[]` |
| `iam_permissions_boundary_arn` | Permissions boundary for every role created | `null` |
| `cluster_endpoint_public_access_cidrs` | CIDRs that can reach the public API endpoint. The endpoint is off when this list is empty | `[]` |
| `skip_dns_provisioning` | Skip both Route 53 zones | `false` |

See `variables.tf` for the full set, including the `byo_*_subnet_cidrs`
overrides used when the head of a VPC's range is already occupied.

## Outputs

`cluster_*` (endpoint, CA data, name, OIDC issuer, version, status, region),
`vpc` (a map of ids, CIDRs, AZs, subnet ids and the S3 gateway endpoint id), `karpenter`, `public_domain`,
`internal_domain`, `outbound_ips` and `outbound_ips_known`, the IAM role ARNs
for each component, `addons` (per-addon IRSA role ARNs),
`cluster_secrets_encryption`, `control_plane_logging`, `egress_firewall`
(configured policy, `effective_rules`, `attachments`, firewall/NAT identifiers;
the same shape with `enabled = false` when disabled) and `additional_subnet_groups`
(per-group native subnet inventory); both are described in
[`egress_network/README.md`](egress_network/README.md).

`outbound_ips_known` distinguishes "this environment has no public egress
addresses" from "its egress is centralized and the addresses live elsewhere" —
consumers should not read an empty `outbound_ips` as the former.

## Cilium Bootstrap

- With `cni = "cilium"` the cluster gets no `vpc-cni` add-on, and new nodes
  carry the `node.cilium.io/agent-not-ready` taint until Cilium runs on them
  (managed node groups here, Karpenter node pools through the platform
  blueprint).
- [`modules/ryvn-init`](modules/ryvn-init/README.md) installs Cilium from a
  CodeBuild run inside the VPC, so nothing outside the VPC calls the cluster
  API. The apply waits for it and stops with the reason on failure; changing
  the image, chart version or values runs it again.
- The platform blueprint owns the Cilium values. The module adds only the
  cluster's own details before passing them to `ryvn-init`.
- Changing `cni` from `vpc-cni` to `cilium` on an existing cluster moves its
  nodes to Cilium one at a time in the same apply (cordon, drain, hand over,
  uncordon). If `ryvn_init_migration_timeout_seconds` runs out first, the next
  apply continues.
- If the CNI breaks, apply with `cilium_repair = true`, then set it back to
  `false`.
- If PodDisruptionBudgets never allow moving some pods, the apply fails before
  changing anything. For a move agreed with the customer, apply with
  `cilium_restart_pods_blocked_by_disruption_budgets = true` to delete those
  pods instead, which takes their workloads down, then set it back to `false`.

## Ryvn Agent Bootstrap

- With `ryvn_agent` set, the `ryvn-init` run installs the agent once, after
  Cilium (on `vpc-cni` it runs for the agent alone), so the first install needs
  no access to the cluster API from outside the VPC. Ryvn upgrades the agent
  from there. See [`modules/ryvn-init`](modules/ryvn-init/README.md#ryvn-agent).
- `ryvn-init` doesn't create the agent's credentials Secret yet, so the agent
  only starts once that Secret exists.

## One-Way Decisions

The VPC CIDR and subnet layout, the cluster name (derived from
`environment_name`), and the choice of envelope-encryption key cannot be
changed in place. Switching between networking modes on a live environment
means replacing the cluster. `workload_subnets_per_az` can be raised but not
lowered. An environment without a `cni` line can add `cni: cilium` later, but
once `cni` is set it can't change, so the move to Cilium can't be undone.

## Tests

`tests/byo_subnet_azs` is a self-contained mirror of the AZ-uniqueness logic in
`network.tf`, exercised without any provider credentials:

```bash
cd tests/byo_subnet_azs && terraform init -backend=false && terraform test
```

`tests/workload_subnets.tftest.hcl` plans the whole module against mock
providers:

```bash
terraform init -backend=false -upgrade && terraform test
```

`tests/cluster_version_step.tftest.hcl` covers the version-step check with the
same mock providers.

`tests/child_module` consumes this root as a child module. Its `init` fails on
any root-only block (`import`, backend) that the root's own tests cannot see:

```bash
cd tests/child_module && terraform init -backend=false && terraform validate
```

`egress_network/tests/` covers the rule compiler and subnet contract,
`workload_subnet_groups/tests/` the allocator and geometry guard, and
`modules/ryvn-init/tests/` the configuration and build timeout `ryvn-init`
gets (`terraform init -backend=false && terraform test` in each directory).
