# Tags padrão (mesmo esquema das outras stacks; veja iac/main-stack/tags.tf)
locals {
  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      Owner       = var.owner
      CostCenter  = var.cost_center
      ManagedBy   = "terraform"
      Stack       = "budget-stack"
    },
    var.repository == "" ? {} : { Repository = var.repository },
    var.extra_tags,
  )

  # null = o Terraform não gerencia defined tags (nenhum diff)
  defined_tags = length(var.defined_tags) > 0 ? var.defined_tags : null
}
