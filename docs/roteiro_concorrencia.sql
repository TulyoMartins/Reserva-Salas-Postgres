-- =====================================================================
-- Demonstracao de concorrencia: duas sessoes tentando reservar
-- a MESMA sala no MESMO horario ao mesmo tempo.
--
-- Abra DOIS terminais conectados como app_reservas:
--   psql "postgresql://app_reservas:SenhaSegura123!@localhost:5432/postgres"
-- e execute os passos na ordem indicada (A = terminal 1, B = terminal 2).
-- Com Docker: docker compose exec db psql -U app_reservas -d postgres  (em cada terminal)
-- Use uma data futura (ajuste se necessario).
-- =====================================================================

-- [PASSO 1 - SESSAO A] abre a transacao e cria a reserva, SEM confirmar
BEGIN;
CALL pr_criar_reserva(1, 10, '2030-03-10 14:00:00-03', '2030-03-10 15:00:00-03');
-- -> CALL  (reserva inserida, mas ainda nao confirmada)

-- [PASSO 2 - SESSAO B] tenta reservar a mesma sala, horario sobreposto
BEGIN;
CALL pr_criar_reserva(1, 20, '2030-03-10 14:30:00-03', '2030-03-10 15:30:00-03');
-- -> a sessao B FICA BLOQUEADA (esperando). A constraint EXCLUDE precisa saber
--    se a transacao A vai confirmar ou desfazer a reserva conflitante.

-- [PASSO 3 - SESSAO A] confirma
COMMIT;

-- [PASSO 4 - SESSAO B] e liberada imediatamente e recebe o erro:
-- ERROR:  conflicting key value violates exclusion constraint "sem_conflito_horario"
-- DETAIL: Key (sala_id, periodo)=(1, ["2030-03-10 17:30:00+00","2030-03-10 18:30:00+00"))
--         conflicts with existing key (sala_id, periodo)=(1, ["2030-03-10 17:00:00+00","2030-03-10 18:00:00+00")).
ROLLBACK;

-- ---------------------------------------------------------------------
-- VARIACAO: se no PASSO 3 a sessao A fizer ROLLBACK em vez de COMMIT,
-- a sessao B e liberada e a reserva DELA e aceita (o horario ficou livre).
-- ---------------------------------------------------------------------

-- CONCLUSAO
-- Nao existe janela em que os dois usuarios consigam reservar o mesmo horario:
-- o indice GiST da constraint EXCLUDE faz a segunda transacao esperar a
-- primeira terminar e so entao decide. Nenhuma validacao foi feita na aplicacao,
-- tudo e garantido pelo PostgreSQL.

-- Conferencia (como postgres): apenas UMA reserva ativa nesse horario
-- SELECT * FROM v_agenda_dia WHERE sala_id = 1 AND data_reserva = '2030-03-10';
