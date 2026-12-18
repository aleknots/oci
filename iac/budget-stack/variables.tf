# OCI Authentication
variable "tenancy_ocid" {
  type        = string
  description = "OCID da Tenancy na OCI (o budget fica no compartment root)"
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

variable "region" {
  type        = string
  description = "Região da OCI (use a home region da conta)"
  default     = "us-ashburn-1"
}

# ------------------------------------------------------------------------------
# Budget
# ------------------------------------------------------------------------------
variable "budget_amount" {
  type        = number
  description = "Valor mensal do budget, na moeda de faturamento da conta (BRL numa conta do Brasil)"
  default     = 20

  validation {
    condition     = var.budget_amount > 0
    error_message = "budget_amount deve ser maior que zero."
  }
}

variable "alert_email" {
  type        = string
  description = "E-mail(s) que recebem os alertas, separados por vírgula. Na pipeline: secret BUDGET_ALERT_EMAIL."
  sensitive   = true # não aparece no plan nem nos logs públicos do Actions

  validation {
    condition     = can(regex("^[^@,\\s]+@[^@,\\s]+(\\s*,\\s*[^@,\\s]+@[^@,\\s]+)*$", var.alert_email))
    error_message = "alert_email vazio ou inválido. Crie o secret BUDGET_ALERT_EMAIL (Settings > Secrets and variables > Actions)."
  }
}

# ------------------------------------------------------------------------------
# Tags (aplicadas no budget; veja tags.tf)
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
