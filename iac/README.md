# 🌩️ OCI - Stacks do Terraform

```text
iac/
├── remote-backend-stack/  # Stack 1: bucket de Object Storage do state remoto (rodar primeiro)
├── network-stack/         # Stack 2: VCN, gateways, rotas, security lists, sub-redes
├── main-stack/            # Stack 3: Bastion + VM ARM com cluster kind + agendamentos (usa a rede da stack 2)
├── budget-stack/          # Stack 4 (opcional): budget de US$ 5 com alertas por e-mail
└── scripts/
    ├── check-arm-capacity.py # usado pela pipeline: há máquina ARM livre em algum AD?
    └── destroy-all.sh        # limpeza de emergência (fora do fluxo normal; veja "Limpeza")
```

**Tudo roda pelo GitHub Actions.** Criar, alterar e destruir é sempre pelo workflow *Terraform OCI (Plan, Apply, Destroy)*; não há passo que exija Terraform instalado no seu computador. Credenciais ficam só nos secrets do repositório.

## Por que stacks separadas?

Cada stack tem o **próprio state** e o próprio ciclo de vida:

1. **`remote-backend-stack`** cria o bucket `iac-tfstate-bucket` (versionado, privado, protegido contra destroy). Ele precisa existir antes das outras e não pode guardar o próprio state (problema do ovo e da galinha); a cada execução a pipeline importa o bucket, se ele já existir.
2. **`network-stack`** cria a rede. Muda pouco e é a base de tudo; com state separado, apagar ou recriar as VMs nunca encosta na rede.
3. **`main-stack`** cria as VMs, o Kubernetes e os agendamentos. Lê a VCN e as sub-redes dos outputs da network-stack (`terraform_remote_state`), sem duplicar nada.
4. **`budget-stack`** (opcional) cria o budget de US$ 5 com alertas por e-mail. Não depende da rede nem das VMs: continua criado mesmo com as stacks 2 e 3 destruídas.

As stacks 2, 3 e 4 usam o backend nativo `oci` do Terraform (1.12+), com state no bucket e **lock** (`network-stack/`, `main-stack/` e `budget-stack/terraform.tfstate`). A pipeline gera o `backend.hcl` sozinha a partir dos secrets.

## Ordem de execução

**Actions → Terraform OCI (Plan, Apply, Destroy) → Run workflow**, um de cada vez:

| # | stack | action | O que faz |
| :-: | :--- | :--- | :--- |
| 1 | `iac/remote-backend-stack` | `apply` | cria o bucket do state |
| 2 | `iac/network-stack` | `plan` | mostra os 9 recursos de rede; nada muda |
| 3 | `iac/network-stack` | `apply` | cria a rede |
| 4 | `iac/main-stack` | `plan` | mostra Bastion, a VM do cluster e os agendamentos; nada muda |
| 5 | `iac/main-stack` | `apply` | cria Bastion, a VM do cluster e os agendamentos |
| opcional | `iac/budget-stack` | `plan` / `apply` | budget de US$ 5 com alertas por e-mail ([README](budget-stack/README.md)); depende só do bucket |

Push/PR em `iac/**` roda só o `plan` da network-stack e da main-stack.

Guia completo, com secrets e IAM: [docs/00-do-zero.md](../docs/00-do-zero.md#passo-6-rodar-a-pipeline). Onde achar cada valor dos secrets: [passo 4.1](../docs/00-do-zero.md#41-onde-achar-cada-parâmetro).

### Mudar parâmetros

- Tamanho do cluster, horários, versão do Kubernetes: altere o `default` em `main-stack/variables.tf`, faça push (roda um `plan` automático) e depois `apply` pelo Run workflow.
- IP do SSH (network-stack) e tags (todas): **Settings → Secrets and variables → Actions → Variables** (`BASTION_ALLOWED_CIDR`, `TAG_*`).

Os arquivos `terraform.tfvars.example` e `backend.hcl.example` não fazem parte do fluxo: só documentam as variáveis que a pipeline preenche.

## Limpeza

Sempre na ordem inversa da criação:

| Quero | Como |
| :--- | :--- |
| Apagar VMs e agendamentos (mantém a rede) | Run workflow → `iac/main-stack`, marque **destroy** e digite `iac/main-stack` em *confirm* |
| Apagar também a rede | depois do anterior: `iac/network-stack`, marque **destroy** e digite `iac/network-stack` |
| Apagar o budget | Run workflow → `iac/budget-stack`, marque **destroy** e digite `iac/budget-stack` (independe das outras) |
| Apagar também o bucket do state | depois de todas as outras stacks (a `budget-stack` também guarda o state no bucket), pelo console: [remote-backend-stack/README.md](remote-backend-stack/README.md#apagar-o-bucket-só-no-fim-de-tudo) |

O `scripts/destroy-all.sh` é só para emergência (state perdido ou corrompido, recursos órfãos): ele roda fora da pipeline e só toca em `srv-bst-iad-01`, `srv-k8s-NN`, `lab-vcn-iad`, agendamentos `sched-*-vms-*`, a política `resource-scheduler-k8s-policy` e, se pedido, o bucket do state.
