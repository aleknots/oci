# Budget de custo da conta OCI: alerta por e-mail se o gasto passar de US$ 5 no mês.
# O budget só envia alertas: não bloqueia nem desliga recursos.
# Recursos Always Free custam US$ 0 e não contam para o budget.

# Budgets ficam sempre no compartment root (tenancy).
resource "oci_budget_budget" "lab_budget" {
  compartment_id = var.tenancy_ocid
  display_name   = "budget-lab-${var.budget_amount}usd"
  description    = "Budget mensal do lab de estudos OCI"
  amount         = var.budget_amount
  reset_period   = "MONTHLY"

  # Monitora a conta inteira (compartment root e todos os filhos)
  target_type = "COMPARTMENT"
  targets     = [var.tenancy_ocid]

  freeform_tags = merge(local.common_tags, { Component = "budget" })
  defined_tags  = local.defined_tags

  lifecycle {
    # Oracle-Tags: tags automáticas da OCI (CreatedBy / CreatedOn)
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# Alerta 1: gasto real chegou a 50% (US$ 2,50 com o padrão de US$ 5)
resource "oci_budget_alert_rule" "actual_50" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "real-50pct"
  type           = "ACTUAL"
  threshold      = 50
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: gasto real atingiu 50% do budget de US$ ${var.budget_amount}."
}

# Alerta 2: gasto real chegou a 100% (US$ 5)
resource "oci_budget_alert_rule" "actual_100" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "real-100pct"
  type           = "ACTUAL"
  threshold      = 100
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: gasto real atingiu 100% do budget de US$ ${var.budget_amount}. Verifique recursos pagos ligados."
}

# Alerta 3: a previsão de gasto do mês passa de 100% (avisa antes de acontecer)
resource "oci_budget_alert_rule" "forecast_100" {
  budget_id      = oci_budget_budget.lab_budget.id
  display_name   = "previsto-100pct"
  type           = "FORECAST"
  threshold      = 100
  threshold_type = "PERCENTAGE"
  recipients     = var.alert_email
  message        = "OCI lab: a previsão de gasto do mês passa do budget de US$ ${var.budget_amount}."
}
