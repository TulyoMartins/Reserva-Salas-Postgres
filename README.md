# Sistema de Reserva de Salas e Laboratórios (PostgreSQL)

Aplicação CLI em Python desenvolvida para a disciplina de Banco de Dados I. Toda a integridade declarativa e as regras de negócio estão encapsuladas diretamente no PostgreSQL através de PL/pgSQL, Triggers e Constraints avançadas.

##  Tecnologias

- **PostgreSQL 16** (rodando no Docker)
- **PL/pgSQL**
- **Python 3.10+** com psycopg 3 (SQL escrito à mão, sem ORM)

##  Como funciona

O projeto tem **duas partes**:

1. **O banco de dados (PostgreSQL)**, onde ficam **todas as regras**: conflito de horário, limite de reservas, capacidade da sala, auditoria e permissões.
2. **A aplicação (Python)**, que é só uma **"casca"**: mostra um menu, envia o que o usuário digitou para o banco e exibe a resposta. Ela **não valida nada**.

```mermaid
flowchart LR
    U["Usuário<br/>(menu no terminal)"] --> A["app/main.py<br/>(Python)"]
    A -- "CALL pr_criar_reserva(...)<br/>CALL pr_cancelar_reserva(...)" --> P["Procedures"]
    A -- "SELECT" --> V["Views<br/>v_agenda_dia<br/>mv_ocupacao_mensal"]
    P --> T["Tabela reserva"]
    T -- "triggers" --> R["Regras:<br/>limite de 3 reservas<br/>capacidade da sala<br/>auditoria em log_reserva"]
    T -- "EXCLUDE USING gist" --> C["Bloqueia horário<br/>sobreposto"]
    V --> T
```

**Exemplo: o que acontece ao criar uma reserva**

1. O usuário escolhe a opção **2** no menu e digita sala, usuário, horário e participantes.
2. O Python executa `CALL pr_criar_reserva(...)` conectado como `app_reservas`, um usuário do banco **sem acesso às tabelas**.
3. A procedure valida os dados (fim depois do início, mínimo de 30 minutos, data futura, sala e usuário existentes) e faz o `INSERT`.
4. Antes de gravar, os **triggers** conferem o limite de 3 reservas e a capacidade da sala. A constraint **`EXCLUDE`** confere se o horário está livre.
5. Se tudo passar, o trigger de **auditoria** registra a operação em `log_reserva` e o Python dá `COMMIT`.
6. Se qualquer regra falhar, o banco devolve uma mensagem (`RAISE EXCEPTION`), o Python dá `ROLLBACK` e **apenas mostra a mensagem** ao usuário.

##  Passo a passo para rodar (do zero)

### 1. Instale os programas necessários (só na primeira vez)

| Programa | Para quê | Download |
|---|---|---|
| **Docker Desktop** | Roda o PostgreSQL sem precisar instalá-lo | https://www.docker.com/products/docker-desktop/ |
| **Python 3.10+** | Roda a aplicação | https://www.python.org/downloads/ (no Windows, marque *"Add Python to PATH"*) |
| **Git** | Baixa o projeto | https://git-scm.com/downloads |

### 2. Baixe o projeto

```bash
git clone https://github.com/TulyoMartins/Reserva-Salas-Postgres.git
cd Reserva-Salas-Postgres
```

Se já tiver baixado antes, só atualize: `git pull`.

### 3. Abra o Docker Desktop

Abra o programa **Docker Desktop** e espere aparecer *"Engine running"*. Ele precisa ficar aberto enquanto você usa o projeto.

### 4. Crie e popule o banco de dados

Dentro da pasta do projeto:

```bash
docker compose up -d
```

Na **primeira vez**, esse comando:
- baixa o PostgreSQL 16;
- cria o banco e executa automaticamente os scripts `database/01` a `07`: tabelas, triggers, views, carga de dados, consultas, permissões e índices.

Leva cerca de **20 segundos**. Para acompanhar:

```bash
docker compose logs -f db
```

Quando aparecer `PostgreSQL init process complete; ready for start up.` e depois `database system is ready to accept connections`, o banco está pronto. Aperte `Ctrl+C` para sair dos logs; o banco continua rodando.

### 5. Instale a dependência do Python (só na primeira vez)

```bash
pip install -r app/requirements.txt
```

### 6. Execute a aplicação

```bash
python app/main.py
```

> No Windows, se `python` não funcionar, use `py app/main.py`.

Vai aparecer o menu:

```
==================================
 SISTEMA DE RESERVA DE SALAS (BD1)
==================================
1. Listar agenda de uma sala no dia
2. Criar reserva
3. Cancelar reserva
4. Relatorio de ocupacao mensal
5. Sair
Escolha uma opcao:
```

Veja abaixo, em **[Usando a aplicação](#usando-a-aplicação)** e no **[Roteiro sugerido para a demonstração](#roteiro-sugerido-para-a-demonstração)**, o que digitar em cada opção.

### Comandos do dia a dia

| Quero... | Comando |
|---|---|
| Ligar o banco (depois de reiniciar o PC) | `docker compose up -d` |
| Desligar o banco (os dados ficam salvos) | `docker compose down` |
| **Apagar tudo e recriar do zero** (volta aos dados originais) | `docker compose down -v` e depois `docker compose up -d` |
| Abrir o terminal SQL como administrador | `docker compose exec db psql -U postgres` |
| Abrir o terminal SQL como a aplicação | `docker compose exec db psql -U app_reservas -d postgres` |

> **Dica para a apresentação:** recrie o banco do zero antes de apresentar (`docker compose down -v` e `docker compose up -d`), para começar com os dados limpos.

### Problemas comuns

| Erro | Causa | Solução |
|---|---|---|
| `failed to connect to the docker API` / `cannot find the file specified` | Docker Desktop fechado | Abra o Docker Desktop e espere *"Engine running"* |
| `Erro ao conectar ao Banco de Dados ... connection refused` | Banco ainda iniciando ou desligado | Espere alguns segundos ou rode `docker compose up -d` |
| `port is already allocated` / porta 5432 em uso | Já existe outro PostgreSQL instalado no PC | Feche o outro PostgreSQL, ou troque `"5432:5432"` por `"5433:5432"` no `docker-compose.yml` e `localhost:5432` por `localhost:5433` no `DB_URI` de `app/main.py` |
| `ModuleNotFoundError: No module named 'psycopg'` | Dependência não instalada | `pip install -r app/requirements.txt` |
| `Não é permitido criar reservas no passado` | A data digitada já passou | Use uma data futura, por exemplo `2030-03-10 14:00:00` |

### Alternativa: sem Docker (PostgreSQL instalado no PC)

Com um PostgreSQL 15+ instalado e o banco `postgres` **vazio**, rode os scripts na ordem:

```bash
psql -U postgres -f database/01_schema.sql
psql -U postgres -f database/02_functions_triggers.sql
psql -U postgres -f database/03_views.sql
psql -U postgres -f database/04_seed_data.sql
psql -U postgres -f database/05_analytics.sql
psql -U postgres -f database/06_security.sql
psql -U postgres -f database/07_indexes_explain.sql
```

Depois, siga os passos 5 e 6. Se a porta ou o banco forem diferentes, ajuste `DB_URI` em `app/main.py` ou defina a variável de ambiente `DB_URI`.

##  Referências no projeto

Os dados de exemplo homenageiam **Flamengo**, **Naruto** e **Dragon Ball**:

| ID | Usuário | Tipo | | ID | Sala | Capacidade |
|---|---|---|---|---|---|---|
| 1 | Naruto Uzumaki | ALUNO | | 1 | Sala Maracanã 🔴⚫ | 59 (a maior, como o estádio) |
| 2 | Sasuke Uchiha | ALUNO | | 2 | Sala Gávea 🔴⚫ | 40 |
| 3 | Sakura Haruno | ALUNO | | 3 | Sala Ninho do Urubu 🔴⚫ | 30 |
| 4 | Kakashi Hatake | PROFESSOR (o sensei) | | 4 | Sala Konoha 🍥 | 35 |
| 5 | Iruka Umino | PROFESSOR | | 5 | Laboratório Hokage 🍥 | 20 |
| 6 | Tsunade Senju | ADMIN (a Hokage) | | 6 | Sala Akatsuki 🍥 | 10 (os 10 membros da Akatsuki) |
| 7 | Son Goku | ALUNO | | 7 | Sala Kame House 🐉 | 15 |
| 8 | Vegeta | ALUNO | | 8 | Sala Capsule Corp 🐉 | 45 |
| 9 | Son Gohan | ALUNO | | 9 | Sala Namekusei 🐉 | 25 |
| 10 | Mestre Kame | PROFESSOR | | 10 | Laboratório Câmara do Tempo 🐉 | **2** (na Sala do Espírito e do Tempo só entram 2) |
| 11 | Piccolo | PROFESSOR | | | | |
| 12 | Bulma | ADMIN (dona da Capsule Corp) | | | | |

- O recurso **Telão Rubro-Negro** fica nas salas do Flamengo, "para apresentações e para os jogos do Mengão".
- Os demais usuários (13 a 1000) e salas (11 a 50) são gerados com `generate_series` e `random()`.
- A **Câmara do Tempo** com capacidade 2 é ótima para demonstrar o trigger de capacidade: Goku, Vegeta e Gohan não cabem juntos.

##  Destaques do Projeto

- **Normalização**: modelo na Terceira Forma Normal (3FN). DER conceitual, lógico e justificativa em [`docs/modelagem.md`](docs/modelagem.md).
- **Sem conflito de horário**: `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&)` impede reservas sobrepostas no próprio banco.
- **Triggers**: auditoria automática (`log_reserva`), limite de 3 reservas ativas futuras por usuário e validação da capacidade da sala.
- **Functions/Procedures**: `pr_criar_reserva`, `pr_cancelar_reserva`, `taxa_ocupacao(sala, mes)` e `pr_atualizar_ocupacao` (refresh da materialized view), com mensagens via `RAISE EXCEPTION`.
- **Segurança (RBAC)**: a role `app_reservas` só tem `EXECUTE` nas procedures/functions e `SELECT` nas views, sem acesso direto às tabelas (procedures `SECURITY DEFINER`).
- **Evidências**: saídas reais de `EXPLAIN ANALYZE`, concorrência com duas sessões e consultas analíticas em [`docs/evidencias.md`](docs/evidencias.md).

##  Estrutura

| Arquivo | Conteúdo |
|---|---|
| `docker-compose.yml` | Sobe o PostgreSQL 16 e executa os scripts automaticamente |
| `database/01_schema.sql` | Tabelas, DOMAIN, ENUMs, constraints e `EXCLUDE USING gist` |
| `database/02_functions_triggers.sql` | Triggers e functions/procedures |
| `database/03_views.sql` | `v_agenda_dia`, `v_reservas_usuario` e `mv_ocupacao_mensal` |
| `database/04_seed_data.sql` | Carga: 1.000 usuários (com personagens de Naruto e Dragon Ball), 50 salas (com salas temáticas do Flamengo, Naruto e Dragon Ball), recursos e 12.000 reservas |
| `database/05_analytics.sql` | 5 consultas analíticas com INNER/LEFT JOIN (window function, CTE com subconsulta, GROUP BY/HAVING, ROLLUP) |
| `database/06_security.sql` | Role `app_reservas` e permissões |
| `database/07_indexes_explain.sql` | 2 índices com `EXPLAIN ANALYZE` antes/depois |
| `docs/modelagem.md` | DER conceitual e lógico, 3FN e justificativa dos `ON DELETE` |
| `docs/roteiro_concorrencia.sql` | Roteiro da demonstração com duas sessões |
| `docs/evidencias.md` | Resultados reais das execuções |
| `app/main.py` | Aplicação CLI (só chama views e procedures) |

##  Usando a aplicação

O menu tem as 4 funcionalidades pedidas no enunciado. A aplicação **não valida nenhuma regra**: ela só envia os dados ao banco e mostra a mensagem que o PostgreSQL devolver.

| Opção | O que pede | O que faz no banco |
|---|---|---|
| **1. Listar agenda** | data (`AAAA-MM-DD`) e ID da sala | `SELECT` na view `v_agenda_dia` |
| **2. Criar reserva** | ID da sala, ID do usuário, início, fim (`AAAA-MM-DD HH:MM:SS`) e **quantidade de participantes** | `CALL pr_criar_reserva(...)` |
| **3. Cancelar reserva** | ID da reserva e ID do usuário (dono) | `CALL pr_cancelar_reserva(...)` |
| **4. Relatório mensal** | nada | `CALL pr_atualizar_ocupacao()` + `SELECT` na `mv_ocupacao_mensal` com `taxa_ocupacao(sala, mes)` |

> Os dados de carga vão de jan/2025 a mai/2026 (já no passado). Para **criar** reservas use uma data **futura**, por exemplo `2030-03-10 14:00:00`.
> IDs válidos: salas de **1 a 50**, usuários de **1 a 1000**. Os personagens e as salas temáticas têm os primeiros IDs (veja [Referências no projeto](#referências-no-projeto)).

##  Roteiro sugerido para a demonstração

| # | Ação no menu | Dados | Resultado esperado |
|---|---|---|---|
| 1 | 2 – Criar | sala **1** (Maracanã), usuário **1** (Naruto), `2030-03-10 14:00:00` a `2030-03-10 15:00:00`, 30 pessoas | `Sucesso: Reserva criada com sucesso!` |
| 2 | 1 – Agenda | `2030-03-10`, sala 1 | Mostra a reserva do Naruto (**anote o número da reserva**, ex.: `#12001`) |
| 3 | 2 – Criar | sala 1, usuário **2** (Sasuke), `2030-03-10 14:30:00` a `2030-03-10 15:30:00`, 20 pessoas | `Conflito de horário: já existe uma reserva em "Sala Maracanã" de 10/03/2030 14:00 até 15:00.` |
| 4 | 2 – Criar | sala 1, usuário 2 (Sasuke), `2030-03-10 15:00:00` a `2030-03-10 16:00:00`, 20 pessoas | Aceita: o intervalo é `[)`, então 15:00 não conflita |
| 5 | 2 – Criar | sala **10** (Câmara do Tempo), usuário **7** (Goku), `2030-03-10 14:00:00` a `15:00:00`, **3 pessoas** | `Capacidade excedida: "Laboratório Câmara do Tempo" comporta 2 pessoas...` (só entram 2, como no anime) |
| 6 | 2 – Criar | sala **7** (Kame House), usuário **10** (Mestre Kame), `14:00:00` a `14:10:00`, 2 pessoas | `A reserva deve ter duração mínima de 30 minutos.` |
| 7 | 2 – Criar | 4 reservas futuras para o usuário **8** (Vegeta), em dias diferentes | A 4ª é bloqueada: `Limite atingido: o usuário "Vegeta" (ID 8) já possui 3 reservas ativas futuras.` |
| 8 | 3 – Cancelar | reserva do passo 1, usuário **2** (Sasuke tentando cancelar a reserva do Naruto) | `Usuário não tem permissão para cancelar esta reserva.` |
| 9 | 3 – Cancelar | reserva do passo 1, usuário 1 (Naruto) | `Sucesso: Reserva cancelada!` |
| 10 | 4 – Relatório | — | Ocupação por sala/mês, incluindo as reservas novas |

> Os números das reservas pulam às vezes (ex.: `#12001`, depois `#12003`): quando uma reserva é recusada, o valor da sequência (`SERIAL`) já foi consumido e não volta. Isso é normal no PostgreSQL.

A demonstração de **concorrência** (duas sessões ao mesmo tempo) é feita no `psql`, seguindo [`docs/roteiro_concorrencia.sql`](docs/roteiro_concorrencia.sql).

##  Decisões de implementação (explicação para a avaliação)

### 1. Por que as procedures são `SECURITY DEFINER`?
O enunciado exige que a role `app_reservas` **não tenha acesso às tabelas**, apenas `EXECUTE` nas procedures e `SELECT` nas views. Mas criar uma reserva precisa fazer `INSERT` em `reserva` (e o trigger grava em `log_reserva`).

- Uma procedure normal (`SECURITY INVOKER`) roda com as permissões de **quem chama**, então daria `permission denied`.
- Com `SECURITY DEFINER` ela roda com as permissões de **quem a criou** (o `postgres`). Assim a aplicação **só consegue alterar dados passando pelas regras da procedure**, nunca diretamente.
- `SET search_path = public` é uma boa prática de segurança: impede que alguém crie um objeto com o mesmo nome em outro schema e "engane" a procedure.

### 2. Por que o `COMMIT` fica na aplicação e não dentro da procedure?
O PostgreSQL **não permite** `COMMIT`/`ROLLBACK` dentro de uma procedure quando:
- ela é `SECURITY DEFINER`;
- o comando está dentro de um bloco `BEGIN ... EXCEPTION`;
- o `CALL` é executado dentro de uma transação já aberta (o psycopg sempre abre uma).

Por isso a procedure apenas **valida e insere**, e a aplicação controla a transação:

```python
cur.execute("CALL pr_criar_reserva(...)")
conn.commit()      # deu certo: confirma
# em caso de erro:
conn.rollback()    # desfaz tudo
```

A reserva continua **atômica**: ou a procedure inteira dá certo (validações + `INSERT` + log de auditoria) e é confirmada, ou qualquer erro desfaz tudo.

### 3. Como o banco impede horários sobrepostos?
```sql
CONSTRAINT sem_conflito_horario EXCLUDE USING gist (
    sala_id WITH =,      -- mesma sala
    periodo WITH &&      -- períodos que se sobrepõem
) WHERE (status = 'ATIVA')
```
- `periodo` é um `TSTZRANGE` (intervalo de data/hora). O operador `&&` significa "se sobrepõe".
- A regra diz: **não podem existir duas linhas com a mesma sala E períodos sobrepostos**, considerando só reservas ativas (uma reserva cancelada libera o horário).
- `btree_gist` é a extensão que permite usar `=` em `INT` dentro de um índice GiST.
- O intervalo é `[)` (fechado no início, aberto no fim): uma reserva até 15:00 não conflita com outra que começa às 15:00.
- Em concorrência, a segunda transação **espera** a primeira terminar antes de decidir (ver [`docs/evidencias.md`](docs/evidencias.md)).
- Quem **bloqueia** o conflito é a constraint. A procedure só **captura** o erro dela (`EXCEPTION WHEN exclusion_violation`) e devolve uma mensagem clara com `RAISE EXCEPTION`, informando a sala e o horário já ocupado. Assim a aplicação apenas repassa a mensagem, como o enunciado pede.

### 4. Os triggers

| Trigger | Quando | O que faz |
|---|---|---|
| `trg_auditoria_reserva` | `AFTER INSERT OR UPDATE OR DELETE` | Grava em `log_reserva` a operação, o usuário (`SESSION_USER`) e os dados antigos/novos em JSONB. O cancelamento é um `UPDATE` de status, então também fica registrado. |
| `trg_validar_limite_reservas` | `BEFORE INSERT` | Conta as reservas **ativas e futuras** do usuário; se já tiver 3, dá `RAISE EXCEPTION` e o `INSERT` não acontece. |
| `trg_validar_capacidade` | `BEFORE INSERT OR UPDATE` | Compara `qtd_participantes` com a `capacidade` da sala; se passar, dá `RAISE EXCEPTION`. |

- **`BEFORE`** é usado para validar: o erro acontece antes de gravar.
- **`AFTER`** é usado na auditoria: só registra o que de fato foi gravado.
- `SESSION_USER` (e não `CURRENT_USER`) porque, dentro de uma procedure `SECURITY DEFINER`, o `CURRENT_USER` seria sempre `postgres`. O `SESSION_USER` é quem realmente conectou (`app_reservas`).

### 5. A function `taxa_ocupacao(sala, mes)`
```sql
SELECT taxa_ocupacao(1, '2025-06');   -- retorna o percentual, ex.: 1.62
```
- **Fórmula:** horas reservadas (ativas) no mês ÷ total de horas do mês × 100.
- Usa a interseção de intervalos (`periodo * tstzrange(inicio_mes, fim_mes)`): uma reserva que atravessa a virada do mês conta **só a parte que cai dentro do mês**.
- Valida a sala e o formato do mês (`AAAA-MM`) com `RAISE EXCEPTION`.

### 6. A materialized view `mv_ocupacao_mensal`
Uma materialized view guarda o resultado **em disco** (consulta rápida), mas **não se atualiza sozinha**. Por isso:
- o script de carga executa `REFRESH MATERIALIZED VIEW` no final;
- a opção 4 da aplicação chama `pr_atualizar_ocupacao()` antes de exibir o relatório.

### 7. Mensagens de erro
Todas as regras de negócio usam `RAISE EXCEPTION` com mensagens em português. A aplicação **apenas repassa** a mensagem ao usuário:

| Situação | Quem bloqueia | Mensagem |
|---|---|---|
| Horário ocupado | constraint `EXCLUDE` (a procedure captura o erro e gera a mensagem) | `Conflito de horário: já existe uma reserva em "..." de ... até ...` |
| Fim antes do início / menos de 30 min / data no passado | `pr_criar_reserva` | Mensagem específica para cada caso |
| Sala ou usuário inexistente | `pr_criar_reserva` | `Sala ID X não encontrada.` |
| Mais de 3 reservas futuras | trigger | `Limite atingido: ...` |
| Capacidade excedida | trigger | `Capacidade excedida: ...` |
| Cancelar reserva de outro usuário / já cancelada | `pr_cancelar_reserva` | Mensagem específica para cada caso |

##  Prints para a entrega

O enunciado pede prints do `EXPLAIN ANALYZE` e da demonstração de concorrência. As saídas reais já estão em [`docs/evidencias.md`](docs/evidencias.md). Para tirar os prints na sua máquina:

1. **EXPLAIN:** recrie o banco (`docker compose down -v` e `docker compose up -d`) e veja a saída do script 07 com `docker compose logs db`, ou rode o script manualmente no `psql`.
2. **Concorrência:** abra dois terminais com `docker compose exec db psql -U app_reservas -d postgres` e siga [`docs/roteiro_concorrencia.sql`](docs/roteiro_concorrencia.sql).
