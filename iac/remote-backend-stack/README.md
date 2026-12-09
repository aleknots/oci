# 🪣 Stack 1: Remote Backend (Object Storage)

Cria o bucket **`iac-tfstate-bucket`** (privado, versionado) que guarda o state da `network-stack` e da `main-stack`. Always Free: 20 GB de Object Storage; o state ocupa poucos KB.

## Executar (pela pipeline)

**Actions → Terraform OCI → Run workflow** → `target_stack = iac/remote-backend-stack`, `target_action = apply`.

- Se o bucket ainda não existe, ele é criado.
- Se já existe, a pipeline faz `terraform import` e o apply não muda nada (pode rodar quantas vezes quiser).
- O state desta stack não é guardado: a cada execução a pipeline reimporta o bucket. Por isso ela pode rodar quantas vezes for preciso.

Este projeto não roda Terraform localmente: tudo passa pelo GitHub Actions ([guia do zero, passo 6](../../docs/00-do-zero.md#passo-6-rodar-a-pipeline)).

## Outputs (no *Summary* da execução)

| Output | Uso |
| :--- | :--- |
| `bucket_name` | nome do bucket |
| `bucket_namespace` | namespace do Object Storage da tenancy (a pipeline usa sozinha no backend das outras stacks) |
| `backend_hcl_example` | referência do backend gerado pela pipeline |

## Apagar o bucket (só no fim de tudo)

O bucket tem `prevent_destroy = true` e a pipeline recusa destruí-lo, porque ele guarda o state de toda a infraestrutura. Para apagar de propósito, depois que não houver mais nada:

1. **Destrua pela pipeline, nesta ordem**: `iac/main-stack` e depois `iac/network-stack` (Run workflow, marque **destroy** e digite o caminho da stack em *confirm_destroy_path*).
2. No console: ☰ → **Storage** → **Buckets** → `iac-tfstate-bucket`.
3. Aba **Objects**: selecione tudo → **Delete**. Como o bucket é versionado, ative **Show deleted objects** e apague também as versões antigas.
4. **Actions** (ou **More actions**) → **Delete** o bucket.

Na próxima execução com `apply` desta stack, a pipeline cria o bucket de novo, vazio.
