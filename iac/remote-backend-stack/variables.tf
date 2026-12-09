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
  description = "Fingerprint da Chave de API RSA"
}

variable "private_key_path" {
  type        = string
  description = "Caminho para a chave privada da API (.pem)"
  default     = "~/.oci/oci_api_key.pem"
}

variable "compartment_ocid" {
  type        = string
  description = "OCID do Compartimento onde o bucket será criado"
}

variable "region" {
  type        = string
  description = "Região da OCI"
  default     = "us-ashburn-1"
}

variable "bucket_name" {
  type        = string
  description = "Nome do bucket de Object Storage do state remoto"
  default     = "iac-tfstate-bucket"
}

# ------------------------------------------------------------------------------
# Tags (mesmas variáveis da main-stack)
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
  description = "Tag Repository: repositório de origem. Vazio = tag omitida."
  default     = ""
}

variable "extra_tags" {
  type        = map(string)
  description = "Freeform tags adicionais"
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
