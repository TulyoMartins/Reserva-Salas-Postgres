-- Trigger (a): Auditoria automática
CREATE OR REPLACE FUNCTION fn_trg_auditoria_reserva()
RETURNS TRIGGER AS $$
BEGIN
    IF (TG_OP = 'INSERT') THEN
        INSERT INTO log_reserva(reserva_id, operacao, dados_novos)
        VALUES (NEW.id, 'INSERT', to_jsonb(NEW));
        RETURN NEW;
    ELSIF (TG_OP = 'UPDATE') THEN
        INSERT INTO log_reserva(reserva_id, operacao, dados_antigos, dados_novos)
        VALUES (NEW.id, 'UPDATE', to_jsonb(OLD), to_jsonb(NEW));
        RETURN NEW;
    ELSIF (TG_OP = 'DELETE') THEN
        INSERT INTO log_reserva(reserva_id, operacao, dados_antigos)
        VALUES (OLD.id, 'DELETE', to_jsonb(OLD));
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_auditoria_reserva
AFTER INSERT OR UPDATE OR DELETE ON reserva
FOR EACH ROW EXECUTE FUNCTION fn_trg_auditoria_reserva();

-- Trigger (b): Validação de limite de 3 reservas ativas futuras
CREATE OR REPLACE FUNCTION fn_trg_validar_limite_reservas()
RETURNS TRIGGER AS $$
DECLARE
    v_qtd INT;
    v_nome VARCHAR(100);
BEGIN
    IF NEW.status = 'ATIVA' THEN
        SELECT u.nome, COUNT(r.id) INTO v_nome, v_qtd
        FROM usuario u
        -- LEFT JOIN usuario + reservas ativas futuras dele (o usuario aparece mesmo sem nenhuma: conta 0)
        LEFT JOIN reserva r ON r.usuario_id = u.id
                           AND r.status = 'ATIVA'
                           AND lower(r.periodo) > CURRENT_TIMESTAMP
        WHERE u.id = NEW.usuario_id
        GROUP BY u.nome;

        IF v_qtd >= 3 THEN
            RAISE EXCEPTION 'Limite atingido: o usuário "%" (ID %) já possui 3 reservas ativas futuras.', v_nome, NEW.usuario_id;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validar_limite_reservas
BEFORE INSERT ON reserva
FOR EACH ROW EXECUTE FUNCTION fn_trg_validar_limite_reservas();

-- Trigger (c): Numero de participantes nao pode ultrapassar a capacidade da sala
CREATE OR REPLACE FUNCTION fn_trg_validar_capacidade()
RETURNS TRIGGER AS $$
DECLARE
    v_capacidade INT;
    v_sala_nome  VARCHAR(50);
BEGIN
    SELECT capacidade, nome INTO v_capacidade, v_sala_nome
    FROM sala WHERE id = NEW.sala_id;

    IF NEW.qtd_participantes > v_capacidade THEN
        RAISE EXCEPTION 'Capacidade excedida: "%" comporta % pessoas e foram informados % participantes.',
            v_sala_nome, v_capacidade, NEW.qtd_participantes;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_validar_capacidade
BEFORE INSERT OR UPDATE OF qtd_participantes, sala_id ON reserva
FOR EACH ROW EXECUTE FUNCTION fn_trg_validar_capacidade();

-- Procedure: Criar Reserva (atômica; commit/rollback feito pela aplicação)
CREATE OR REPLACE PROCEDURE pr_criar_reserva(
    p_sala_id INT,
    p_usuario_id INT,
    p_inicio TIMESTAMPTZ,
    p_fim TIMESTAMPTZ,
    p_qtd_participantes INT DEFAULT 1
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
-- Executa com as permissoes do dono (postgres), pois app_reservas nao acessa as tabelas.
-- O controle de transacao (COMMIT/ROLLBACK) fica com a aplicacao: COMMIT nao e
-- permitido em procedures SECURITY DEFINER, dentro de blocos EXCEPTION, nem quando
-- o CALL roda dentro de uma transacao ja aberta (comportamento padrao do psycopg).
DECLARE
    v_sala_nome        VARCHAR(50);
    v_conflito_inicio  TEXT;
    v_conflito_fim     TEXT;
BEGIN
    IF p_inicio >= p_fim THEN
        RAISE EXCEPTION 'A data/hora final deve ser maior que a data/hora inicial.';
    END IF;

    IF p_fim - p_inicio < INTERVAL '30 minutes' THEN
        RAISE EXCEPTION 'A reserva deve ter duração mínima de 30 minutos.';
    END IF;

    IF p_inicio < CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'Não é permitido criar reservas no passado.';
    END IF;

    PERFORM 1 FROM sala WHERE id = p_sala_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala ID % não encontrada.', p_sala_id;
    END IF;

    PERFORM 1 FROM usuario WHERE id = p_usuario_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Usuário ID % não encontrado.', p_usuario_id;
    END IF;

    IF p_qtd_participantes IS NULL OR p_qtd_participantes <= 0 THEN
        RAISE EXCEPTION 'A quantidade de participantes deve ser maior que zero.';
    END IF;

    -- Capacidade da sala e limite de reservas sao validados pelos triggers.
    -- O conflito de horario e garantido pela constraint EXCLUDE; aqui apenas
    -- capturamos o erro dela para devolver uma mensagem clara ao usuario.
    BEGIN
        INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, status)
        VALUES (p_sala_id, p_usuario_id, tstzrange(p_inicio, p_fim, '[)'), p_qtd_participantes, 'ATIVA');
    EXCEPTION
        WHEN exclusion_violation THEN
            SELECT s.nome,
                   to_char(lower(r.periodo), 'DD/MM/YYYY HH24:MI'),
                   to_char(upper(r.periodo), 'HH24:MI')
              INTO v_sala_nome, v_conflito_inicio, v_conflito_fim
              FROM reserva r
              INNER JOIN sala s ON s.id = r.sala_id  -- junta a reserva conflitante com a sala, para pegar o nome
             WHERE r.sala_id = p_sala_id
               AND r.status = 'ATIVA'
               AND r.periodo && tstzrange(p_inicio, p_fim, '[)')
             LIMIT 1;

            RAISE EXCEPTION 'Conflito de horário: já existe uma reserva em "%" de % até %.',
                v_sala_nome, v_conflito_inicio, v_conflito_fim;
    END;
END;
$$;

-- Procedure: Cancelar Reserva
CREATE OR REPLACE PROCEDURE pr_cancelar_reserva(
    p_reserva_id INT,
    p_usuario_id INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_status enum_status_reserva;
    v_donodareserva INT;
BEGIN
    SELECT status, usuario_id INTO v_status, v_donodareserva
    FROM reserva WHERE id = p_reserva_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva ID % não encontrada.', p_reserva_id;
    END IF;

    IF v_donodareserva <> p_usuario_id THEN
        RAISE EXCEPTION 'Usuário não tem permissão para cancelar esta reserva.';
    END IF;

    IF v_status = 'CANCELADA' THEN
        RAISE EXCEPTION 'Reserva ID % já está cancelada.', p_reserva_id;
    END IF;

    UPDATE reserva SET status = 'CANCELADA' WHERE id = p_reserva_id;
END;
$$;

-- Function: Taxa de ocupacao de uma sala em um mes (percentual do tempo do mes reservado)
-- Uso: SELECT taxa_ocupacao(1, '2025-06');
CREATE OR REPLACE FUNCTION taxa_ocupacao(
    p_sala_id INT,
    p_mes TEXT  -- formato 'AAAA-MM'
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_mes              TSTZRANGE;
    v_horas_mes        NUMERIC;
    v_horas_reservadas NUMERIC;
BEGIN
    PERFORM 1 FROM sala WHERE id = p_sala_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala ID % não encontrada.', p_sala_id;
    END IF;

    IF p_mes IS NULL OR p_mes !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' THEN
        RAISE EXCEPTION 'Mês inválido: "%". Use o formato AAAA-MM.', p_mes;
    END IF;

    -- O mes inteiro como um intervalo: do dia 1 ate o dia 1 do mes seguinte
    v_mes       := tstzrange((p_mes || '-01')::timestamptz, (p_mes || '-01')::timestamptz + INTERVAL '1 month', '[)');
    v_horas_mes := EXTRACT(EPOCH FROM upper(v_mes) - lower(v_mes)) / 3600;

    -- periodo * v_mes = parte da reserva que cai dentro do mes (intersecao).
    -- Reservas que cruzam a virada do mes contam so a parte dentro dele.
    SELECT COALESCE(SUM(EXTRACT(EPOCH FROM upper(r.periodo * v_mes) - lower(r.periodo * v_mes)) / 3600), 0)
      INTO v_horas_reservadas
      FROM reserva r
     WHERE r.sala_id = p_sala_id
       AND r.status = 'ATIVA'
       AND r.periodo && v_mes;

    RETURN ROUND(v_horas_reservadas / v_horas_mes * 100, 2);
END;
$$;
