-- =====================================================================
-- Demonstracao de concorrencia: duas sessoes tentando reservar
-- a MESMA sala no MESMO horario ao mesmo tempo.
--
-- Cenario: Naruto (usuario 1) e Sasuke (usuario 2) querem a Sala Maracana
-- (sala 1) no mesmo horario. So um deles pode ficar com ela.
--
-- Abra DOIS terminais conectados como app_reservas:
--   Com Docker: docker compose exec db psql -U app_reservas -d postgres
--   Sem Docker: psql "postgresql://app_reservas:SenhaSegura123!@localhost:5432/postgres"
-- e execute os passos na ordem indicada (A = terminal 1, B = terminal 2).
-- Use uma data futura (ajuste se necessario).
-- =====================================================================

-- [PASSO 1 - SESSAO A: Naruto] abre a transacao e cria a reserva, SEM confirmar
BEGIN;
CALL pr_criar_reserva(1, 1, '2030-03-10 14:00:00', '2030-03-10 15:00:00', 30);
-- -> CALL  (reserva inserida, mas ainda nao confirmada)

-- [PASSO 2 - SESSAO B: Sasuke] tenta reservar a mesma sala, horario sobreposto
BEGIN;
CALL pr_criar_reserva(1, 2, '2030-03-10 14:30:00', '2030-03-10 15:30:00', 20);
-- -> a sessao B FICA BLOQUEADA (esperando). A constraint EXCLUDE precisa saber
--    se a transacao A vai confirmar ou desfazer a reserva conflitante.

-- [PASSO 3 - SESSAO A: Naruto] confirma
COMMIT;

-- [PASSO 4 - SESSAO B: Sasuke] e liberada imediatamente e recebe o erro:
-- ERROR:  Conflito de horário: a sala "Sala Maracanã" já está reservada de 10/03/2030 14:00 até 15:00 nesse período.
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

-- Conferencia: apenas UMA reserva ativa nesse horario (a do Naruto)
-- SELECT * FROM v_agenda_dia WHERE sala_id = 1 AND data_reserva = '2030-03-10';
