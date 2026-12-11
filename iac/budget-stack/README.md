# 💰 Stack 4: Budget de custo

Cria um **budget mensal de US$ 5** para a conta inteira, com alertas por e-mail. Serve de rede de proteção caso algum recurso pago fique ligado (por exemplo, depois do upgrade para Pay As You Go).

| Recurso | Nome | Detalhe |
| :--- | :--- | :--- |
| Budget | `budget-lab-5usd` | compartment root, conta inteira, reinicia todo mês |
| Alerta | `real-50pct` | gasto real chegou a 50% (US$ 2,50) |
| Alerta | `real-100pct` | gasto real chegou a 100% (US$ 5) |
| Alerta | `previsto-100pct` | a previsão do mês passa de US$ 5 (avisa antes de acontecer) |

> [!IMPORTANT]
> O budget **só avisa**: não bloqueia nem desliga nada. Recursos Always Free custam US$ 0 e não contam. Os dados de custo da OCI atualizam algumas vezes por dia, então o alerta pode chegar horas depois do gasto.

O budget não custa nada. State próprio no bucket: `budget-stack/terraform.tfstate`. Ele não depende da rede nem das VMs: pode ficar criado mesmo com a `main-stack` e a `network-stack` destruídas.

Passo a passo completo (pré-requisitos, conferir no console, o que fazer ao receber um alerta): [docs/00-do-zero.md, passo 6.1](../../docs/00-do-zero.md#61-budget-de-custo-us-5).

## Pré-requisitos

1. O bucket da `remote-backend-stack`.
2. Na política `TerraformIaCPolicy`, a linha `Allow group 'Default'/'TerraformGroup' to manage usage-budgets in tenancy` ([passo 3.3](../../docs/00-do-zero.md#33-política-terraformiacpolicy)).
3. O secret **`BUDGET_ALERT_EMAIL`** com o e-mail que recebe os alertas (vários: separe por vírgula). Fica só no secret: a variável é `sensitive` e não aparece no plan nem nos logs.

## Executar (pela pipeline)

**Run workflow** → `stack = iac/budget-stack` → `plan` (confira) → `apply`.

Destroy: marque **destroy** e digite `iac/budget-stack` em *confirm*.

## Variáveis

| Variável | Padrão | Observação |
| :--- | :--- | :--- |
| `budget_amount` | `5` | valor mensal em USD; na pipeline: variable `BUDGET_AMOUNT` |
| `alert_email` | (obrigatória) | na pipeline: secret `BUDGET_ALERT_EMAIL` |
| `project` / `environment` / `owner` / `cost_center` | `k8s-lab` / `lab` / `unassigned` / `always-free` | tags; na pipeline: variables `TAG_*` |
| `extra_tags` / `defined_tags` | `{}` | variables `TAG_EXTRA` / `TAG_DEFINED` (JSON) |
