# OCI Compartment and Authentication
variable "tenancy_ocid" {
  type        = string
  description = "OCID da Tenancy na OCI"
}

variable "user_ocid" {
  type        = string
  description = "OCID do Usuário na OCI (ex.: svc_terraform)"
}

variable "fingerprint" {
  type        = string
  description = "Fingerprint da Chave de API RSA da OCI"
}

variable "private_key_path" {
  type        = string
  description = "Caminho para a chave privada da API da OCI"
}

variable "compartment_ocid" {
  type        = string
  description = "OCID do Compartimento na OCI"
}

variable "vcn_cidr" {
  type        = string
  description = "CIDR /16 da VCN. Vazio = automático pela região (iad 10.10.0.0/16, mad 10.20.0.0/16, outras 10.0.0.0/16)"
  default     = ""

  validation {
    condition     = var.vcn_cidr == "" || can(regex("^\\d+\\.\\d+\\.0\\.0/16$", var.vcn_cidr))
    error_message = "vcn_cidr deve ser um /16, por exemplo 10.30.0.0/16."
  }
}

variable "region" {
  type        = string
  description = "Região da OCI"
  default     = "us-ashburn-1"
}

variable "bastion_allowed_cidr" {
  type        = string
  description = "CIDR autorizado a fazer SSH no Bastion. Use o seu IP público com /32 (ex.: 200.100.50.25/32) para não expor a porta 22 à internet inteira."
  default     = "0.0.0.0/0"
}

# ------------------------------------------------------------------------------
# Tags (aplicadas em todos os recursos; veja tags.tf)
# ------------------------------------------------------------------------------
variable "project" {
  type        = string
  description = "Tag Project: nome do projeto"
  default     = "k8s-lab"
}

variable "environment" {
  type        = string
  description = "Tag Environment: lab, dev, staging ou prod"
  default     = "lab"

  validation {
    condition     = contains(["lab", "dev", "staging", "prod"], var.environment)
    error_message = "environment deve ser lab, dev, staging ou prod."
  }
}

variable "owner" {
  type        = string
  description = "Tag Owner: responsável pelos recursos (usuário do GitHub, time ou e-mail corporativo)"
  default     = "unassigned"
}

variable "cost_center" {
  type        = string
  description = "Tag CostCenter: centro de custo para rateio"
  default     = "always-free"
}

variable "repository" {
  type        = string
  description = "Tag Repository: repositório de origem (na pipeline: owner/repo do GitHub). Vazio = tag omitida."
  default     = ""
}

variable "extra_tags" {
  type        = map(string)
  description = "Freeform tags adicionais, somadas às padrão"
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.extra_tags) : can(regex("^[A-Za-z0-9_-]{1,100}$", k))])
    error_message = "Chaves de tag: até 100 caracteres, só letras, números, _ e - (sem espaço nem ponto)."
  }
}

variable "defined_tags" {
  type        = map(string)
  description = "Defined tags opcionais { \"Namespace.Chave\" = \"valor\" }. O Tag Namespace precisa existir antes."
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.defined_tags) : can(regex("^[^.]+\\.[^.]+$", k))])
    error_message = "Use o formato \"Namespace.Chave\" (ex.: \"Operations.CostCenter\")."
  }
}
