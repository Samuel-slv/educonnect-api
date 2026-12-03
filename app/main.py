from fastapi import FastAPI, HTTPException, status
import pymysql

from app.database import get_db_connection
from app.schemas import (
    ParticipanteCreate, ParticipanteResponse,
    EventoCreate, EventoResponse,
    InscricaoCreate, InscricaoResponse
)

app = FastAPI(
    title="EduConnect API",
    description="Sistema de Gestão de Inscrições em Eventos Acadêmicos com FastAPI e MySQL 8.0",
    version="1.0.0"
)

@app.get("/")
def read_root():
    return {"status": "online", "message": "API EduConnect em execução"}

# ==========================================
# ROTAS DE PARTICIPANTES
# ==========================================

@app.post("/participantes", response_model=ParticipanteResponse, status_code=status.HTTP_201_CREATED)
def criar_participante(participante: ParticipanteCreate):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = "INSERT INTO participante (nome, email, cpf) VALUES (%s, %s, %s)"
            cursor.execute(sql, (participante.nome, participante.email, participante.cpf))
            conn.commit()
            participante_id = cursor.lastrowid
            
            cursor.execute("SELECT * FROM participante WHERE id = %s", (participante_id,))
            return cursor.fetchone()
    except pymysql.MySQLError as e:
        conn.rollback()
        if e.args[0] == 1062:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="E-mail ou CPF já cadastrado."
            )
        raise HTTPException(status_code=500, detail=f"Erro no banco: {str(e)}")
    finally:
        conn.close()

@app.get("/participantes", response_model=list[ParticipanteResponse])
def listar_participantes():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM participante ORDER BY id DESC")
            return cursor.fetchall()
    finally:
        conn.close()

# ==========================================
# ROTAS DE EVENTOS E CICLO DE VIDA
# ==========================================

@app.post("/eventos", response_model=EventoResponse, status_code=status.HTTP_201_CREATED)
def criar_evento(evento: EventoCreate):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                INSERT INTO evento (titulo, descricao, data_inicio, data_fim, capacidade_maxima, situacao)
                VALUES (%s, %s, %s, %s, %s, 'PLANEJADO')
            """
            cursor.execute(sql, (evento.titulo, evento.descricao, evento.data_inicio, evento.data_fim, evento.capacidade_maxima))
            conn.commit()
            evento_id = cursor.lastrowid
            
            cursor.execute("SELECT * FROM evento WHERE id = %s", (evento_id,))
            return cursor.fetchone()
    except pymysql.MySQLError as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=f"Erro no banco: {str(e)}")
    finally:
        conn.close()

@app.get("/eventos", response_model=list[EventoResponse])
def listar_eventos():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM evento ORDER BY id DESC")
            return cursor.fetchall()
    finally:
        conn.close()

@app.patch("/eventos/{evento_id}/abrir")
def abrir_evento(evento_id: int):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT situacao FROM evento WHERE id = %s FOR UPDATE", (evento_id,))
            evt = cursor.fetchone()
            if not evt:
                raise HTTPException(status_code=404, detail="Evento não encontrado.")
            
            if evt['situacao'] in ['ENCERRADO', 'CANCELADO']:
                raise HTTPException(
                    status_code=400, 
                    detail=f"Não é possível abrir um evento com status {evt['situacao']}."
                )
            
            cursor.execute("UPDATE evento SET situacao = 'ABERTO' WHERE id = %s", (evento_id,))
            conn.commit()
            return {"message": "Evento aberto para inscrições com sucesso.", "id": evento_id}
    finally:
        conn.close()

@app.patch("/eventos/{evento_id}/encerrar")
def encerrar_evento(evento_id: int):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT situacao FROM evento WHERE id = %s FOR UPDATE", (evento_id,))
            evt = cursor.fetchone()
            if not evt:
                raise HTTPException(status_code=404, detail="Evento não encontrado.")
            
            cursor.execute("UPDATE evento SET situacao = 'ENCERRADO' WHERE id = %s", (evento_id,))
            conn.commit()
            return {"message": "Evento encerrado com sucesso.", "id": evento_id}
    finally:
        conn.close()

@app.patch("/eventos/{evento_id}/cancelar")
def cancelar_evento(evento_id: int):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT situacao FROM evento WHERE id = %s FOR UPDATE", (evento_id,))
            evt = cursor.fetchone()
            if not evt:
                raise HTTPException(status_code=404, detail="Evento não encontrado.")
            
            cursor.execute("UPDATE evento SET situacao = 'CANCELADO' WHERE id = %s", (evento_id,))
            conn.commit()
            return {"message": "Evento cancelado com sucesso.", "id": evento_id}
    finally:
        conn.close()

# ==========================================
# ROTAS DE INSCRIÇÃO (LOCKING PESSIMISTA ANTI-OVERBOOKING)
# ==========================================

@app.post("/inscricoes", response_model=InscricaoResponse, status_code=status.HTTP_201_CREATED)
def realizar_inscricao(inscricao: InscricaoCreate):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            # 1. Bloqueio pessimista da linha do evento PRIMEIRO para evitar snapshot MVCC estático
            cursor.execute("""
                SELECT id, capacidade_maxima, situacao 
                FROM evento 
                WHERE id = %s 
                FOR UPDATE
            """, (inscricao.evento_id,))
            
            evento = cursor.fetchone()
            if not evento:
                raise HTTPException(status_code=404, detail="Evento não encontrado.")
            
            if evento['situacao'] != 'ABERTO':
                raise HTTPException(status_code=400, detail="Inscrições não estão abertas para este evento.")

            # 2. Validar se o participante existe
            cursor.execute("SELECT id FROM participante WHERE id = %s", (inscricao.participante_id,))
            if not cursor.fetchone():
                raise HTTPException(status_code=404, detail="Participante não encontrado.")

            # 3. Leitura bloqueante atualizada das inscrições confirmadas (impede race condition)
            cursor.execute("""
                SELECT COUNT(*) as total 
                FROM inscricao 
                WHERE evento_id = %s AND situacao = 'CONFIRMADA'
                FOR UPDATE
            """, (inscricao.evento_id,))
            total_confirmadas = cursor.fetchone()['total']
            
            if total_confirmadas >= evento['capacidade_maxima']:
                raise HTTPException(status_code=400, detail="Capacidade máxima do evento já foi atingida.")
            
            # 4. Verificar duplicidade de inscrição do participante
            cursor.execute("""
                SELECT id, situacao 
                FROM inscricao 
                WHERE participante_id = %s AND evento_id = %s
                FOR UPDATE
            """, (inscricao.participante_id, inscricao.evento_id))
            existente = cursor.fetchone()
            
            if existente:
                if existente['situacao'] == 'CONFIRMADA':
                    raise HTTPException(status_code=400, detail="Participante já possui inscrição ativa neste evento.")
                else:
                    cursor.execute("""
                        UPDATE inscricao 
                        SET situacao = 'CONFIRMADA', data_inscricao = CURRENT_TIMESTAMP 
                        WHERE id = %s
                    """, (existente['id'],))
                    conn.commit()
                    cursor.execute("SELECT * FROM inscricao WHERE id = %s", (existente['id'],))
                    return cursor.fetchone()
            
            cursor.execute("""
                INSERT INTO inscricao (participante_id, evento_id, situacao) 
                VALUES (%s, %s, 'CONFIRMADA')
            """, (inscricao.participante_id, inscricao.evento_id))
            
            conn.commit()
            inscricao_id = cursor.lastrowid
            cursor.execute("SELECT * FROM inscricao WHERE id = %s", (inscricao_id,))
            return cursor.fetchone()
            
    except HTTPException:
        conn.rollback()
        raise
    except pymysql.MySQLError as e:
        conn.rollback()
        raise HTTPException(status_code=500, detail=f"Erro ao processar inscrição: {str(e)}")
    finally:
        conn.close()

@app.patch("/inscricoes/{inscricao_id}/cancelar")
def cancelar_inscricao(inscricao_id: int):
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            cursor.execute("SELECT * FROM inscricao WHERE id = %s FOR UPDATE", (inscricao_id,))
            insc = cursor.fetchone()
            if not insc:
                raise HTTPException(status_code=404, detail="Inscrição não encontrada.")
            
            if insc['situacao'] == 'CANCELADA':
                raise HTTPException(status_code=400, detail="Esta inscrição já está cancelada.")
                
            cursor.execute("UPDATE inscricao SET situacao = 'CANCELADA' WHERE id = %s", (inscricao_id,))
            conn.commit()
            return {"message": "Inscrição cancelada com sucesso.", "id": inscricao_id}
    finally:
        conn.close()

# ==========================================
# ROTAS RELATORIAIS OFICIAIS
# ==========================================

@app.get("/relatorios/participantes-confirmados-por-evento")
def relatorio_participantes_confirmados():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    e.id AS evento_id,
                    e.titulo,
                    e.situacao,
                    COUNT(i.id) AS participantes_confirmados
                FROM evento e
                LEFT JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
                GROUP BY e.id, e.titulo, e.situacao
                ORDER BY e.id ASC
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()

@app.get("/relatorios/vagas-restantes")
def relatorio_vagas_restantes():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    e.id AS evento_id,
                    e.titulo,
                    e.situacao,
                    e.capacidade_maxima,
                    COUNT(i.id) AS inscritos_confirmados,
                    (e.capacidade_maxima - COUNT(i.id)) AS vagas_restantes
                FROM evento e
                LEFT JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
                GROUP BY e.id, e.titulo, e.situacao, e.capacidade_maxima
                ORDER BY e.id ASC
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()

@app.get("/relatorios/eventos-sem-inscricoes")
def relatorio_eventos_sem_inscricao():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    e.id AS evento_id,
                    e.titulo,
                    e.situacao,
                    e.capacidade_maxima
                FROM evento e
                LEFT JOIN inscricao i ON e.id = i.evento_id
                GROUP BY e.id, e.titulo, e.situacao, e.capacidade_maxima
                HAVING COUNT(i.id) = 0
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()

@app.get("/relatorios/participantes-multieventos")
def relatorio_participantes_multieventos():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    p.id AS participante_id,
                    p.nome,
                    p.email,
                    COUNT(i.id) AS total_inscricoes_confirmadas
                FROM participante p
                INNER JOIN inscricao i ON p.id = i.participante_id
                WHERE i.situacao = 'CONFIRMADA'
                GROUP BY p.id, p.nome, p.email
                HAVING COUNT(i.id) > 1
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()

@app.get("/relatorios/eventos-lotados")
def relatorio_eventos_lotados():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    e.id AS evento_id,
                    e.titulo,
                    e.capacidade_maxima,
                    COUNT(i.id) AS inscritos_confirmados
                FROM evento e
                INNER JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
                GROUP BY e.id, e.titulo, e.capacidade_maxima
                HAVING COUNT(i.id) >= e.capacidade_maxima
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()

@app.get("/eventos/disponiveis")
def relatorio_eventos_disponiveis():
    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            sql = """
                SELECT 
                    e.id, 
                    e.titulo, 
                    e.descricao, 
                    e.data_inicio, 
                    e.data_fim, 
                    e.capacidade_maxima,
                    COUNT(i.id) AS inscritos_confirmados,
                    (e.capacidade_maxima - COUNT(i.id)) AS vagas_restantes
                FROM evento e
                LEFT JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
                WHERE e.situacao = 'ABERTO'
                GROUP BY e.id
                HAVING vagas_restantes > 0
            """
            cursor.execute(sql)
            return cursor.fetchall()
    finally:
        conn.close()