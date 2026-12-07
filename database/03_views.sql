-- View 1: Agenda do Dia
CREATE OR REPLACE VIEW v_agenda_dia AS
SELECT 
    r.id AS reserva_id,
    s.id AS sala_id,
    s.nome AS sala_nome,
    u.nome AS usuario_nome,
    lower(r.periodo) AS hora_inicio,
    upper(r.periodo) AS hora_fim,
    DATE(lower(r.periodo)) AS data_reserva,
    r.qtd_participantes,
    s.capacidade
FROM reserva r
INNER JOIN sala s    ON s.id = r.sala_id     -- reserva + sala: nome e capacidade da sala
INNER JOIN usuario u ON u.id = r.usuario_id  -- reserva + usuario: nome de quem reservou
WHERE r.status = 'ATIVA';

-- View 2: Reservas por Usuário
CREATE OR REPLACE VIEW v_reservas_usuario AS
SELECT 
    u.id AS usuario_id,
    u.nome AS usuario_nome,
    r.id AS reserva_id,
    s.nome AS sala_nome,
    lower(r.periodo) AS inicio,
    upper(r.periodo) AS fim,
    r.status
FROM usuario u
INNER JOIN reserva r ON r.usuario_id = u.id  -- usuario + reservas dele
INNER JOIN sala s    ON s.id = r.sala_id;    -- reserva + sala: nome da sala reservada

-- Materialized View: Taxa de Ocupação Mensal
CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
SELECT 
    s.id AS sala_id,
    s.nome AS sala_nome,
    TO_CHAR(lower(r.periodo), 'YYYY-MM') AS mes_ano,
    COUNT(r.id) AS total_reservas,
    ROUND(SUM(EXTRACT(EPOCH FROM (upper(r.periodo) - lower(r.periodo))) / 3600)::numeric, 2) AS horas_reservadas
FROM sala s
-- sala + reservas ativas dela (LEFT: a sala aparece mesmo sem nenhuma reserva)
LEFT JOIN reserva r ON r.sala_id = s.id AND r.status = 'ATIVA'
GROUP BY s.id, s.nome, TO_CHAR(lower(r.periodo), 'YYYY-MM');

CREATE UNIQUE INDEX idx_mv_ocupacao ON mv_ocupacao_mensal (sala_id, mes_ano);

-- Procedure para atualizar a view materializada (chamada pela aplicacao antes do relatorio)
CREATE OR REPLACE PROCEDURE pr_atualizar_ocupacao()
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
END;
$$;
