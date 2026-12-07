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
