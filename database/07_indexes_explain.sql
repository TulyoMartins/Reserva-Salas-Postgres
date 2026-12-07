-- =====================================================================
-- Indices e comparacao com EXPLAIN ANALYZE (antes x depois)
-- Rode este script DEPOIS da carga (04_seed_data.sql) e tire print das saidas.
-- =====================================================================

-- Atualiza as estatisticas para o planejador escolher o melhor plano
ANALYZE reserva;

-- ---------------------------------------------------------------------
-- INDICE 1: reserva(usuario_id)
-- Consulta tipica: "minhas reservas" (v_reservas_usuario, trigger de limite)
-- ---------------------------------------------------------------------

-- ANTES: sem indice o banco faz Seq Scan (le as ~12 mil linhas)
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;

CREATE INDEX idx_reserva_usuario ON reserva(usuario_id);
ANALYZE reserva;

-- DEPOIS: Bitmap Index Scan em idx_reserva_usuario (le so as linhas do usuario)
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;

-- ---------------------------------------------------------------------
-- INDICE 2: reserva(sala_id)
-- Consulta tipica: agenda/ocupacao de uma sala (v_agenda_dia, taxa_ocupacao)
-- Obs.: o indice GiST da constraint EXCLUDE e parcial (WHERE status = 'ATIVA'),
-- por isso nao atende consultas por sala que nao filtram o status.
-- ---------------------------------------------------------------------

-- ANTES: Seq Scan
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;

CREATE INDEX idx_reserva_sala ON reserva(sala_id);
ANALYZE reserva;

-- DEPOIS: Bitmap Index Scan em idx_reserva_sala
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;

-- ANALISE (resultados obtidos com 12.000 reservas, PostgreSQL 16):
--   usuario_id = 450 : Seq Scan ~0,91 ms  ->  Bitmap Index Scan ~0,05 ms  (~18x mais rapido)
--   sala_id = 10     : Seq Scan ~0,60 ms  ->  Bitmap Index Scan ~0,19 ms  (~3x mais rapido)
--   (saida completa em docs/evidencias.md)
--   (os tempos variam a cada execucao; use os do seu print)
-- Sem indice o PostgreSQL percorre a tabela inteira e descarta quase todas as
-- linhas ("Rows Removed by Filter"). Com o indice B-Tree ele localiza direto as
-- linhas desejadas. O ganho cresce conforme a tabela aumenta.
