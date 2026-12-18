# Do zero ao cluster Kubernetes na OCI (Always Free)

Este guia leva você de **nenhuma conta** até um **cluster Kubernetes (1 master + 2 workers) rodando na Oracle Cloud**, sem instalar Terraform no seu computador: tudo roda no GitHub Actions. Você só precisa de um navegador e de um terminal com `ssh` (Linux, macOS, WSL ou PowerShell do Windows).

Tempo estimado: 40 minutos na primeira vez.

| Passo | Onde | O que |
| :-: | :--- | :--- |
| 1 | Oracle Cloud | Criar a conta e escolher a home region |
| 2 | GitHub | Fazer fork deste repositório e habilitar o Actions |
| 3 | Oracle Cloud | Criar grupo, usuário de automação e política (IAM) |
| 4 | Oracle Cloud | Gerar a API key do usuário de automação |
| 5 | Seu computador + GitHub | Gerar a chave SSH e cadastrar os secrets |
| 6 | GitHub Actions | Rodar a pipeline (3 cliques) |
| 7 | Seu computador | Entrar no cluster |

---

## O que será criado (e quanto custa)

```text
Internet ──► srv-bst-iad-01 (Bastion, IP público, SSH)
                 │ ProxyJump
                 ▼
        ┌─── sub-rede privada 10.10.2.0/24 (sem IP público) ───┐
        │ srv-k8s-iad-01  2 OCPUs ARM / 12 GB, Docker + kind   │
        │   ├─ lab-control-plane   (master, container)         │
        │   ├─ lab-worker          (worker, container)         │
        │   └─ lab-worker2         (worker, container)         │
        └────────────────── saída via NAT Gateway ─────────────┘
```

Nomes e IPs mudam por conta (região): o código de 3 letras da região entra no nome de cada recurso, e cada conta tem a sua faixa de IP. Os exemplos deste guia são de Ashburn.

| Conta (environment) | Região | VMs | VCN | Bastion | `srv-k8s` (API do Kubernetes) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ashburn` | `us-ashburn-1` | `srv-bst-iad-01`, `srv-k8s-iad-01` | `lab-vcn-iad`, `10.10.0.0/16` | `10.10.1.5` | `10.10.2.11` |
| `madrid` | `eu-madrid-3` | `srv-bst-mad-01`, `srv-k8s-mad-01` | `lab-vcn-mad`, `10.20.0.0/16` | `10.20.1.5` | `10.20.2.11` |

O IP **público** do Bastion é escolhido pela OCI na criação e não dá para definir: veja no output `bastion_public_ip` da execução.

**Madrid 3 não tem o shape gratuito do Bastion** (`VM.Standard.E2.1.Micro`). Lá o lab usa **uma VM só**: com a Environment variable `SINGLE_PUBLIC_NODE` = `true` no environment `madrid`, o `srv-k8s-mad-01` vai para a sub-rede pública, com IP público e IP privado `10.20.1.11`, fica com o A1 inteiro (2 OCPUs / 12 GB) e faz também o papel de Bastion. O SSH continua liberado só para `BASTION_ALLOWED_CIDR` (use o seu IP `/32`), e a API do Kubernetes (6443) não fica exposta: acesse pelo túnel SSH (output `kubectl_tunnel_command`).

| Recurso | Limite Always Free | Uso |
| :--- | :--- | :--- |
| Ampere A1 (ARM) | 2 OCPUs e 12 GB no total | 2 OCPUs e 12 GB |
| AMD E2.1.Micro | até 2 VMs | 1 (Bastion) |
| Block Volume | 200 GB | 100 GB (2 × 50 GB) |
| Object Storage | 20 GB | poucos KB (state do Terraform) |

**Custo: R$ 0,00**, desde que você não mude os tamanhos. O projeto tem uma trava (`enforce_always_free`) que faz a pipeline falhar antes de criar qualquer coisa acima do gratuito. Para o que a trava não cobre (algo criado à mão no console, por exemplo), a `budget-stack` cria um **budget de R$ 20** que avisa por e-mail ([passo 6.1](#61-budget-de-custo-r-20)). Fonte dos limites: [Always Free Resources](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm).

Os nós do Kubernetes são containers do [kind](https://kind.sigs.k8s.io/) dentro de uma VM só: assim o lab tem master e workers (e dá para simular node groups e autoscaling) sem passar do limite ARM gratuito. Prefere um nó por VM, instalado com kubeadm? Veja `cluster_mode` em [iac/main-stack/README.md](../iac/main-stack/README.md#dois-modos-cluster_mode).

As VMs ligam às 08:30 e desligam às 18:30 (horário de Brasília) automaticamente.

---

## Passo 1: Conta na Oracle Cloud

1. Cadastre-se em <https://www.oracle.com/cloud/free/>. Pede cartão de crédito só para verificação.
2. **Home region**: escolha com calma, **não dá para trocar depois** e os recursos Always Free só existem nela. Prefira uma região próxima; se depois aparecer `Out of host capacity`, é falta momentânea de máquinas ARM na região (a pipeline tenta de novo sozinha; veja "Problemas comuns").
3. Anote o **identificador da região** (ex.: `sa-saopaulo-1`, `us-ashburn-1`, `sa-vinhedo-1`). Ele aparece no passo 4.

> **Dica:** contas que ficam só no período gratuito podem ter VMs ociosas recuperadas pela Oracle. Fazer upgrade para **Pay As You Go** mantém tudo gratuito dentro dos limites Always Free e evita isso. Com a trava `enforce_always_free`, este projeto não cria nada pago. Antes ou logo depois do upgrade, crie o budget do [passo 6.1](#61-budget-de-custo-r-20): a conta passa a poder cobrar, e ele avisa por e-mail se algum custo aparecer. Contas Pay As You Go também costumam conseguir máquina ARM (A1) com mais facilidade.

---

## Passo 2: Fork no GitHub

1. Neste repositório, clique em **Fork** → **Create fork**.
2. No seu fork, abra a aba **Actions** e clique em **I understand my workflows, go ahead and enable them**. (O GitHub desabilita workflows em forks por segurança.)

Nada do código precisa ser alterado.

---

## Passo 3: IAM — grupo, usuário e política

Faça este passo logado com o **seu usuário administrador** (o que criou a conta). Ao final você terá:

| Item | Nome | Para quê |
| :--- | :--- | :--- |
| Grupo | `TerraformGroup` | recebe as permissões |
| Usuário de automação | `svc_terraform` | é quem o Terraform usa; não faz login no console |
| Política | `TerraformIaCPolicy` | diz o que o grupo pode criar |

**Por que um usuário separado?** Para o Terraform não usar o seu administrador (princípio do menor privilégio). Se a chave vazar, o estrago fica limitado ao que a política permite, e basta apagar a chave desse usuário.

**A ordem importa:** crie o **grupo antes do usuário**. Se você abrir *Create user* primeiro, a lista de grupos mostra só `All Domain Users` e não há onde marcar o `TerraformGroup`.

A OCI usa **Identity Domains**: usuários e grupos ficam **dentro de um domínio** (o `Default`). Não procure "Groups" direto no menu; ele fica dentro do domínio.

**Tags dos três itens.** O grupo, o usuário e a política são criados à mão, então o Terraform não põe tag neles: coloque estas 5 **free-form tags** em cada um, na seção **Tags** da tela de criação (ela vem recolhida, no fim do formulário; clique em **Add tag**, deixe **Namespace** = `None (add a free-form tag)`). Assim eles aparecem junto com o resto do lab nos filtros por tag. Se já criou sem elas, abra o item → aba **Tags** → **Add**.

| Tag key | Tag value |
| :--- | :--- |
| `Project` | `k8s-lab` |
| `Owner` | seu usuário do GitHub (o mesmo da tag `Owner` que o Terraform aplica, passo 3.4) |
| `ManagedBy` | `console` (criado à mão, não pelo Terraform) |
| `Environment` | `lab` |
| `Component` | `iam` |

As tags `Oracle-Tags.CreatedBy` e `Oracle-Tags.CreatedOn` a OCI põe sozinha; não precisa criar.

### 3.1 Grupo `TerraformGroup`

1. Menu ☰ (canto superior esquerdo) → **Identity & Security** → **Domains**.
2. Confira em **Applied filters** que o compartimento é o **raiz** (`<sua-tenancy> (root)`). Em outro compartimento a lista de domínios fica vazia.
3. Clique no domínio **Default** (em conta gratuita, *Domain type* = `Free`).
4. Aba **User management**. Essa aba tem duas seções na mesma página: **Users** em cima e **Groups** embaixo. Role até **Groups** → **Create group**.
5. Preencha:
   - **Name**: `TerraformGroup`
   - **Description**: `Usuarios de automacao do Terraform`
   - Deixe *User can request access* desmarcado.
   - Não marque nenhum usuário ainda (o `svc_terraform` não existe).
   - **Tags**: as 5 da tabela acima.
6. **Create**.

### 3.2 Usuário `svc_terraform`

1. Ainda no domínio **Default** → aba **User management** → seção **Users** (topo da página) → **Create**.
2. Preencha o formulário **Create user**:

| Campo | Valor | Observação |
| :--- | :--- | :--- |
| **First name** | `Service` | |
| **Last name** | `Terraform` | |
| **Use the email address as the username** | **desligado** | vem ligado; desligue para poder escolher o username |
| **Username** | `svc_terraform` | aparece só depois de desligar a opção acima |
| **Email** | um e-mail seu; prefira um **diferente** do e-mail do administrador | no Gmail use um alias: `seunome+svc@gmail.com` chega na mesma caixa e evita confundir os dois usuários |

3. Em **Groups**, digite `Terraform` na busca e marque **TerraformGroup**. (Se ele não aparecer, volte ao 3.1.)
4. Em **Tags** (logo abaixo de Groups), as 5 da tabela do início do passo 3.
5. **Create**.

O que esperar depois:

- A OCI envia um e-mail de **ativação** para o endereço informado. **Não é preciso ativar**: o `svc_terraform` nunca entra no console, ele só usa a **API key** (passo 4).
- A página do usuário tem as abas **Details**, **Groups**, **Integrated applications**, **API keys**, **Auth tokens**, **OAuth 2.0 client credentials**, **SMTP credentials**, **Customer secret keys**, **Database passwords** e **Tags**. Em **Details** fica o **OCID** (botão **Copy**): é o `user_ocid`.
- Confirme na aba **Groups** do usuário que aparece `TerraformGroup`.
- **Recomendado (menor privilégio):** botão **Actions** → **Edit user capabilities**. Todas as opções vêm marcadas. Deixe **só API keys** marcado e desmarque o resto → **Save changes**:

| Capability | Deixar | Por quê |
| :--- | :-: | :--- |
| Local password | ☐ | o usuário não entra no console |
| **API keys** | ☑ | é como o Terraform autentica |
| Auth token | ☐ | usado por Docker/OCIR e Swift; não usamos |
| SMTP credentials | ☐ | envio de e-mail; não usamos |
| Customer secret keys | ☐ | API compatível com S3; o backend do Terraform usa API key |
| OAuth 2.0 client credentials | ☐ | não usamos |
| Database passwords | ☐ | não usamos |

  O mesmo menu **Actions** tem *Reset password* e *Reset factors*, que não são necessários aqui.

### 3.3 Política `TerraformIaCPolicy`

O grupo ainda não pode nada: a permissão vem da política.

1. Menu ☰ → **Identity & Security** → **Policies**.
2. Confira em **Applied filters** que o compartimento é o **raiz** (`<sua-tenancy> (root)`). A política precisa ficar na raiz porque as linhas abaixo usam `in tenancy`. Numa conta nova já existe a `Tenant Admin Policy` (não mexa nela).
3. **Create Policy** e preencha:
   - **Name**: `TerraformIaCPolicy` (só letras, números, `_`, `.` e `-`; **sem espaços**)
   - **Description**: `Pipeline Terraform` (obrigatório)
   - **Compartment**: já vem `<sua-tenancy> (root)`; deixe assim
4. Em **Policy Builder**, ignore *Policy use cases* e *Common policy templates*: clique em **Show manual editor** e cole:

```text
Allow group 'Default'/'TerraformGroup' to read compartments in tenancy
Allow group 'Default'/'TerraformGroup' to manage virtual-network-family in tenancy
Allow group 'Default'/'TerraformGroup' to manage instance-family in tenancy
Allow group 'Default'/'TerraformGroup' to manage volume-family in tenancy
Allow group 'Default'/'TerraformGroup' to manage object-family in tenancy
Allow group 'Default'/'TerraformGroup' to manage resource-schedule-family in tenancy
Allow group 'Default'/'TerraformGroup' to manage compute-capacity-reports in tenancy
Allow group 'Default'/'TerraformGroup' to manage usage-budgets in tenancy
Allow any-user to manage instance-family in tenancy where request.principal.type='resourceschedule'
```

5. Em **Tags** (fim do formulário), as 5 da tabela do início do passo 3.
6. **Create**. Se der erro de sintaxe, confira se o grupo se chama exatamente `TerraformGroup` e o domínio `Default` (maiúsculas contam).

| Linha | Para quê |
| :--- | :--- |
| 1 a 6 | o grupo do Terraform cria rede, VMs, discos, bucket e agendamentos |
| 7 | a pipeline consulta em qual AD há máquina ARM livre antes do `apply` (só leitura, sem custo; `compute-capacity-reports` não faz parte do `instance-family`) |
| 8 | a `budget-stack` cria o budget de custo e os alertas (opcional; sem ela, só essa stack falha) |
| 9 | o **Resource Scheduler** (não um usuário) pode ligar/desligar VMs |

`'Default'/` é o nome do domínio onde está o grupo.

### 3.4 Tags

Em ambiente corporativo todo recurso tem dono, centro de custo e origem. As tags servem para filtrar no console, ratear custo (**Billing & Cost Management** → **Cost Analysis** agrupa por tag) e saber o que é gerenciado pelo Terraform (e não deve ser mexido à mão).

O grupo, o usuário e a política do passo 3 recebem as tags à mão (tabela no início do passo 3). **Tags que o Terraform aplica sozinho** nos recursos que ele cria (freeform tags, não exigem nada criado antes):

| Chave | Valor padrão | Como mudar (GitHub → **Settings** → **Secrets and variables** → **Actions** → aba **Variables**) | Onde |
| :--- | :--- | :--- | :--- |
| `Project` | `k8s-lab` | variable `TAG_PROJECT` | todos |
| `Environment` | `lab` (`lab`/`dev`/`staging`/`prod`) | variable `TAG_ENVIRONMENT` | todos |
| `Owner` | dono do repositório no GitHub | variable `TAG_OWNER` | todos |
| `CostCenter` | `always-free` | variable `TAG_COST_CENTER` | todos |
| `ManagedBy` | `terraform` | fixo | todos |
| `Stack` | `network-stack` / `main-stack` / `remote-backend-stack` | fixo | todos |
| `Repository` | `owner/repo` do GitHub | automático | todos |
| `Component` | `network`, `compute`, `scheduler`, `iam`, `terraform-state` | fixo | por tipo |
| `Role` | `bastion`, `k8s-control-plane`, `k8s-worker` | fixo | VMs e VNICs |
| `Tier` | `public` / `private` | fixo | subnets |
| `Action` | `start` / `stop` | fixo | agendamentos |

Tags extras: variable `TAG_EXTRA` com um JSON, ex.: `{"Team":"sre"}`. Chaves só com letras, números, `_` e `-` (sem espaço nem ponto).

**Tags nos recursos criados à mão** (grupo, usuário e política deste passo 3): o Terraform não os gerencia, então marque-os no console para manter o padrão:

- **Política**: na tela *Create Policy*, seção **Tags** (embaixo do Policy Builder). Numa política já criada: abra-a → aba **Tags** → **Add tags**.
- **Usuário** `svc_terraform`: página do usuário → aba **Tags**.
- **Grupo** `TerraformGroup`: página do grupo → aba **Tags**.

Use **Tag namespace** = *None (add a free-form tag)* e as mesmas chaves: `Project = k8s-lab`, `Environment = lab`, `Owner = <seu usuário>`, `ManagedBy = console`, `Component = iam`.

**Defined tags (opcional, mais rígido):** freeform tags aceitam qualquer valor e erros de digitação viram tags novas. Para padronizar de verdade, a OCI tem *defined tags*, que exigem um namespace criado antes:

1. ☰ → **Governance & Administration** → **Tag Namespaces** → **Create tag namespace** no compartimento raiz. Ex.: nome `Operations`.
2. Dentro dele, **Create tag key definition**: ex.: `CostCenter`. Em *Tag value type* dá para escolher **A list of values** e restringir os valores aceitos.
3. Acrescente à política `TerraformIaCPolicy` (3.3) a linha:

```text
Allow group 'Default'/'TerraformGroup' to use tag-namespaces in tenancy
```

4. No GitHub, crie a variable `TAG_DEFINED` com um JSON, ex.: `{"Operations.CostCenter":"lab"}`.

Sem `TAG_DEFINED`, o Terraform não mexe em defined tags. A OCI aplica sozinha, em contas novas, as tags `Oracle-Tags.CreatedBy` e `Oracle-Tags.CreatedOn` em todo recurso; o código ignora essas duas para o `plan` não ficar mostrando diferença.

---

## Passo 4: API key do `svc_terraform`

A API key é um par de chaves: a **privada** (`.pem`) vai para o secret `OCI_PRIVATE_KEY` da pipeline; a **pública** fica na OCI, ligada ao `svc_terraform`. O Terraform assina cada chamada com a privada.

1. **Identity & Security** → **Domains** → **Default** → **User management** → **Users** → clique em **svc_terraform**.
2. Aba **API keys** → **Add API key**.
3. O painel **Add API key** oferece três opções: **Generate API key pair** (use esta), *Choose public key file* e *Paste a public key* (para quem já tem um par gerado com `openssl`). Com **Generate API key pair** marcado, clique em **Download** ao lado de **Download private key**. Baixa um arquivo `.pem` (o nome traz o usuário e a data).
   - O botão **Add** fica desabilitado até você baixar a chave privada. A OCI não mostra a privada de novo: perdeu, apague a key e gere outra.
   - *Download public key* é opcional (a OCI já guarda a pública).
4. **Add**.
5. Aparece o **Configuration file preview**. Copie o conteúdo para um bloco de notas:

```ini
[DEFAULT]
user=ocid1.user.oc1..aaaa...        → OCI_USER_OCID
fingerprint=12:34:56:...            → OCI_FINGERPRINT
tenancy=ocid1.tenancy.oc1..aaaa...  → OCI_TENANCY_OCID
region=sa-saopaulo-1                → OCI_REGION
key_file=<path to your private keyfile>
```

> Guarde o `.pem` em lugar seguro. Quem tem esse arquivo age como o `svc_terraform` na sua conta. O conteúdo dele vai só no secret `OCI_PRIVATE_KEY` (passo 5.2); nunca faça commit dele (o `.gitignore` já ignora `*.pem`).

Este projeto **não roda Terraform no seu computador**: criar, alterar e destruir é tudo pelo GitHub Actions (passo 6). Por isso não é preciso instalar Terraform nem configurar `~/.oci/config`.

### 4.1 Onde achar cada parâmetro

Perdeu o *Configuration file preview*? Cada valor também está no console:

| Secret do GitHub | Onde achar no console |
| :--- | :--- |
| `OCI_TENANCY_OCID` | página **Tenancy Details** (ícone de perfil, canto superior direito → **Tenancy: \<nome\>**; ou ☰ → **Governance & Administration** → **Account Management** → **Tenancy Details**) → **OCID** → **Copy** |
| `OCI_USER_OCID` | **Identity & Security** → **Domains** → **Default** → **User management** → **Users** → `svc_terraform` → OCID → **Copy** |
| `OCI_FINGERPRINT` | mesmo usuário → aba **API keys** → coluna **Fingerprint** |
| `OCI_REGION` | **Tenancy Details** → **Home region** mostra só o **código de 3 letras** (ex.: `IAD`); converta com a tabela abaixo. Ou ☰ → **Governance & Administration** → **Region Management**, que lista o identificador. Use sempre o **identificador** (ex.: `us-ashburn-1`), nunca o código nem o nome (`US East (Ashburn)`) |
| `OCI_COMPARTMENT_OCID` (opcional) | **Identity & Security** → **Compartments** → clique no compartimento → OCID → **Copy**. Sem ele, a pipeline usa o compartimento raiz (tenancy) |
| `OCI_PRIVATE_KEY` | conteúdo inteiro do `.pem` baixado no item 3 acima |

O *Object storage namespace* (em **Tenancy Details**) não vira secret: a pipeline descobre sozinha.

Código da home region → identificador (as mais comuns):

| Código | Identificador | Nome no console |
| :-: | :--- | :--- |
| `GRU` | `sa-saopaulo-1` | Brazil East (Sao Paulo) |
| `VCP` | `sa-vinhedo-1` | Brazil Southeast (Vinhedo) |
| `IAD` | `us-ashburn-1` | US East (Ashburn) |
| `PHX` | `us-phoenix-1` | US West (Phoenix) |
| `SJC` | `us-sanjose-1` | US West (San Jose) |
| `ORD` | `us-chicago-1` | US Midwest (Chicago) |
| `FRA` | `eu-frankfurt-1` | Germany Central (Frankfurt) |
| `MAD` | `eu-madrid-1` | Spain Central (Madrid) |
| `ORF` | `eu-madrid-3` | Spain Central (Madrid 3), 1 AD só: sem rodízio de AD |

Lista completa: [Regions and Availability Domains](https://docs.oracle.com/en-us/iaas/Content/General/Concepts/regions.htm).

---

## Passo 5: Chave SSH e secrets

### 5.1 Chave SSH (para entrar nas VMs)

No Linux, macOS, WSL **ou** PowerShell do Windows:

```bash
ssh-keygen -t ed25519 -C "oci-lab" -f ~/.ssh/oci_lab
# Enter duas vezes (sem senha) ou defina uma senha
cat ~/.ssh/oci_lab.pub
```

Saída parecida com `ssh-ed25519 AAAAC3Nza... oci-lab`: essa linha é a **chave pública**. A `~/.ssh/oci_lab` (sem `.pub`) é a privada e **nunca** sai do seu computador.

### 5.2 Secrets do GitHub

Cada conta OCI é um **GitHub Environment** com os próprios secrets e variables. Assim o mesmo repositório cuida de mais de uma conta (ex.: uma em Ashburn e outra em Madrid), cada uma com o seu state e a sua fila de execuções.

1. No seu fork: **Settings** → **Environments** → **New environment**, com o nome da conta. Os nomes aceitos são os do campo **account** do Run workflow (`ashburn` e `madrid`; para outros, edite as `options` do input `account` no workflow).
2. Dentro do environment: **Environment secrets** → **Add environment secret**, um por linha da tabela abaixo.
3. Em **Settings** → **Secrets and variables** → **Actions** → aba **Variables** → **New repository variable**: crie `OCI_ACCOUNTS` com as contas prontas, em JSON (ex.: `["ashburn"]` ou `["ashburn","madrid"]`). Push, PR e o agendamento rodam nessas contas; sem ela, só o Run workflow roda.

> **Não deixe secrets da OCI em Repository secrets.** Um secret do repositório vale para todos os environments que não tiverem um com o mesmo nome: se faltar, por exemplo, `OCI_COMPARTMENT_OCID` no environment `madrid`, o de outra conta seria usado. Mantenha todos os secrets abaixo **dentro de cada environment**.

| Secret | Valor | Obrigatório |
| :--- | :--- | :-: |
| `OCI_TENANCY_OCID` | `tenancy=` do passo 4 | sim |
| `OCI_USER_OCID` | `user=` do passo 4 | sim |
| `OCI_FINGERPRINT` | `fingerprint=` do passo 4 | sim |
| `OCI_REGION` | `region=` do passo 4 | sim |
| `OCI_PRIVATE_KEY` | conteúdo **inteiro** do `.pem`, incluindo as linhas `-----BEGIN PRIVATE KEY-----` e `-----END PRIVATE KEY-----` | sim |
| `SSH_PUBLIC_KEY` | a linha do `cat ~/.ssh/oci_lab.pub` (formato `ssh-ed25519 AAAA...`). **Não** é a chave pública da API key do `svc_terraform` (`-----BEGIN PUBLIC KEY-----`): aquela autentica o Terraform na OCI; esta libera o seu SSH nas VMs | sim |
| `OCI_COMPARTMENT_OCID` | OCID de um compartimento; se não criar, usa a raiz | não |
| `BUDGET_ALERT_EMAIL` | e-mail que recebe os alertas do budget (vários: separe por vírgula). Fica só no secret, nunca no repositório | só para a `budget-stack` |

Para copiar o `.pem` inteiro: abra no Bloco de Notas/VS Code, `Ctrl+A`, `Ctrl+C` e cole no secret.

Opcional, aba **Variables** (não são segredo):

> **Atenção:** crie estas como **variables**, não como secrets: em **Environment variables** do environment da conta (vale só para ela) ou em **Settings** → **Secrets and variables** → **Actions** → aba **Variables** (vale para todas as contas; a do environment tem prioridade). A pipeline lê os nomes abaixo só de Variables: salvos como secret, eles são ignorados e valem os padrões (a pipeline avisa no início da execução).

| Variable | Exemplo | Para quê |
| :--- | :--- | :--- |
| `BASTION_ALLOWED_CIDR` | `200.100.50.25/32` | só o seu IP pode fazer SSH no Bastion (descubra o seu IP em <https://ifconfig.me>) |
| `TF_STATE_BUCKET` | `meu-tfstate` | nome do bucket do state (padrão `iac-tfstate-bucket`) |
| `K8S_AD` | `2` | AD dos nós ARM: `1`, `2` ou `3`. Sem ela, é automático: antes de cada tentativa do `apply`, a pipeline consulta qual AD tem máquina ARM livre e usa esse (veja `Out of host capacity` em Problemas comuns) |
| `MASTER_OCPUS` | `1` | OCPUs do `srv-k8s-iad-01` (padrão `2`). Pedir uma VM menor costuma passar antes quando falta capacidade ARM (veja `Out of host capacity` em Problemas comuns) |
| `MASTER_MEMORY` | `6` | memória do `srv-k8s-iad-01` em GB (padrão `12`). Use junto com `MASTER_OCPUS`, na proporção de 6 GB por OCPU |
| `SINGLE_PUBLIC_NODE` | `true` | **uma VM só**: não cria o Bastion; o `srv-k8s-<região>-01` vai para a sub-rede pública com IP público e serve de Bastion, com o A1 inteiro (2 OCPUs / 12 GB). Para regiões **sem** o E2.1.Micro, como `eu-madrid-3`: crie no environment dessa conta. O SSH segue limitado a `BASTION_ALLOWED_CIDR` |
| `BASTION_SHAPE` | `VM.Standard.A1.Flex` | alternativa ao `SINGLE_PUBLIC_NODE`: Bastion separado em ARM, 1 OCPU / 6 GB (`BASTION_OCPUS` / `BASTION_MEMORY`), somando no limite A1 de 2 OCPUs / 12 GB: na mesma conta, use `MASTER_OCPUS` = `1` e `MASTER_MEMORY` = `6` |
| `APPLY_MAX_ATTEMPTS` | `30` | consultas/tentativas do `apply` quando falta capacidade ARM (padrão `330`, até ~5h30 de espera). Normalmente não precisa criar: só para esperar **menos** |
| `APPLY_RETRY_WAIT` | `90` | segundos entre as consultas (padrão `60`). Não use menos de `30`: a OCI pode recusar com `429 TooManyRequests`. Qualquer que seja a combinação, a espera para em 5h30 (o job tem limite de 6 horas) e o `apply` se relança |
| `ARM_CAPACITY_GATE` | `true` | só roda o `apply` da `main-stack` quando o relatório de capacidade aponta um AD livre (padrão `false`: tenta criar a cada consulta, girando entre os ADs, porque o relatório costuma errar para menos) |
| `APPLY_RELAUNCH` | `false` | só para **desligar** o relançamento automático do `apply` da `main-stack` quando a espera por capacidade ARM acaba sem vaga (padrão `true`) |
| `BUDGET_AMOUNT` | `10` | valor mensal do budget da `budget-stack`, na moeda de faturamento da conta (padrão `20`) |
| `TAG_OWNER` | `time-sre` | tag `Owner` (padrão: dono do repositório no GitHub) |
| `TAG_ENVIRONMENT` | `dev` | tag `Environment` (padrão `lab`) |
| `TAG_COST_CENTER` | `cc-1234` | tag `CostCenter` (padrão `always-free`) |
| `TAG_PROJECT` | `k8s-lab` | tag `Project` (padrão `k8s-lab`) |
| `TAG_EXTRA` | `{"Team":"sre"}` | freeform tags extras, em JSON (padrão `{}`) |
| `TAG_DEFINED` | `{"Operations.CostCenter":"lab"}` | defined tags, em JSON; exige o Tag Namespace (passo 3.4) |

---

## Passo 6: Rodar a pipeline

No seu fork: **Actions** → **Terraform OCI (Plan, Apply, Destroy)** → **Run workflow**. O formulário tem 5 campos:

| Campo | Para quê |
| :--- | :--- |
| **Conta OCI** (`account`) | qual conta (environment do passo 5.2) usar: `ashburn` ou `madrid`. Cada conta tem o próprio state e a própria fila, então dá para rodar as duas ao mesmo tempo |
| **Stack (pasta) a executar** (`stack`) | `iac/remote-backend-stack` (bucket do state), `iac/network-stack` (rede) `iac/main-stack` (VMs, Kubernetes, agendamentos) ou `iac/budget-stack` (budget de custo, [passo 6.1](#61-budget-de-custo-r-20)) |
| **Action** (`action`) | `plan` só mostra o que mudaria; `apply` cria/altera de verdade |
| **Destroy** | apaga a `main-stack`, a `network-stack` ou a `budget-stack` (veja "Dia a dia") |
| **confirm** | deixe vazio, exceto no destroy |

Cada stack tem o próprio state: a rede fica separada das VMs, e apagar/recriar o cluster não encosta nela. Rode nesta ordem, **um de cada vez**, esperando cada execução terminar (✅):

| # | Stack | Ação | Tempo | O que acontece |
| :-: | :--- | :--- | :-: | :--- |
| 1 | `iac/remote-backend-stack` | `apply` | 1 min | cria o bucket que guarda o state do Terraform |
| 2 | `iac/network-stack` | `plan` | 1 min | mostra os 9 recursos de rede; nada é criado |
| 3 | `iac/network-stack` | `apply` | 1 min | **cria a rede**: VCN, gateways, rotas, security lists e sub-redes |
| 4 | `iac/main-stack` | `plan` | 1 min | mostra Bastion, a VM do cluster e os agendamentos; nada é criado |
| 5 | `iac/main-stack` | `apply` | 3 min | cria Bastion, a VM do cluster e os agendamentos na rede do passo 3 |

Opcional, a qualquer momento depois da linha 1: o budget de custo da `budget-stack` ([passo 6.1](#61-budget-de-custo-r-20)). Recomendado se a conta for Pay As You Go.

Ao final da linha 5, abra a execução: o **Summary** mostra os outputs (IP do Bastion e comandos prontos).

Depois disso, todo `git push` que altere `iac/**` roda só o **plan** da network-stack e da main-stack, em cada conta listada na variable `OCI_ACCOUNTS` (nunca cria nada sozinho).

**Se não houver nó ARM livre na linha 5**, você não precisa fazer nada: cada execução do `apply` da `main-stack` espera **até ~5h30** por uma vaga, consultando a cada minuto, tentando criar a VM em cada uma (com vaga, termina em minutos). O relatório de capacidade só escolhe o AD: mesmo quando ele diz que não há vaga, a pipeline tenta, porque ele costuma errar para menos. Se a espera acabar sem vaga, a execução falha e o passo **Relançar apply** dispara sozinho um novo `apply` da `main-stack`, que entra na fila e continua tentando, até o nó ser criado. Para parar a sequência, cancele a execução em andamento (**Cancel workflow**) ou crie a variable `APPLY_RELAUNCH` = `false`. O relançamento continua na mesma conta. Além disso, há um **agendamento a cada 30 minutos** (evento `schedule` em **Actions**) que faz o mesmo sem você rodar nada, em cada conta de `OCI_ACCOUNTS`, em paralelo; o GitHub não garante esses disparos (pode atrasar ou pular), então ele é só reserva. Enquanto um `apply` espera, os disparos agendados ficam na fila e o GitHub cancela os repetidos (aparecem como *cancelled* na lista, é normal). O agendamento só age quando o Bastion já existe e a `srv-k8s-iad-01` ainda não: depois que o nó é criado, ou se você destruir a `main-stack`, as execuções agendadas terminam em segundos sem mexer em nada (o passo **[schedule] Nó ARM pendente?** diz o motivo). Quando o nó existir, apague o bloco `schedule:` de `.github/workflows/provisioning-iac-oci.yml`. O GitHub desliga agendamentos de repositórios sem atividade há 60 dias e pode atrasar disparos em horários de pico.

### 6.1 Budget de custo (R$ 20)

> **Moeda:** o budget da OCI não tem campo de moeda; o valor vale na **moeda de faturamento da conta**, definida pelo país do cadastro. Numa conta do Brasil, `20` = R$ 20; numa conta faturada em dólar, US$ 20. Com duas contas em moedas diferentes, crie a variable `BUDGET_AMOUNT` no environment de cada uma.

A `budget-stack` cria um **budget mensal** para a conta inteira, com alertas por e-mail. É a rede de proteção para o que a trava `enforce_always_free` não cobre: um recurso criado à mão no console, um serviço pago ligado sem querer ou um teste esquecido. Faz mais sentido em conta **Pay As You Go**, que pode gerar cobrança; no período gratuito ele só fica de guarda.

| O que cria | Detalhe |
| :--- | :--- |
| Budget `budget-lab-20` | compartment root, monitora a conta inteira, reinicia todo mês |
| Alerta `real-50pct` | gasto **real** chegou a 50% (R$ 10) |
| Alerta `real-100pct` | gasto **real** chegou a 100% (R$ 20) |
| Alerta `previsto-100pct` | a **previsão** do mês passa de R$ 20 (avisa antes de o gasto acontecer) |

O budget **só avisa**: não bloqueia nem desliga nada. Ele não custa nada, recursos Always Free (custo 0) não contam, e ele não depende da rede nem das VMs: continua criado mesmo com a `main-stack` e a `network-stack` destruídas.

**Pré-requisitos:**

1. A linha 8 da política (`manage usage-budgets`, [passo 3.3](#33-política-terraformiacpolicy)).
2. O secret **`BUDGET_ALERT_EMAIL`** com o e-mail que recebe os alertas ([passo 5.2](#52-secrets-do-github)). Para mais de um, separe por vírgula. O e-mail fica só no secret: a variável do Terraform é `sensitive` e não aparece no plan nem nos logs do Actions, que são públicos em repositório público.
3. Opcional: a variable **`BUDGET_AMOUNT`** para outro valor (padrão `20`, na moeda de faturamento da conta).

**Criar:**

| # | Stack | Ação | Tempo | O que acontece |
| :-: | :--- | :--- | :-: | :--- |
| 1 | `iac/budget-stack` | `plan` | 1 min | mostra o budget e os 3 alertas; nada é criado |
| 2 | `iac/budget-stack` | `apply` | 1 min | cria o budget e os alertas |

**Conferir:** ☰ → **Billing & Cost Management** → **Budgets** → `budget-lab-20`. A página mostra o gasto do mês e, em **Alert rules**, os 3 alertas com o seu e-mail. Os dados de custo da OCI atualizam algumas vezes por dia, então um alerta pode chegar horas depois do gasto.

**Recebeu um alerta?** Abra **Billing & Cost Management** → **Cost Analysis**, agrupe por **Service** e depois por tag (`Project`, `Stack`) para achar o que está cobrando. Recurso com a tag `ManagedBy = terraform` veio deste projeto; sem ela, foi criado à mão.

**Mudar o valor:** crie ou altere a variable `BUDGET_AMOUNT` e rode `iac/budget-stack` + `apply` (o budget é atualizado, não recriado). **Apagar:** `iac/budget-stack`, marque **destroy** e digite `iac/budget-stack` em *confirm*.

State próprio no bucket: `budget-stack/terraform.tfstate`. Detalhes técnicos: [iac/budget-stack/README.md](../iac/budget-stack/README.md).

---

## Passo 7: Entrar no cluster

O cluster é criado **sozinho** na VM `srv-k8s-iad-01` logo após o passo 6 (Docker + kind + kubectl + helm). Leva cerca de **10 minutos**.

### 7.1 Acompanhar e testar

Use o comando do output `kubernetes_status_command` (troque pelo IP do seu Bastion):

```bash
# carrega a chave no agente SSH (necessário para o ProxyJump)
eval "$(ssh-agent -s)" && ssh-add ~/.ssh/oci_lab

# log da instalação + nós do cluster
ssh -J opc@<IP_DO_BASTION> opc@10.10.2.11 'sudo tail -n 20 /var/log/k8s-bootstrap.log; kubectl get nodes -o wide'
```

Pronto quando os três nós aparecem `Ready`:

```text
NAME                STATUS   ROLES           AGE   VERSION
lab-control-plane   Ready    control-plane   5m    v1.3x.x
lab-worker          Ready    <none>          5m    v1.3x.x
lab-worker2         Ready    <none>          5m    v1.3x.x
```

Cada "nó" é um container Docker dentro de `srv-k8s-iad-01` (`docker ps` mostra os três). Os workers têm o label `node-group=apps`.

> **Windows (PowerShell):** o `ssh-agent` é um serviço. Rode uma vez como administrador `Get-Service ssh-agent | Set-Service -StartupType Automatic; Start-Service ssh-agent`, depois `ssh-add $HOME\.ssh\oci_lab`.

> **Rede corporativa:** se o SSH ficar parado sem resposta, a sua rede pode bloquear a porta 22. Use outra rede, o Cloud Shell do console da OCI ou um túnel pelo proxy da empresa (`ProxyCommand` no `~/.ssh/config`), se a política permitir.

### 7.2 Usar o kubectl direto na VM

```bash
ssh -J opc@<IP_DO_BASTION> opc@10.10.2.11
kubectl get nodes --show-labels
kubectl create deployment hello --image=nginx --replicas=2
kubectl get pods -o wide
```

### 7.3 Usar o kubectl (ou Freelens) no seu computador

A API do kind é publicada no IP privado da VM (`10.10.2.11:6443`). O túnel pelo Bastion leva essa porta até o seu computador:

```bash
# 1. copie o kubeconfig e aponte para o túnel local
ssh -J opc@<IP_DO_BASTION> opc@10.10.2.11 'cat ~/.kube/config' > ~/.kube/oci-lab.yaml
sed -i 's#https://10.10.2.11:6443#https://127.0.0.1:6443#' ~/.kube/oci-lab.yaml   # no PowerShell: abra o arquivo e troque o endereço à mão

# 2. abra o túnel em um terminal e deixe aberto (output kubectl_tunnel_command)
ssh -N -L 6443:10.10.2.11:6443 opc@<IP_DO_BASTION>

# 3. em outro terminal
KUBECONFIG=~/.kube/oci-lab.yaml kubectl get nodes
```

### 7.4 Próximo passo: autoscaling

KEDA (escala pods) e Karpenter simulado com KWOK (escala nós): [docs/01-keda-karpenter.md](01-keda-karpenter.md).

---

## Dia a dia

| Quero | Como |
| :--- | :--- |
| Mudar horário de liga/desliga | edite `scheduler_start_cron` / `scheduler_stop_cron` em `iac/main-stack/variables.tf`, push, e rode `main-stack` + `apply` |
| Ligar fora do horário | Console → Compute → Instances → Start (ou espere o agendamento) |
| Apagar o cluster (mantém a rede) | Run workflow → `iac/main-stack`, marque **destroy**, digite `iac/main-stack` em *confirm* |
| Apagar também a rede | depois do anterior: `iac/network-stack`, marque **destroy**, digite `iac/network-stack` |
| Recriar o cluster do zero | destroy da `main-stack` e depois `main-stack` + `apply` (a rede continua) |
| Mudar o valor do budget | variable `BUDGET_AMOUNT` (ex.: `10`) e rode `iac/budget-stack` + `apply` |
| Trocar o e-mail dos alertas | atualize o secret `BUDGET_ALERT_EMAIL` e rode `iac/budget-stack` + `apply` |
| Ver quanto a conta gastou no mês | Console → **Billing & Cost Management** → **Budgets** → `budget-lab-20` (ou **Cost Analysis**) |

O bucket do state não é apagado pela pipeline (proteção). Para remover tudo, inclusive ele, veja [`iac/remote-backend-stack/README.md`](../iac/remote-backend-stack/README.md).

---

## Problemas comuns

| Mensagem | Causa e solução |
| :--- | :--- |
| Aviso `Secrets da OCI ainda não configurados` | faltam os secrets do passo 5 |
| `Secret OCI_REGION ausente` | cadastre o `OCI_REGION` (passo 5.2) |
| `401 NotAuthenticated` / `Falha ao autenticar na OCI` | `OCI_USER_OCID`, `OCI_FINGERPRINT` e `OCI_PRIVATE_KEY` não são da mesma API key, ou região errada. Refaça o passo 4 e atualize os 3 secrets |
| `404 NotAuthorizedOrNotFound` | política do passo 3.3 ausente, com erro de digitação ou criada fora do compartimento raiz; ou o usuário não está no `TerraformGroup` |
| `OCI_PRIVATE_KEY não tem cabeçalho PEM` | o secret não tem as linhas `-----BEGIN` / `-----END` |
| `SSH_PUBLIC_KEY deve ser uma chave PÚBLICA` | colou a chave privada, o `.pem` da API ou a chave **pública da API** (`-----BEGIN PUBLIC KEY-----`); use o conteúdo de `~/.ssh/oci_lab.pub` (`ssh-ed25519 ...`) |
| `Bucket ... não existe` | rode antes a linha 1 do passo 6 |
| `Secret BUDGET_ALERT_EMAIL ausente` ou `alert_email vazio ou inválido` | crie o secret `BUDGET_ALERT_EMAIL` com um e-mail válido (vários: separados por vírgula) e rode a `budget-stack` de novo (passo 6.1) |
| `404 NotAuthorizedOrNotFound` só na `budget-stack` | falta na política a linha `manage usage-budgets in tenancy` (passo 3.3) |
| `Out of host capacity` ou `Nenhum AD com capacidade ARM` | falta de máquina ARM (A1) livre naquela hora. Com `K8S_AD` vazia, a pipeline consulta antes a capacidade de cada AD (tabela **Capacidade ARM** no resumo da execução): se algum AD tem máquina livre, o `apply` usa esse AD; se nenhum tem, ela **tenta criar mesmo assim**, girando entre os ADs, porque o relatório é só uma estimativa e costuma dizer "sem vaga" quando um pedido real passaria (padrão: a cada 1 min, até ~5h30). Para só esperar, sem tentar, crie a variable `ARM_CAPACITY_GATE` = `true`. A consulta não cria nada nem gera custo, e não considera os limites Always Free da conta. Se o log mostrar `Não foi possível consultar a capacidade ARM (404 NotAuthorizedOrNotFound)`, falta na política a linha `manage compute-capacity-reports` (passo 3.3); enquanto isso, a pipeline volta a girar entre os ADs a cada tentativa. Se ainda falhar: rode o `apply` de novo (ele cria só o que faltou); ao esgotar a espera, a pipeline dispara sozinha um novo `apply`, e o agendamento a cada 30 minutos também tenta (passo 6). Rodar só o `plan` em outros horários mostra na tabela se algum AD ficou livre. Outro macete é pedir uma VM menor: crie as variables `MASTER_OCPUS` = `1` e `MASTER_MEMORY` = `6`, que cabem em mais servidores; depois de criada, apague as duas e rode o `apply` para voltar a 2 OCPUs / 12 GB (a VM reinicia, e o aumento também depende de capacidade livre). O kind com 3 nós fica apertado em 6 GB. O mais eficaz é o upgrade para **Pay As You Go** (veja a dica do passo 1) |
| `404-NotAuthorizedOrNotFound` no `srv_bst_01` (só o Bastion), ou `O shape ... do Bastion não existe` | a região não tem o `VM.Standard.E2.1.Micro` (ex.: `eu-madrid-3`). No environment da conta, crie `SINGLE_PUBLIC_NODE` = `true` (uma VM só, que serve de Bastion) e rode o `apply` de novo |
| `Acima do Always Free` | alguém aumentou OCPU/RAM/workers além do gratuito |
| `Permission denied (publickey)` no SSH | a chave privada usada não é par do `SSH_PUBLIC_KEY`, ou faltou o `ssh-add` |
| Nó `NotReady` depois de 15 min | veja o log: `sudo cat /var/log/k8s-bootstrap.log` no nó |
| VMs não ligam/desligam no horário | falta a última linha da política do passo 3.3 |
