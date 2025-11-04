variable "location" {
  type    = string
  default = "australiacentral"
}

variable "resource_group_name" {
  type    = string
  default = "rg-aro-demo"
}

variable "cluster_name" {
  type    = string
  default = "aro-noel"
}

variable "domain_name" {
  type    = string
  default = "noel"
}

variable "cluster_version" {
  type    = string
  default = ""
}

variable "master_vm_size" {
  type    = string
  default = "Standard_D8s_v3"
}

variable "worker_vm_size" {
  type    = string
  default = "Standard_D8s_v3"
}

variable "worker_disk_size" {
  type    = number
  default = 128
}

variable "worker_count" {
  type    = number
  default = 3
}

variable "pod_cidr" {
  type    = string
  default = "10.128.0.0/14"
}

variable "service_cidr" {
  type    = string
  default = "172.30.0.0/16"
}

#variable "pull_secret" {
#  type      = string
#  default   = ""
#  sensitive = true
#}

# RP de ARO (fijo, de tu portal)
variable "aro_rp_app_id" {
  type    = string
  default = "f1dd0a37-89c6-4e07-bcd1-ffd3d43d8875"
}

variable "pull_secret_file" {
  type = string
}
