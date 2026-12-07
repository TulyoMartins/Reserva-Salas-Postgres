# Sistema de Reserva de Salas e Laboratórios (PostgreSQL)

Aplicação CLI em Python desenvolvida para a disciplina de Banco de Dados I. Toda a integridade declarativa e as regras de negócio estão encapsuladas diretamente no PostgreSQL através de PL/pgSQL, Triggers e Constraints avançadas.

##  Tecnologias

- **PostgreSQL 15+**

- **PL/pgSQL**

- **Python 3.10+** (psycopg 3 sem ORM)

##  Destaques do Projeto

- **Normalização**: Modelo em Terceira Forma Normal (3FN). DER conceitual, lógico e justificativa em [`docs/modelagem.md`](docs/modelagem.md).

- **Sem Conflito de Horário**: Utilização de `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&)` para evitar reservas sobrepostas via motor do banco.

- **Triggers**: auditoria automática (`log_reserva`), limite de 3 reservas ativas futuras por usuário e validação da capacidade da sala.

- **Functions/Procedures**: `pr_criar_reserva`, `pr_cancelar_reserva`, `taxa_ocupacao(sala, mes)` e `pr_atualizar_ocupacao` (refresh da materialized view), com mensagens via `RAISE EXCEPTION`.

- **Segurança RBAC**: role `app_reservas` só tem `EXECUTE` nas procedures/functions e `SELECT` nas views, sem acesso direto às tabelas (procedures `SECURITY DEFINER`).

- **Evidências**: saídas reais de `EXPLAIN ANALYZE`, concorrência com duas sessões e consultas analíticas em [`docs/evidencias.md`](docs/evidencias.md).

##  Estrutura

| Arquivo | Conteúdo |
|---|---|
| `database/01_schema.sql` | Tabelas, DOMAIN, ENUMs, constraints e `EXCLUDE USING gist` |
| `database/02_functions_triggers.sql` | Triggers e functions/procedures |
| `database/03_views.sql` | `v_agenda_dia`, `v_reservas_usuario` e `mv_ocupacao_mensal` |
| `database/04_seed_data.sql` | Carga: 1.000 usuários, 50 salas, recursos e 12.000 reservas |
| `database/05_analytics.sql` | 5 consultas analíticas (window function, CTE, HAVING, ROLLUP, subconsulta) |
| `database/06_security.sql` | Role `app_reservas` e permissões |
| `database/07_indexes_explain.sql` | 2 índices com `EXPLAIN ANALYZE` antes/depois |
| `docs/modelagem.md` | DER conceitual e lógico, 3FN e justificativa dos `ON DELETE` |
| `docs/roteiro_concorrencia.sql` | Roteiro da demonstração com duas sessões |
| `docs/evidencias.md` | Resultados reais das execuções |
| `app/main.py` | Aplicação CLI (só chama views e procedures) |

##  Como Executar

### Opção A: Docker (recomendado)

```bash
docker compose up -d          # cria o banco e roda os scripts 01 a 07 automaticamente
docker compose logs -f db     # acompanhe até aparecer "ready to accept connections"
```

Para recriar o banco do zero: `docker compose down -v` e depois `docker compose up -d`.

Para abrir um terminal SQL (ex.: roteiro de concorrência):

```bash
docker compose exec db psql -U postgres                 # como administrador
docker compose exec db psql -U app_reservas -d postgres # como a aplicação
```

### Opção B: PostgreSQL instalado localmente

Rode os scripts na ordem, com um banco **vazio**:

```bash
psql -U postgres -f database/01_schema.sql
psql -U postgres -f database/02_functions_triggers.sql
psql -U postgres -f database/03_views.sql
psql -U postgres -f database/04_seed_data.sql
psql -U postgres -f database/05_analytics.sql
psql -U postgres -f database/06_security.sql
psql -U postgres -f database/07_indexes_explain.sql
```

### Executar a aplicação

```bash
pip install -r app/requirements.txt
python app/main.py
```

> Se a porta ou o banco do seu PostgreSQL forem diferentes, ajuste `DB_URI` em `app/main.py` ou defina a variável de ambiente `DB_URI`.

##  Usando a aplicação

O menu tem as 4 funcionalidades pedidas no enunciado. A aplicação **não valida nenhuma regra**: ela só envia os dados ao banco e mostra a mensagem que o PostgreSQL devolver.

| Opção | O que pede | O que faz no banco |
|---|---|---|
| **1. Listar agenda** | data (`AAAA-MM-DD`) e ID da sala | `SELECT` na view `v_agenda_dia` |
| **2. Criar reserva** | ID da sala, ID do usuário, início, fim (`AAAA-MM-DD HH:MM:SS`) e **quantidade de participantes** | `CALL pr_criar_reserva(...)` |
| **3. Cancelar reserva** | ID da reserva e ID do usuário (dono) | `CALL pr_cancelar_reserva(...)` |
| **4. Relatório mensal** | nada | `CALL pr_atualizar_ocupacao()` + `SELECT` na `mv_ocupacao_mensal` com `taxa_ocupacao(sala, mes)` |

> Os dados de carga vão de jan/2025 a mai/2026 (já no passado). Para **criar** reservas use uma data **futura**, por exemplo `2030-03-10 14:00:00`.
> IDs válidos: salas de **1 a 50**, usuários de **1 a 1000**.

##  Roteiro sugerido para a demonstração

| # | Ação no menu | Dados | Resultado esperado |
|---|---|---|---|
| 1 | 2 – Criar | sala 1, usuário 10, `2030-03-10 14:00:00` a `2030-03-10 15:00:00`, 5 pessoas | `Sucesso: Reserva criada com sucesso!` |
| 2 | 1 – Agenda | `2030-03-10`, sala 1 | Mostra a reserva do passo 1 (anote o número da reserva) |
| 3 | 2 – Criar | sala 1, usuário 20, `14:30:00` a `15:30:00`, 5 pessoas | **Conflito de horário** (constraint `EXCLUDE`) |
| 4 | 2 – Criar | sala 1, usuário 20, `15:00:00` a `16:00:00`, 5 pessoas | Aceita: o intervalo é `[)`, então 15:00 não conflita |
| 5 | 2 – Criar | sala 2, usuário 30, mesmo dia, **500 pessoas** | **Capacidade excedida** (trigger) |
| 6 | 2 – Criar | sala 3, usuário 30, `14:00:00` a `14:10:00`, 2 pessoas | **Duração mínima de 30 minutos** (procedure) |
| 7 | 2 – Criar | 4 reservas futuras para o **mesmo usuário** (dias diferentes) | A 4ª é bloqueada: **limite de 3 reservas** (trigger) |
| 8 | 3 – Cancelar | reserva do passo 1, usuário **20** | **Usuário não tem permissão** (só o dono cancela) |
| 9 | 3 – Cancelar | reserva do passo 1, usuário 10 | `Sucesso: Reserva cancelada!` |
| 10 | 4 – Relatório | — | Ocupação por sala/mês, incluindo as reservas novas |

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
| Horário ocupado | constraint `EXCLUDE` | Conflito de horário |
| Fim antes do início / menos de 30 min / data no passado | `pr_criar_reserva` | Mensagem específica para cada caso |
| Sala ou usuário inexistente | `pr_criar_reserva` | `Sala ID X não encontrada.` |
| Mais de 3 reservas futuras | trigger | `Limite atingido: ...` |
| Capacidade excedida | trigger | `Capacidade excedida: ...` |
| Cancelar reserva de outro usuário / já cancelada | `pr_cancelar_reserva` | Mensagem específica para cada caso |

##  Prints para a entrega

O enunciado pede prints do `EXPLAIN ANALYZE` e da demonstração de concorrência. As saídas reais já estão em [`docs/evidencias.md`](docs/evidencias.md). Para tirar os prints na sua máquina:

1. **EXPLAIN:** recrie o banco (`docker compose down -v` e `docker compose up -d`) e veja a saída do script 07 com `docker compose logs db`, ou rode o script manualmente no `psql`.
2. **Concorrência:** abra dois terminais com `docker compose exec db psql -U app_reservas -d postgres` e siga [`docs/roteiro_concorrencia.sql`](docs/roteiro_concorrencia.sql).
