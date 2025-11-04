# Azure Red Hat OpenShift (ARO) – Terraform (Cluster-only)

This repository deploys an **Azure Red Hat OpenShift (ARO)** cluster using Terraform.
It focuses exclusively on the **cluster creation** (no extra infra like VMs, firewalls, or app gateways).

---

## Prerequisites

- **Azure CLI** (az) ≥ 2.57
- **Terraform** ≥ 1.5
- Azure permissions:
  - `Owner` or `Contributor` + `User Access Administrator` at subscription scope
- Providers registered (run once per subscription):
  ```bash
  az login
  az account set --subscription "<SUBSCRIPTION_ID>"

  az provider register -n Microsoft.RedHatOpenShift --wait
  az provider register -n Microsoft.Network --wait
  az provider register -n Microsoft.Compute --wait
  az provider register -n Microsoft.Authorization --wait
