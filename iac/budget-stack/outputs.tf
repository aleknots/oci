output "budget_id" {
  description = "OCID do budget"
  value       = oci_budget_budget.lab_budget.id
}

output "budget_amount" {
  description = "Valor mensal do budget (na moeda de faturamento da conta)"
  value       = oci_budget_budget.lab_budget.amount
}
