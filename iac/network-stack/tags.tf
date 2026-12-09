# Tags padrão (mesmo esquema das outras stacks; veja iac/main-stack/tags.tf)
locals {
  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      CostCenter  = var.cost_center
      ManagedBy   = "terraform"
      Stack       = "network-stack"
    },
    var.repository == "" ? {} : { Repository = var.repository },
    var.extra_tags,
  )

  network_tags = merge(local.common_tags, { Component = "network" })

  # null = o Terraform não gerencia defined tags (nenhum diff)
  defined_tags = length(var.defined_tags) > 0 ? var.defined_tags : null
}

# Cada recurso ignora Oracle-Tags.CreatedBy / CreatedOn (tags automáticas da OCI)
# para o plan não tentar removê-las a cada execução.
