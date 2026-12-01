# 🪣 Stack 1: Remote Backend (Object Storage)

Cria o bucket **`iac-tfstate-bucket`** (privado, versionado) que guarda o state da `main-stack`. Always Free: 20 GB de Object Storage; o state ocupa poucos KB.

## Pela pipeline

**Actions → Terraform OCI → Run workflow** → `target_stack = iac/remote-backend-stack`, `target_action = apply`.

- Se o bucket ainda não existe, ele é criado.
- Se já existe, a pipeline faz `terraform import` e o apply não muda nada (pode rodar quantas vezes quiser).

## Localmente

```bash
cd iac/remote-backend-stack
cp terraform.tfvars.example terraform.tfvars   # preencha
terraform init
terraform apply
terraform output backend_hcl_example           # trecho para o backend.hcl da main-stack
```

Se o bucket já foi criado pela pipeline e você quer gerenciá-lo localmente:

```bash
terraform import oci_objectstorage_bucket.tf_state_bucket "n/<namespace>/b/iac-tfstate-bucket"
```

## Outputs

| Output | Uso |
| :--- | :--- |
| `bucket_name` | nome do bucket |
| `bucket_namespace` | namespace do Object Storage da tenancy (vai no `backend.hcl`) |
| `backend_hcl_example` | trecho pronto do `backend.hcl` |

## Destruir o bucket (só no fim de tudo)

O bucket tem `prevent_destroy = true` e a pipeline recusa destruí-lo, porque ele guarda o state de toda a infraestrutura. Para apagar de propósito:

1. Destrua a `main-stack` primeiro.
2. Rode `bash iac/scripts/destroy-all.sh --include-state-bucket` (apaga todas as versões dos objetos e o bucket).
