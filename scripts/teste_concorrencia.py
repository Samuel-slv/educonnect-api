import asyncio
import httpx
import time

BASE_URL = "http://localhost:8000"


async def fazer_inscricao(client, part_id, evento_id, index):
    try:
        response = await client.post(
            f"{BASE_URL}/inscricoes",
            json={"participante_id": part_id, "evento_id": evento_id},
            timeout=10.0,
        )
        print(
            f"[Req {index}] Status: {response.status_code} | Resposta: {response.json()}"
        )
        return response.status_code
    except Exception as e:
        print(f"[Req {index}] Erro: {e}")
        return 500


async def main():
    print("==================================================")
    print(" TESTE DE CONCORRÊNCIA (RACE CONDITION) - EDUCONNECT")
    print("==================================================")

    async with httpx.AsyncClient() as client:
        print("\n1. Criando evento com capacidade_maxima = 1...")
        evt_resp = await client.post(
            f"{BASE_URL}/eventos",
            json={
                "titulo": f"Evento de Estresse {int(time.time())}",
                "descricao": "Teste de concorrência simultânea",
                "data_inicio": "2027-09-01 10:00:00",
                "data_fim": "2027-09-01 18:00:00",
                "capacidade_maxima": 1,
            },
        )
        evento_id = evt_resp.json()["id"]
        print(f"Evento criado! ID: {evento_id}")

        await client.patch(f"{BASE_URL}/eventos/{evento_id}/abrir")
        print("Evento ABERTO para inscrições.")

        print("\n2. Criando 10 participantes únicos...")
        participantes = []
        for i in range(1, 11):
            ts = int(time.time() * 1000) + i
            part_resp = await client.post(
                f"{BASE_URL}/participantes",
                json={
                    "nome": f"Tester Concorrente {i}",
                    "email": f"test_{ts}@stress.com",
                    "cpf": f"9{i:02d}{ts % 100000000:08d}"[:11],
                },
            )
            participantes.append(part_resp.json()["id"])

        print("\n3. Disparando 10 requisições SIMULTÂNEAS no endpoint /inscricoes...")
        tasks = [
            fazer_inscricao(client, participantes[i], evento_id, i + 1)
            for i in range(10)
        ]

        resultados = await asyncio.gather(*tasks)

        sucessos = resultados.count(201)
        rejeicoes = resultados.count(400)

        print("\n==================================================")
        print(" RESULTADO FINAL DO TESTE DE CONCORRÊNCIA:")
        print(f" - Inscrições Confirmadas (HTTP 201): {sucessos}")
        print(f" - Inscrições Rejeitadas (HTTP 400):   {rejeicoes}")
        print("==================================================")

        if sucessos == 1 and rejeicoes == 9:
            print(">>> SUCESSO ABSOLUTO! O SELECT ... FOR UPDATE travou o overbooking.")


if __name__ == "__main__":
    asyncio.run(main())
