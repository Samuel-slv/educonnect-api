from datetime import datetime
from typing import Optional
from pydantic import BaseModel, EmailStr, Field, field_validator


class ParticipanteCreate(BaseModel):
    nome: str = Field(..., min_length=2, max_length=100)
    email: EmailStr
    cpf: str = Field(..., min_length=11, max_length=11)

    @field_validator("cpf")
    @classmethod
    def validar_cpf_apenas_digitos(cls, v: str) -> str:
        if not v.isdigit():
            raise ValueError("O CPF deve conter apenas números (11 dígitos).")
        return v


class ParticipanteResponse(BaseModel):
    id: int
    nome: str
    email: str
    cpf: str
    criado_em: datetime


class EventoCreate(BaseModel):
    titulo: str = Field(..., min_length=3, max_length=150)
    descricao: Optional[str] = None
    data_inicio: datetime
    data_fim: datetime
    capacidade_maxima: int = Field(..., gt=0)

    @field_validator("data_fim")
    @classmethod
    def validar_datas(cls, v: datetime, info) -> datetime:
        data_inicio = info.data.get("data_inicio")
        if data_inicio and v < data_inicio:
            raise ValueError("A data_fim deve ser maior ou igual à data_inicio.")
        return v


class EventoResponse(BaseModel):
    id: int
    titulo: str
    descricao: Optional[str] = None
    data_inicio: datetime
    data_fim: datetime
    capacidade_maxima: int
    situacao: str


class InscricaoCreate(BaseModel):
    participante_id: int
    evento_id: int


class InscricaoResponse(BaseModel):
    id: int
    participante_id: int
    evento_id: int
    data_inscricao: datetime
    situacao: str
