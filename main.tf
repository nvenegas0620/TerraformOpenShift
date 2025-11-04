terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.11"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.48"
    }
  }
}

############################################
# Providers
############################################
provider "azurerm" {
  features {}
  # cámbialo si ocupás otra sub
  subscription_id = "f3593df5-fe46-426c-b32e-a02a3af87906"
}

provider "azuread" {}

############################################
# Quién soy
############################################
data "azurerm_client_config" "current" {}

############################################
# Resource Group donde va el ARO
############################################
resource "azurerm_resource_group" "aro" {
  name     = var.resource_group_name
  location = var.location
  prevent_deletion_if_contains_resources = false
  tags = {
    owner = "noel"
    env   = "dev"
  }
}

############################################
# SP del RP de ARO (el fijo de MSFT)
############################################
data "azuread_service_principal" "aro_rp" {
  # este viene de variables.tf
  application_id = var.aro_rp_app_id
}

############################################
# App + SP que usará TU clúster ARO
############################################
resource "azuread_application" "aro_sp_app" {
  display_name     = "tf-aro-sp-${var.cluster_name}"
  sign_in_audience = "AzureADMyOrg"
}

resource "azuread_service_principal" "aro_sp" {
  client_id = azuread_application.aro_sp_app.client_id
}

resource "azuread_application_password" "aro_sp_secret" {
  # usamos application_object_id porque el nuevo application_id da warning raro
  application_object_id = azuread_application.aro_sp_app.object_id
  display_name          = "tf-aro-sp-secret"
  end_date_relative     = "8760h"
}

############################################
# IDs y nombres que necesita el ARM
############################################
locals {
  # vnet que va a crear el ARM
  cluster_vnet_name = "aro-vnet-${var.cluster_name}"

  # <<< AQUÍ estaba el error >>>
  # todo en UNA sola interpolación
  cluster_vnet_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${azurerm_resource_group.aro.name}/providers/Microsoft.Network/virtualNetworks/${local.cluster_vnet_name}"

  master_subnet_id = "${local.cluster_vnet_id}/subnets/master-subnet"
  worker_subnet_id = "${local.cluster_vnet_id}/subnets/worker-subnet"
}

############################################
# ARM template inline (el que te dio Azure)
############################################
locals {
  aro_arm_template = {
    "$schema"       = "https://schema.management.azure.com/schemas/2015-01-01/deploymentTemplate.json#"
    "contentVersion" = "1.0.0.0"
    "parameters" = {
      "subscriptionId"             = { "type" = "string" }
      "resourceGroup"              = { "type" = "string" }
      "location"                   = { "type" = "string" }
      "resourceGroupLocation"      = { "type" = "string" }
      "clusterName"                = { "type" = "string" }
      "domainName"                 = { "type" = "string" }
      "clusterVersion"             = { "type" = "string", "defaultValue" = "" }
      "masterVmSize"               = { "type" = "string" }
      "workerVmSize"               = { "type" = "string" }
      "workerVmDiskSize"           = { "type" = "int", "minValue" = 128 }
      "workerCount"                = { "type" = "int" }
      "servicePrincipalClientId"   = { "type" = "string" }
      "servicePrincipalObjectId"   = { "type" = "string" }
      "servicePrincipalSecret"     = { "type" = "securestring" }
      "pullSecret"                 = { "type" = "securestring", "defaultValue" = "" }
      "rpServicePrincipalObjectId" = { "type" = "string" }
      "clusterVnetId"              = { "type" = "string" }
      "clusterVnetName"            = { "type" = "string" }
      "clusterVnetResourceGroup"   = { "type" = "string" }
      "masterSubnetId"             = { "type" = "string" }
      "workerSubnetId"             = { "type" = "string" }
      "apiServerVisibility"        = { "type" = "string", "allowedValues" = ["Public", "Private"] }
      "ingressVisibility"          = { "type" = "string", "allowedValues" = ["Public", "Private"] }
      "podCidr"                    = { "type" = "string" }
      "serviceCidr"                = { "type" = "string" }
    }
    "resources" = [
      # 1) VNET + subnets
      {
        "type"         = "Microsoft.Resources/deployments"
        "apiVersion"   = "2021-04-01"
        "name"         = "AroVnet_from_tf"
        "resourceGroup" = "[parameters('clusterVnetResourceGroup')]"
        "properties" = {
          "mode" = "Incremental"
          "template" = {
            "$schema"       = "https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#"
            "contentVersion" = "1.0.0.0"
            "resources" = [
              {
                "apiVersion" = "2024-01-01"
                "type"       = "Microsoft.Network/virtualNetworks"
                "name"       = "[parameters('clusterVnetName')]"
                "location"   = "[parameters('location')]"
                "tags"       = {}
                "properties" = {
                  "addressSpace" = {
                    "addressPrefixes" = [
                      "10.0.2.0/23"
                    ]
                  }
                  "subnets" = [
                    {
                      "name" = "master-subnet"
                      "properties" = {
                        "addressPrefix" = "10.0.2.0/27"
                        "serviceEndpoints" = [
                          {
                            "service" = "Microsoft.ContainerRegistry"
                          }
                        ]
                        "privateLinkServiceNetworkPolicies" = "Disabled"
                      }
                    },
                    {
                      "name" = "worker-subnet"
                      "properties" = {
                        "addressPrefix" = "10.0.2.128/25"
                        "serviceEndpoints" = [
                          {
                            "service" = "Microsoft.ContainerRegistry"
                          }
                        ]
                      }
                    }
                  ]
                }
              }
            ]
            "outputs" = {}
          }
        }
      },

      # 2) Role assignments sobre la VNET
      {
        "type"         = "Microsoft.Resources/deployments"
        "apiVersion"   = "2021-04-01"
        "name"         = "AroVnetRoles_from_tf"
        "resourceGroup" = "[parameters('clusterVnetResourceGroup')]"
        "dependsOn"    = ["AroVnet_from_tf"]
        "properties" = {
          "mode" = "Incremental"
          "template" = {
            "$schema"       = "https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#"
            "contentVersion" = "1.0.0.0"
            "resources" = [
              {
                "type" = "Microsoft.Network/virtualNetworks/providers/roleAssignments"
                "name" = "[concat(parameters('clusterVnetName'), '/Microsoft.Authorization/', guid(resourceGroup().id, deployment().name, parameters('servicePrincipalObjectId')))]"
                "apiVersion" = "2018-09-01-preview"
                "properties" = {
                  "roleDefinitionId" = "[concat('/subscriptions/', subscription().subscriptionId, '/providers/Microsoft.Authorization/roleDefinitions/', '4d97b98b-1d4f-4787-a291-c67834d212e7')]"
                  "principalId"      = "[parameters('servicePrincipalObjectId')]"
                  "principalType"    = "ServicePrincipal"
                  "scope"            = "[parameters('clusterVnetId')]"
                }
              },
              {
                "type" = "Microsoft.Network/virtualNetworks/providers/roleAssignments"
                "name" = "[concat(parameters('clusterVnetName'), '/Microsoft.Authorization/', guid(resourceGroup().id, deployment().name, parameters('rpServicePrincipalObjectId')))]"
                "apiVersion" = "2018-09-01-preview"
                "properties" = {
                  "roleDefinitionId" = "[concat('/subscriptions/', subscription().subscriptionId, '/providers/Microsoft.Authorization/roleDefinitions/', '4d97b98b-1d4f-4787-a291-c67834d212e7')]"
                  "principalId"      = "[parameters('rpServicePrincipalObjectId')]"
                  "principalType"    = "ServicePrincipal"
                  "scope"            = "[parameters('clusterVnetId')]"
                }
              }
            ]
            "outputs" = {}
          }
        }
      },

      # 3) ARO cluster
      {
        "type"       = "Microsoft.Resources/deployments"
        "apiVersion" = "2021-04-01"
        "name"       = "AroCluster_from_tf"
        "dependsOn"  = ["AroVnet_from_tf", "AroVnetRoles_from_tf"]
        "properties" = {
          "mode" = "Incremental"
          "template" = {
            "$schema"       = "https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#"
            "contentVersion" = "1.0.0.0"
            "resources" = [
              {
                "location"   = "[parameters('location')]"
                "name"       = "[parameters('clusterName')]"
                "type"       = "Microsoft.RedHatOpenShift/openShiftClusters"
                "tags"       = {}
                "apiVersion" = "2022-09-04"
                "properties" = {
                  "clusterProfile" = {
                    "domain"          = "[parameters('domainName')]"
                    "version"         = "[parameters('clusterVersion')]"
                    "resourceGroupId" = "[concat('/subscriptions/', subscription().subscriptionId,'/resourceGroups/aro-infra-from-tf-', parameters('clusterName'))]"
                    "fipsValidatedModules" = "Disabled"
                    "pullSecret"      = "[parameters('pullSecret')]"
                  }
                  "networkProfile" = {
                    "podCidr"     = "[parameters('podCidr')]"
                    "serviceCidr" = "[parameters('serviceCidr')]"
                  }
                  "servicePrincipalProfile" = {
                    "clientId"     = "[parameters('servicePrincipalClientId')]"
                    "clientSecret" = "[parameters('servicePrincipalSecret')]"
                  }
                  "masterProfile" = {
                    "vmSize"   = "[parameters('masterVmSize')]"
                    "subnetId" = "[parameters('masterSubnetId')]"
                    "encryptionAtHost" = "Disabled"
                  }
                  "workerProfiles" = [
                    {
                      "name"        = "worker"
                      "vmSize"      = "[parameters('workerVmSize')]"
                      "diskSizeGB"  = "[parameters('workerVmDiskSize')]"
                      "subnetId"    = "[parameters('workerSubnetId')]"
                      "count"       = "[parameters('workerCount')]"
                      "encryptionAtHost" = "Disabled"
                    }
                  ]
                  "apiserverProfile" = {
                    "visibility" = "[parameters('apiServerVisibility')]"
                  }
                  "ingressProfiles" = [
                    {
                      "name"       = "default"
                      "visibility" = "[parameters('ingressVisibility')]"
                    }
                  ]
                }
              }
            ]
            "outputs" = {}
          }
        }
      }
    ]
  }
}

############################################
# Deployment ARM
############################################
resource "azurerm_resource_group_template_deployment" "aro" {
  name                = "aro-deploy-from-tf"
  resource_group_name = azurerm_resource_group.aro.name
  deployment_mode     = "Incremental"
  delete_nested_resources  = false

  template_content = jsonencode(local.aro_arm_template)

  parameters_content = jsonencode({
    subscriptionId             = { value = data.azurerm_client_config.current.subscription_id }
    resourceGroup              = { value = azurerm_resource_group.aro.name }
    location                   = { value = var.location }
    resourceGroupLocation      = { value = var.location }
    clusterName                = { value = var.cluster_name }
    domainName                 = { value = var.domain_name }
    clusterVersion             = { value = var.cluster_version }
    masterVmSize               = { value = var.master_vm_size }
    workerVmSize               = { value = var.worker_vm_size }
    workerVmDiskSize           = { value = var.worker_disk_size }
    workerCount                = { value = var.worker_count }
    servicePrincipalClientId   = { value = azuread_application.aro_sp_app.application_id }
    servicePrincipalObjectId   = { value = azuread_service_principal.aro_sp.object_id }
    servicePrincipalSecret     = { value = azuread_application_password.aro_sp_secret.value }
    pullSecret                 = { value = file(var.pull_secret_file) }
    rpServicePrincipalObjectId = { value = data.azuread_service_principal.aro_rp.object_id }
    clusterVnetId              = { value = local.cluster_vnet_id }
    clusterVnetName            = { value = local.cluster_vnet_name }
    clusterVnetResourceGroup   = { value = azurerm_resource_group.aro.name }
    masterSubnetId             = { value = local.master_subnet_id }
    workerSubnetId             = { value = local.worker_subnet_id }
    apiServerVisibility        = { value = "Public" }
    ingressVisibility          = { value = "Public" }
    podCidr                    = { value = var.pod_cidr }
    serviceCidr                = { value = var.service_cidr }
  })

  depends_on = [
    azuread_application.aro_sp_app,
    azuread_service_principal.aro_sp,
    azuread_application_password.aro_sp_secret
  ]
}
