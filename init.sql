CREATE DATABASE IF NOT EXISTS educonnect_db;

USE educonnect_db;

CREATE TABLE IF NOT EXISTS participante (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nome VARCHAR(100) NOT NULL,
    email VARCHAR(100) NOT NULL UNIQUE,
    cpf VARCHAR(11) NOT NULL UNIQUE,
    criado_em TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS evento (
    id INT AUTO_INCREMENT PRIMARY KEY,
    titulo VARCHAR(150) NOT NULL,
    descricao TEXT,
    data_inicio DATETIME NOT NULL,
    data_fim DATETIME NOT NULL,
    capacidade_maxima INT NOT NULL,
    situacao ENUM(
        'PLANEJADO',
        'ABERTO',
        'ENCERRADO',
        'CANCELADO'
    ) NOT NULL DEFAULT 'PLANEJADO',
    criado_em TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_capacidade CHECK (capacidade_maxima > 0),
    CONSTRAINT chk_datas CHECK (data_fim >= data_inicio)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS inscricao (
    id INT AUTO_INCREMENT PRIMARY KEY,
    participante_id INT NOT NULL,
    evento_id INT NOT NULL,
    data_inscricao TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    situacao ENUM('CONFIRMADA', 'CANCELADA') NOT NULL DEFAULT 'CONFIRMADA',
    CONSTRAINT fk_inscricao_participante FOREIGN KEY (participante_id) REFERENCES participante (id) ON DELETE RESTRICT,
    CONSTRAINT fk_inscricao_evento FOREIGN KEY (evento_id) REFERENCES evento (id) ON DELETE RESTRICT,
    CONSTRAINT uk_participante_evento UNIQUE (participante_id, evento_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

-- Carga inicial para demonstração e testes relatoriais
INSERT INTO
    participante (nome, email, cpf)
VALUES (
        'Ana Silva',
        'ana.silva@email.com',
        '12345678901'
    ),
    (
        'Bruno Oliveira',
        'bruno.oliveira@email.com',
        '23456789012'
    ),
    (
        'Carla Mendes',
        'carla.mendes@email.com',
        '34567890123'
    ),
    (
        'Daniel Costa',
        'daniel.costa@email.com',
        '45678901234'
    );

INSERT INTO
    evento (
        titulo,
        descricao,
        data_inicio,
        data_fim,
        capacidade_maxima,
        situacao
    )
VALUES (
        'Workshop de FastAPI e MySQL',
        'Introdução ao desenvolvimento de APIs assíncronas',
        '2026-12-10 09:00:00',
        '2026-12-10 17:00:00',
        2,
        'ABERTO'
    ),
    (
        'Simpósio de Engenharia de Software',
        'Palestras sobre arquitetura e microsserviços',
        '2026-12-15 14:00:00',
        '2026-12-15 18:00:00',
        50,
        'PLANEJADO'
    ),
    (
        'Minicurso de Docker',
        'Containerização na prática',
        '2026-12-20 10:00:00',
        '2026-12-20 12:00:00',
        1,
        'ABERTO'
    ),
    (
        'Palestra de Carreira Tech',
        'Encerramento do semestre',
        '2026-12-22 19:00:00',
        '2026-12-22 21:00:00',
        100,
        'ENCERRADO'
    );

INSERT INTO
    inscricao (
        participante_id,
        evento_id,
        situacao
    )
VALUES (1, 1, 'CONFIRMADA'),
    (2, 1, 'CONFIRMADA'),
    (1, 3, 'CONFIRMADA');