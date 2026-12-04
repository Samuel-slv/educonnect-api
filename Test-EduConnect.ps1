<#
.SYNOPSIS
    EDUCONNECT API — TEST LAB (versão revisada e completa)
.DESCRIPTION
    Testes de disponibilidade, referências inexistentes, capacidade concorrente,
    duplicidade, validação de payload e relatório de eventos lotados.
    Compatível com Windows PowerShell 5.1 e PowerShell 7+.
.NOTES
    Os testes criam registros permanentes na API. Execute preferencialmente
    em ambiente de desenvolvimento/homologação, nunca em produção.
#>

param(
    [string]$BaseUrl = "http://127.0.0.1:8000",
    [ValidateRange(1, 500)][int]$Carga = 15,
    [ValidateRange(1, 500)][int]$Capacidade = 5
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# 1. CONFIGURAÇÃO
# ---------------------------------------------------------------------------
$BaseUrl = $BaseUrl.TrimEnd("/")
$Prefixo = "LAB_EDUCONNECT"
$Timestamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$Inicio = Get-Date
$RootPath = if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    (Get-Location).Path
} else {
    $PSScriptRoot
}
$PastaRelatorios = Join-Path $RootPath "relatorios-testes"

if (-not (Test-Path $PastaRelatorios)) {
    New-Item -ItemType Directory -Path $PastaRelatorios -Force | Out-Null
}

$Resultados = [System.Collections.Generic.List[object]]::new()
$AuditoriaHttp = [System.Collections.Generic.List[object]]::new()
$script:TotalFalhas = 0
$script:TotalAprovados = 0

# ---------------------------------------------------------------------------
# 2. FUNÇÕES AUXILIARES
# ---------------------------------------------------------------------------
function Registrar-Teste {
    param(
        [Parameter(Mandatory)][string]$Nome,
        [Parameter(Mandatory)][bool]$Aprovado,
        [string]$Detalhe = "",
        [long]$TempoMs = 0
    )

    $StatusTeste = if ($Aprovado) { "APROVADO" } else { "REPROVADO" }

    if ($Aprovado) {
        $script:TotalAprovados++
        Write-Host "[PASS] $Nome - $Detalhe ($TempoMs ms)" -ForegroundColor Green
    } else {
        $script:TotalFalhas++
        Write-Host "[FAIL] $Nome - $Detalhe ($TempoMs ms)" -ForegroundColor Red
    }

    $script:Resultados.Add([PSCustomObject]@{
        Teste     = $Nome
        Resultado = $StatusTeste
        Detalhe   = $Detalhe
        TempoMs   = $TempoMs
        Data      = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    })
}

function Registrar-Http {
    param(
        [string]$Metodo,
        [string]$Rota,
        [int]$Status,
        [long]$TempoMs,
        [string]$Detalhe = ""
    )

    $script:AuditoriaHttp.Add([PSCustomObject]@{
        Metodo  = $Metodo
        Rota    = $Rota
        Status  = $Status
        TempoMs = $TempoMs
        Detalhe = $Detalhe
        Data    = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    })
}

function Converter-RespostaJson {
    param([string]$Conteudo)
    if ([string]::IsNullOrWhiteSpace($Conteudo)) { return $null }
    try {
        return $Conteudo | ConvertFrom-Json
    } catch {
        return $Conteudo
    }
}

function Gerar-CpfValido {
    param([int]$Indice)
    
    $RandomPrefix = (Get-Random -Minimum 100000 -Maximum 999999).ToString()
    $IndiceStr = $Indice.ToString("D3")
    $Semente = "$RandomPrefix$IndiceStr"
    
    $Digitos = $Semente.ToCharArray() | ForEach-Object { [int]::Parse($_) }
    
    # D1 (1º Dígito Verificador)
    $Suma1 = 0
    for ($i = 0; $i -lt 9; $i++) { $Suma1 += $Digitos[$i] * (10 - $i) }
    $Resto1 = $Suma1 % 11
    $D1 = if ($Resto1 -lt 2) { 0 } else { 11 - $Resto1 }
    
    # D2 (2º Dígito Verificador)
    $Suma2 = 0
    for ($i = 0; $i -lt 9; $i++) { $Suma2 += $Digitos[$i] * (11 - $i) }
    $Suma2 += $D1 * 2
    $Resto2 = $Suma2 % 11
    $D2 = if ($Resto2 -lt 2) { 0 } else { 11 - $Resto2 }
    
    return "$Semente$D1$D2"
}

function Invoke-Api {
    param(
        [string]$Metodo,
        [string]$Rota,
        [object]$Body = $null
    )

    $Relogio = [System.Diagnostics.Stopwatch]::StartNew()
    $Url = "$BaseUrl$Rota"

    try {
        $HttpRequest = [System.Net.HttpWebRequest]::Create($Url)
        $HttpRequest.Method = $Metodo
        $HttpRequest.ContentType = "application/json; charset=utf-8"
        $HttpRequest.Timeout = 10000

        if ($null -ne $Body) {
            $JsonBody = $Body | ConvertTo-Json -Depth 10 -Compress
            $Bytes = [System.Text.Encoding]::UTF8.GetBytes($JsonBody)
            $HttpRequest.ContentLength = $Bytes.Length
            $Stream = $HttpRequest.GetRequestStream()
            $Stream.Write($Bytes, 0, $Bytes.Length)
            $Stream.Close()
        }

        $HttpResponse = $HttpRequest.GetResponse()
        $Codigo = [int]$HttpResponse.StatusCode
        $Reader = New-Object System.IO.StreamReader($HttpResponse.GetResponseStream())
        $Conteudo = $Reader.ReadToEnd()
        $Reader.Close()
        $HttpResponse.Close()

        $Relogio.Stop()
        $Dados = Converter-RespostaJson -Conteudo $Conteudo
        Registrar-Http -Metodo $Metodo -Rota $Rota -Status $Codigo -TempoMs $Relogio.ElapsedMilliseconds -Detalhe "OK"

        return @{
            Status  = $Codigo
            Sucesso = ($Codigo -ge 200 -and $Codigo -lt 300)
            Dados   = $Dados
            Erro    = $null
            TempoMs = $Relogio.ElapsedMilliseconds
        }
    }
    catch [System.Net.WebException] {
        $Relogio.Stop()
        $Codigo = 0
        $ConteudoErro = $_.Exception.Message

        if ($null -ne $_.Exception.Response) {
            $WebResponse = $_.Exception.Response
            $Codigo = [int]$WebResponse.StatusCode
            try {
                $Reader = New-Object System.IO.StreamReader($WebResponse.GetResponseStream())
                $ConteudoErro = $Reader.ReadToEnd()
                $Reader.Close()
            } catch {}
        }

        $DadosErro = Converter-RespostaJson -Conteudo $ConteudoErro
        Registrar-Http -Metodo $Metodo -Rota $Rota -Status $Codigo -TempoMs $Relogio.ElapsedMilliseconds -Detalhe $ConteudoErro

        return @{
            Status  = $Codigo
            Sucesso = ($Codigo -ge 200 -and $Codigo -lt 300)
            Dados   = $DadosErro
            Erro    = $ConteudoErro
            TempoMs = $Relogio.ElapsedMilliseconds
        }
    }
    catch {
        $Relogio.Stop()
        Registrar-Http -Metodo $Metodo -Rota $Rota -Status 0 -TempoMs $Relogio.ElapsedMilliseconds -Detalhe $_.Exception.Message
        return @{
            Status  = 0
            Sucesso = $false
            Dados   = $null
            Erro    = $_.Exception.Message
            TempoMs = $Relogio.ElapsedMilliseconds
        }
    }
}

function Novo-Participante {
    param([int]$Numero)
    $CpfValido = Gerar-CpfValido -Indice $Numero

    return @{
        nome  = "$script:Prefixo Participante $Numero"
        email = "lab_${script:Timestamp}_${Numero}@gmail.com"
        cpf   = $CpfValido
    }
}

# ---------------------------------------------------------------------------
# 3. CABEÇALHO
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "       EDUCONNECT API - TEST LAB          " -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Servidor Alvo: $BaseUrl"
Write-Host "Carga Simultânea Planejada: $Carga"
Write-Host "Capacidade do Evento Controlado: $Capacidade"
Write-Host ""

# ---------------------------------------------------------------------------
# T00 - DISPONIBILIDADE DA API
# ---------------------------------------------------------------------------
$Conexao = Invoke-Api -Metodo GET -Rota "/eventos"
Registrar-Teste -Nome "T00 - Disponibilidade da API" -Aprovado $Conexao.Sucesso -Detalhe "HTTP $($Conexao.Status)" -TempoMs $Conexao.TempoMs

if (-not $Conexao.Sucesso) {
    Write-Host "API indisponível no endpoint $BaseUrl. Testes interrompidos." -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------------
# T01 - INTEGRIDADE REFERENCIAL (FK CHECK)
# ---------------------------------------------------------------------------
Write-Host "`n[T01] Testando integridade referencial..." -ForegroundColor Cyan
$CasosFK = @(
    @{
        Nome = "Participante Inexistente"
        Body = @{ participante_id = 999999999; evento_id = 1 }
    },
    @{
        Nome = "Evento Inexistente"
        Body = @{ participante_id = 1; evento_id = 999999999 }
    }
)

foreach ($Caso in $CasosFK) {
    $Resposta = Invoke-Api -Metodo POST -Rota "/inscricoes" -Body $Caso.Body
    $Aprovado = ($Resposta.Status -ge 400 -and $Resposta.Status -lt 500)
    Registrar-Teste -Nome "T01 - FK: $($Caso.Nome)" -Aprovado $Aprovado -Detalhe "HTTP $($Resposta.Status)" -TempoMs $Resposta.TempoMs
}

# ---------------------------------------------------------------------------
# T02 - CRIAÇÃO DE EVENTO CONTROLADO
# ---------------------------------------------------------------------------
Write-Host "`n[T02] Criando evento controlado para estresse..." -ForegroundColor Cyan
$EventoBody = @{
    titulo            = "$Prefixo Evento Concorrencia $Timestamp"
    descricao         = "Evento controlado para bateria de testes academicos"
    data_inicio       = (Get-Date).AddDays(30).ToString("yyyy-MM-dd HH:mm:ss")
    data_fim          = (Get-Date).AddDays(30).AddHours(8).ToString("yyyy-MM-dd HH:mm:ss")
    capacidade_maxima = $Capacidade
}

$NovoEvento = Invoke-Api -Metodo POST -Rota "/eventos" -Body $EventoBody
if (-not $NovoEvento.Sucesso -or -not $NovoEvento.Dados.id) {
    Registrar-Teste -Nome "T02 - Criacao de Evento" -Aprovado $false -Detalhe "Falha HTTP $($NovoEvento.Status)"
    exit 1
}

$EventoId = $NovoEvento.Dados.id
Registrar-Teste -Nome "T02 - Criacao de Evento" -Aprovado $true -Detalhe "Evento ID $EventoId Criado" -TempoMs $NovoEvento.TempoMs

$Abertura = Invoke-Api -Metodo PATCH -Rota "/eventos/$EventoId/abrir"
Registrar-Teste -Nome "T02 - Abertura do Evento" -Aprovado $Abertura.Sucesso -Detalhe "HTTP $($Abertura.Status)" -TempoMs $Abertura.TempoMs

if (-not $Abertura.Sucesso) {
    Write-Host "O evento não mudou para ABERTO. Testes interrompidos." -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------------
# T03 - CRIAÇÃO DE PARTICIPANTES PARA A CARGA
# ---------------------------------------------------------------------------
Write-Host "`n[T03] Cadastrando $Carga participantes únicos..." -ForegroundColor Cyan
$Participantes = @()
for ($i = 1; $i -le $Carga; $i++) {
    $Body = Novo-Participante -Numero $i
    $Resposta = Invoke-Api -Metodo POST -Rota "/participantes" -Body $Body

    if ($Resposta.Sucesso -and $Resposta.Dados.id) {
        $Participantes += [PSCustomObject]@{
            Id    = $Resposta.Dados.id
            Email = $Body.email
        }
    } else {
        $ErroDetalhado = if ($null -ne $Resposta.Dados) { $Resposta.Dados | ConvertTo-Json -Depth 10 -Compress } else { $Resposta.Erro }
        Registrar-Teste -Nome "T03 - Cadastro Participante $i" -Aprovado $false -Detalhe "HTTP $($Resposta.Status) | $ErroDetalhado"
    }
}

$PreparoSucesso = ($Participantes.Count -eq $Carga)
Registrar-Teste -Nome "T03 - Participantes Preparados" -Aprovado $PreparoSucesso -Detalhe "$($Participantes.Count) de $Carga criados"

if (-not $PreparoSucesso) {
    Write-Host "Carga de participantes incompleta. Testes interrompidos." -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------------
# T04 - CONCORRÊNCIA E RACE CONDITION
# ---------------------------------------------------------------------------
Write-Host "`n[T04] Executando $Carga inscrições SIMULTÂNEAS via Jobs..." -ForegroundColor Cyan
$RelogioConcorrencia = [System.Diagnostics.Stopwatch]::StartNew()
$Jobs = @()

foreach ($Participante in $Participantes) {
    $BodyJson = @{
        participante_id = $Participante.Id
        evento_id       = $EventoId
    } | ConvertTo-Json -Compress

    $Jobs += Start-Job -ScriptBlock {
        param($Url, $Json)
        try {
            $Req = [System.Net.HttpWebRequest]::Create($Url)
            $Req.Method = "POST"
            $Req.ContentType = "application/json; charset=utf-8"
            $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Json)
            $Req.ContentLength = $Bytes.Length
            $Stream = $Req.GetRequestStream()
            $Stream.Write($Bytes, 0, $Bytes.Length)
            $Stream.Close()

            $Resp = $Req.GetResponse()
            $Code = [int]$Resp.StatusCode
            $Resp.Close()
            [PSCustomObject]@{ Status = $Code; Erro = $null }
        } catch [System.Net.WebException] {
            $Code = 0
            if ($null -ne $_.Exception.Response) { $Code = [int]$_.Exception.Response.StatusCode }
            [PSCustomObject]@{ Status = $Code; Erro = $_.Exception.Message }
        } catch {
            [PSCustomObject]@{ Status = 0; Erro = $_.Exception.Message }
        }
    } -ArgumentList "$BaseUrl/inscricoes", $BodyJson
}

$Jobs | Wait-Job | Out-Null
$RespostasJobs = @($Jobs | Receive-Job)
$Jobs | Remove-Job -Force
$RelogioConcorrencia.Stop()

$Confirmadas = @($RespostasJobs | Where-Object { $_.Status -ge 200 -and $_.Status -lt 300 }).Count
$Rejeitadas = @($RespostasJobs | Where-Object { $_.Status -ge 400 -and $_.Status -lt 500 }).Count
$ErrosServidor = @($RespostasJobs | Where-Object { $_.Status -ge 500 -or $_.Status -eq 0 }).Count

$CapacidadeRespeitada = ($Confirmadas -le $Capacidade)
$ResultadoConcorrencia = ($Confirmadas -eq $Capacidade -and $Rejeitadas -eq ($Carga - $Capacidade) -and $ErrosServidor -eq 0)

Registrar-Teste -Nome "T04 - Lock Pessimista & Capacidade" -Aprovado $ResultadoConcorrencia -Detalhe "Aprovadas: $Confirmadas | Rejeitadas: $Rejeitadas | Erros 5xx/0: $ErrosServidor" -TempoMs $RelogioConcorrencia.ElapsedMilliseconds
Registrar-Teste -Nome "T04 - Bloqueio Absoluto de Overbooking" -Aprovado $CapacidadeRespeitada -Detalhe "Vagas Max: $Capacidade | Confirmadas: $Confirmadas"

# ---------------------------------------------------------------------------
# T05 - DUPLICIDADE DE INSCRIÇÃO
# ---------------------------------------------------------------------------
Write-Host "`n[T05] Testando restrição de duplicidade..." -ForegroundColor Cyan
$EventoDup = Invoke-Api -Metodo POST -Rota "/eventos" -Body @{
    titulo            = "$Prefixo Evento Duplicidade $Timestamp"
    descricao         = "Teste de duplicidade com vaga isolada"
    data_inicio       = (Get-Date).AddDays(31).ToString("yyyy-MM-dd HH:mm:ss")
    data_fim          = (Get-Date).AddDays(31).AddHours(4).ToString("yyyy-MM-dd HH:mm:ss")
    capacidade_maxima = 3
}

if ($EventoDup.Sucesso -and $EventoDup.Dados.id) {
    $IdDup = $EventoDup.Dados.id
    Invoke-Api -Metodo PATCH -Rota "/eventos/$IdDup/abrir" | Out-Null
    $PartDupId = $Participantes[0].Id
    $BodyDup = @{ participante_id = $PartDupId; evento_id = $IdDup }

    $Primeira = Invoke-Api -Metodo POST -Rota "/inscricoes" -Body $BodyDup
    $Segunda = Invoke-Api -Metodo POST -Rota "/inscricoes" -Body $BodyDup

    $DuplicidadeBloqueada = ($Primeira.Sucesso -and -not $Segunda.Sucesso -and $Segunda.Status -ge 400 -and $Segunda.Status -lt 500)
    Registrar-Teste -Nome "T05 - Inscrição Duplicada Rejeitada" -Aprovado $DuplicidadeBloqueada -Detalhe "1ª Req: HTTP $($Primeira.Status) | 2ª Req: HTTP $($Segunda.Status)" -TempoMs $Segunda.TempoMs
} else {
    Registrar-Teste -Nome "T05 - Inscrição Duplicada Rejeitada" -Aprovado $false -Detalhe "Falha ao criar evento auxiliar de duplicidade"
}

# ---------------------------------------------------------------------------
# T06 - VALIDAÇÃO DE ENTRADAS (PAYLOADS INVÁLIDOS)
# ---------------------------------------------------------------------------
Write-Host "`n[T06] Testando validação de campos obrigatórios..." -ForegroundColor Cyan
$Invalido = Invoke-Api -Metodo POST -Rota "/eventos" -Body @{ descricao = "Evento sem titulo e datas" }
$DadosRejeitados = (-not $Invalido.Sucesso -and $Invalido.Status -ge 400 -and $Invalido.Status -lt 500)
Registrar-Teste -Nome "T06 - Rejeição de Payload Inválido" -Aprovado $DadosRejeitados -Detalhe "HTTP $($Invalido.Status)" -TempoMs $Invalido.TempoMs

# ---------------------------------------------------------------------------
# T07 - AUDITORIA DE RELATÓRIO DE EVENTOS LOTADOS
# ---------------------------------------------------------------------------
Write-Host "`n[T07] Conferindo consistência do relatório..." -ForegroundColor Cyan
$Relatorio = Invoke-Api -Metodo GET -Rota "/relatorios/eventos-lotados"
$EventoRelatorio = $null

if ($Relatorio.Sucesso -and $null -ne $Relatorio.Dados) {
    $EventoRelatorio = @($Relatorio.Dados | Where-Object { $_.evento_id -eq $EventoId }) | Select-Object -First 1
}

$RelatorioCorreto = ($null -ne $EventoRelatorio -and [int]$EventoRelatorio.inscritos_confirmados -eq $Capacidade)
Registrar-Teste -Nome "T07 - Consistência do Relatório de Lotados" -Aprovado $RelatorioCorreto -Detalhe "Capacidade: $Capacidade | Relatório Registrou: $($EventoRelatorio.inscritos_confirmados)" -TempoMs $Relatorio.TempoMs

# ---------------------------------------------------------------------------
# T08 - ESTABILIDADE GERAL DA APLICAÇÃO
# ---------------------------------------------------------------------------
Write-Host "`n[T08] Verificando ausência de erros 5xx de servidor..." -ForegroundColor Cyan
$Erros5xxCount = @($Resultados | Where-Object { $_.Detalhe -match "HTTP 5\d\d" }).Count + $ErrosServidor
Registrar-Teste -Nome "T08 - Ausência de Crash/Erros 500" -Aprovado ($Erros5xxCount -eq 0) -Detalhe "Total de Erros de Servidor (5xx/0): $Erros5xxCount"

# ---------------------------------------------------------------------------
# 4. CONSOLIDAÇÃO DOS DADOS E EVIDÊNCIAS
# ---------------------------------------------------------------------------
$Fim = Get-Date
$Duracao = [math]::Round(($Fim - $Inicio).TotalSeconds, 2)
$Percentual = if ($Resultados.Count -gt 0) { [math]::Round(($script:TotalAprovados / $Resultados.Count) * 100, 2) } else { 0 }
$StatusFinal = if ($script:TotalFalhas -eq 0) { "APROVADO" } else { "REPROVADO" }

$Resumo = [PSCustomObject]@{
    Projeto               = "EduConnect API"
    Banco                 = "MySQL 8.0"
    Framework             = "FastAPI"
    DataExecucao          = $Inicio.ToString("yyyy-MM-dd HH:mm:ss")
    DuracaoSegundos       = $Duracao
    TotalTestes           = $Resultados.Count
    Aprovados             = $script:TotalAprovados
    Reprovados            = $script:TotalFalhas
    PercentualAprovacao   = $Percentual
    CargaSimultanea       = $Carga
    CapacidadeEvento      = $Capacidade
    InscricoesConfirmadas = $Confirmadas
    InscricoesRejeitadas  = $Rejeitadas
    ErrosServidor         = $ErrosServidor
    ResultadoFinal        = $StatusFinal
}

$NomeArquivo = "EduConnect_$Timestamp"

$Resultados | Export-Csv -Path "$PastaRelatorios\$NomeArquivo.csv" -NoTypeInformation -Encoding UTF8
$Resumo | ConvertTo-Json -Depth 10 | Set-Content "$PastaRelatorios\$NomeArquivo.json" -Encoding UTF8

$RowsHtml = foreach ($r in $Resultados) {
    $Cor = if ($r.Resultado -eq "APROVADO") { "#d4edda" } else { "#f8d7da" }
    $TextoCor = if ($r.Resultado -eq "APROVADO") { "#155724" } else { "#721c24" }
    "<tr>
        <td>$($r.Teste)</td>
        <td style='background-color: $Cor; color: $TextoCor; font-weight: bold;'>$($r.Resultado)</td>
        <td>$($r.Detalhe)</td>
        <td>$($r.TempoMs) ms</td>
        <td>$($r.Data)</td>
     </tr>"
}

$Html = @"
<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <title>EduConnect API - Relatório de Auditoria</title>
    <style>
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; margin: 40px; background-color: #f4f7f6; color: #333; }
        .card { background: white; padding: 25px; border-radius: 8px; box-shadow: 0 4px 8px rgba(0,0,0,0.1); margin-bottom: 25px; }
        h1 { color: #17365d; margin-top: 0; }
        h2 { color: #2c3e50; border-bottom: 2px solid #17365d; padding-bottom: 8px; }
        .grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 15px; margin-bottom: 20px; }
        .metric { background: #eef2f5; padding: 15px; border-radius: 6px; text-align: center; }
        .metric-title { font-size: 12px; color: #666; text-transform: uppercase; }
        .metric-value { font-size: 22px; font-weight: bold; color: #17365d; }
        table { border-collapse: collapse; width: 100%; margin-top: 15px; background: white; }
        th, td { padding: 12px; text-align: left; border-bottom: 1px solid #ddd; }
        th { background: #17365d; color: white; }
        tr:hover { background-color: #f5f5f5; }
    </style>
</head>
<body>
    <div class="card">
        <h1>EDUCONNECT API — RELATÓRIO DE AUDITORIA E TESTES</h1>
        <p><strong>Projeto:</strong> EduConnect (FastAPI + MySQL 8.0) | <strong>Data da Execução:</strong> $($Inicio.ToString("dd/MM/yyyy HH:mm:ss"))</p>
        
        <div class="grid">
            <div class="metric"><div class="metric-title">Resultado Final</div><div class="metric-value">$StatusFinal</div></div>
            <div class="metric"><div class="metric-title">Aproveitamento</div><div class="metric-value">$Percentual%</div></div>
            <div class="metric"><div class="metric-title">Duração Total</div><div class="metric-value">${Duracao}s</div></div>
            <div class="metric"><div class="metric-title">Carga Concorrente</div><div class="metric-value">$Carga / $Capacidade</div></div>
        </div>
    </div>

    <div class="card">
        <h2>Detalhamento das Evidências de Teste</h2>
        <table>
            <thead>
                <tr>
                    <th>Caso de Teste</th>
                    <th>Resultado</th>
                    <th>Detalhe Técnico</th>
                    <th>Tempo de Resposta</th>
                    <th>Timestamp</th>
                </tr>
            </thead>
            <tbody>
                $($RowsHtml -join "`n")
            </tbody>
        </table>
    </div>
</body>
</html>
"@

$Html | Set-Content "$PastaRelatorios\$NomeArquivo.html" -Encoding UTF8

# ---------------------------------------------------------------------------
# 5. RESUMO FINAL
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "          RESULTADO FINAL LAB             " -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Total de Testes Executados: $($Resultados.Count)"
Write-Host "Aprovados: $script:TotalAprovados" -ForegroundColor Green
Write-Host "Reprovados: $script:TotalFalhas" -ForegroundColor Red
Write-Host "Aproveitamento Geral: $Percentual%"
Write-Host "Duração da Execução: ${Duracao}s"
Write-Host ""

if ($StatusFinal -eq "APROVADO") {
    Write-Host ">>> SISTEMA APROVADO COM 100% DE INTEGRIDADE E CONTROLE DE CONCORRÊNCIA! <<<" -ForegroundColor Green
} else {
    Write-Host ">>> ATENÇÃO: SISTEMA APRESENTOU FALHAS NOS TESTES! <<<" -ForegroundColor Red
}

Write-Host ""
Write-Host "Evidências salvas em: $PastaRelatorios" -ForegroundColor Cyan
$Resumo | Format-List

if ($script:TotalFalhas -gt 0) { exit 1 } else { exit 0 }