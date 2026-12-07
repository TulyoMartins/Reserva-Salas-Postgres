# Modelagem do Banco de Dados

## 1. DER Conceitual

Entidades e relacionamentos, sem detalhes de implementação.

```mermaid
erDiagram
    USUARIO ||--o{ RESERVA : "faz"
    SALA ||--o{ RESERVA : "é reservada em"
    SALA }o--o{ RECURSO : "possui"
    RESERVA ||--o{ LOG_RESERVA : "é auditada em"
```

- **Usuário** faz zero ou muitas **reservas**; cada reserva pertence a um único usuário (1:N).
- **Sala** recebe zero ou muitas **reservas**; cada reserva é de uma única sala (1:N).
- **Sala** possui vários **recursos** e um recurso pode estar em várias salas (N:N), com o atributo *quantidade* no relacionamento.
- Cada alteração de uma **reserva** gera um registro de **log** (1:N).

## 2. DER Lógico

Tabelas, tipos, chaves e restrições como implementadas em `database/01_schema.sql`.

```mermaid
erDiagram
    usuario {
        SERIAL id PK
        VARCHAR(100) nome "NOT NULL"
        dm_email email "NOT NULL, UNIQUE (DOMAIN com regex)"
        enum_tipo_usuario tipo "ALUNO | PROFESSOR | ADMIN"
        TIMESTAMPTZ criado_em
    }
    sala {
        SERIAL id PK
        VARCHAR(50) nome "NOT NULL, UNIQUE"
        INT capacidade "CHECK > 0"
        VARCHAR(100) localizacao "NOT NULL"
    }
    recurso {
        SERIAL id PK
        VARCHAR(50) nome "NOT NULL, UNIQUE"
        TEXT descricao
    }
    sala_recurso {
        INT sala_id PK, FK "ON DELETE CASCADE"
        INT recurso_id PK, FK "ON DELETE RESTRICT"
        INT quantidade "CHECK > 0"
    }
    reserva {
        SERIAL id PK
        INT sala_id FK "ON DELETE RESTRICT"
        INT usuario_id FK "ON DELETE RESTRICT"
        TSTZRANGE periodo "NOT NULL, CHECK >= 30 min"
        INT qtd_participantes "CHECK > 0, <= capacidade (trigger)"
        enum_status_reserva status "ATIVA | CANCELADA"
        TIMESTAMPTZ criado_em
    }
    log_reserva {
        SERIAL id PK
        INT reserva_id "sem FK (proposital)"
        VARCHAR(10) operacao "INSERT | UPDATE | DELETE"
        VARCHAR(50) usuario_bd
        TIMESTAMPTZ data_operacao
        JSONB dados_antigos
        JSONB dados_novos
    }
    usuario ||--o{ reserva : usuario_id
    sala ||--o{ reserva : sala_id
    sala ||--o{ sala_recurso : sala_id
    recurso ||--o{ sala_recurso : recurso_id
    reserva ||--o{ log_reserva : reserva_id
```

**Restrição principal:** `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')`, que impede duas reservas ativas sobrepostas na mesma sala.

### Justificativa dos `ON DELETE`

| FK | Ação | Motivo |
|---|---|---|
| `sala_recurso.sala_id` | `CASCADE` | Se a sala é removida, a lista de recursos dela perde o sentido. |
| `sala_recurso.recurso_id` | `RESTRICT` | Não se apaga um recurso que ainda está instalado em alguma sala. |
| `reserva.sala_id` | `RESTRICT` | Reservas são histórico: uma sala com reservas não pode sumir. |
| `reserva.usuario_id` | `RESTRICT` | Idem: um usuário com reservas não pode ser apagado. |
| `log_reserva.reserva_id` | sem FK | O log de auditoria deve sobreviver mesmo se a reserva for apagada. |

## 3. Justificativa da 3ª Forma Normal (3FN)

**1FN – valores atômicos, sem grupos repetidos**
- Todas as colunas guardam um único valor. Os recursos de uma sala não ficam numa coluna do tipo lista: estão na tabela `sala_recurso`, uma linha por recurso.
- `periodo` (`TSTZRANGE`) é um valor único e indivisível do ponto de vista do modelo (um intervalo), manipulado pelos operadores do PostgreSQL.

**2FN – sem dependência parcial da chave**
- As tabelas com chave simples (`id`) já estão na 2FN.
- A única chave composta é `sala_recurso (sala_id, recurso_id)`, e o único atributo não-chave, `quantidade`, depende dos **dois** campos juntos: a quantidade de *um recurso* em *uma sala*.

**3FN – sem dependência transitiva**
- Nenhum atributo não-chave depende de outro atributo não-chave.
- `reserva` guarda apenas `sala_id` e `usuario_id`. O nome da sala, a capacidade e o nome do usuário **não** são copiados para a reserva: são obtidos por JOIN (ver `v_agenda_dia`). Se o nome de uma sala mudar, muda em um só lugar.
- `capacidade` e `localizacao` dependem só de `sala.id`; `email` e `tipo` dependem só de `usuario.id`.
- `log_reserva` guarda cópias em JSONB de propósito: é uma **tabela de auditoria**, cujo objetivo é registrar o estado da reserva *no momento* da operação, então não é redundância de dados operacionais.
