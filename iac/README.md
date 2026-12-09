# 🌩️ OCI - Stacks do Terraform

```text
iac/
├── remote-backend-stack/  # Stack 1: bucket de Object Storage do state remoto (rodar primeiro)
├── main-stack/            # Stack 2: VCN + Bastion + 2 nós K8s ARM + Kubernetes (state no bucket da stack 1)
└── scripts/destroy-all.sh # limpeza de emergência (fora do fluxo normal; veja "Limpeza")
```

**Tudo roda pelo GitHub Actions.** Criar, alterar e destruir é sempre pelo workflow *Terraform OCI (Plan, Apply, Destroy)*; não há passo que exija Terraform instalado no seu computador. Credenciais ficam só nos secrets do repositório.

## Por que duas stacks?

A main-stack guarda o state no bucket. Esse bucket precisa existir **antes**, e não pode guardar o próprio state (problema do ovo e da galinha). Por isso:

1. **`remote-backend-stack`** cria o bucket `iac-tfstate-bucket` (versionado, privado, protegido contra destroy). A cada execução a pipeline importa o bucket, se ele já existir.
2. **`main-stack`** usa o backend nativo `oci` do Terraform (1.12+), com state no bucket e **lock**. A pipeline gera o `backend.hcl` sozinha a partir dos secrets.

## Ordem de execução

**Actions → Terraform OCI (Plan, Apply, Destroy) → Run workflow**, um de cada vez:

| # | target_stack | target_action | scope | O que faz |
| :-: | :--- | :--- | :--- | :--- |
| 1 | `iac/remote-backend-stack` | `apply` | `all` (ignorado) | cria o bucket do state |
| 2 | `iac/main-stack` | `plan` | `network` ou `all` | mostra o que será criado; nada muda |
| 3 | `iac/main-stack` | `apply` | `network` ou `all` | cria a rede (`network`) ou tudo (`all`) |

Guia completo, com secrets e IAM: [docs/00-do-zero.md](../docs/00-do-zero.md#passo-6-rodar-a-pipeline). Onde achar cada valor dos secrets: [passo 4.1](../docs/00-do-zero.md#41-onde-achar-cada-parâmetro).

### Criar só a rede primeiro

Use **scope = `network`** nas linhas 2 e 3. O plan/apply fica limitado a 9 recursos: VCN, Internet Gateway, NAT Gateway, as 2 route tables, as 2 security lists e as 2 sub-redes. Depois rode `iac/main-stack` + `apply` com **scope = `all`** para criar o Bastion, os nós e os agendamentos.

### Mudar parâmetros

- Tamanho do cluster, horários, versão do Kubernetes: altere o `default` em `main-stack/variables.tf`, faça push (roda um `plan` automático) e depois `apply` pelo Run workflow.
- IP do SSH e tags: **Settings → Secrets and variables → Actions → Variables** (`BASTION_ALLOWED_CIDR`, `TAG_*`).

Os arquivos `terraform.tfvars.example` e `backend.hcl.example` não fazem parte do fluxo: só documentam as variáveis que a pipeline preenche.

## Limpeza

| Quero | Como |
| :--- | :--- |
| Apagar rede, VMs e agendamentos | Run workflow → `iac/main-stack`, marque **destroy** e digite `iac/main-stack` em *confirm_destroy_path* |
| Apagar também o bucket do state | depois do destroy acima, pelo console: [remote-backend-stack/README.md](remote-backend-stack/README.md#apagar-o-bucket-só-no-fim-de-tudo) |

O `scripts/destroy-all.sh` é só para emergência (state perdido ou corrompido, recursos órfãos): ele roda fora da pipeline e só toca em `srv-bst-01`, `srv-k8s-NN`, `k8s-vcn`, agendamentos `sched-*-vms-*`, a política `resource-scheduler-k8s-policy` e, se pedido, o bucket do state.
