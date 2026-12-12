# ADR-001: Multi-AZ Base Network Topology with Optional NAT and S3 Gateway Endpoint

- **Status:** Accepted
- **Date:** 2026-12-12
- **Scope:** `modules/network` (`terraform-aws-syspulse`)

## Context
The `syspulse` workload requires a reusable AWS network foundation in `us-east-1` aligned with `SAA-C03` resilience and security standards while operating under AWS Academy Learner Lab constraints (limited budget, no custom IAM role/policy creation, and strict static checks via `tflint` and `trivy config`).

## Decision
- Provision a dedicated VPC (`10.20.0.0/16`) with `enable_dns_support = true` and `enable_dns_hostnames = true`.
- Deploy 2 public subnets (`10.20.1.0/24`, `10.20.2.0/24`) and 2 private subnets (`10.20.11.0/24`, `10.20.12.0/24`) across 2 Availability Zones (`us-east-1a`, `us-east-1b`), enforcing `map_public_ip_on_launch = false`.
- Use 1 shared public route table (`0.0.0.0/0 -> IGW`) and 1 dedicated private route table per AZ.
- Attach a free Gateway VPC Endpoint for S3 (`com.amazonaws.us-east-1.s3`) to all private route tables.
- Parameterize NAT Gateways (`enable_nat_gateway = false`, `single_nat_gateway = true` by default) so base validation costs `$0.00/h` and outbound egress can be enabled cleanly for compute sessions without recreating route tables.

## Alternatives Rejected
- **Always-on HA NAT Gateways:** adds ~$64.80/month plus data processing charges unnecessarily when no compute nodes are running.
- **Single-AZ or single shared private route table:** breaks Multi-AZ fault isolation and blocks clean promotion to per-AZ NAT HA.
- **S3 Interface Endpoint (PrivateLink):** incurs hourly and per-GB charges without hybrid/on-prem DNS requirements.
- **`map_public_ip_on_launch = true`:** fails least-privilege checks (`trivy`) and is unnecessary since ALBs manage their own public ENIs.

## Consequences & Trade-offs
- **Pros:** `$0.00/h` idle cost, zero custom IAM dependencies, seamless switch to single or HA NAT via variables.
- **Trade-offs:** private subnets have no outbound Internet access (required in Phase 2 to pull container images from GHCR and reach SSM endpoints) while `enable_nat_gateway = false`; VPC Flow Logs, default SG lockdown, and scoped S3 endpoint policies remain tracked as follow-up hardening items.
