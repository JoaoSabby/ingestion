#' @title Roteiro do teste integrado
#'
#' @description
#' Executa o teste integrado do pipeline no ambiente Docker: prepara os dados, roda os
#' cenários com o limite de rejeição desligado e confere os resultados.
#'
#' @details
#' Executado dentro do contêiner `ludu`, a partir da pasta do projeto:
#'
#' ```bash
#'
#' docker compose exec -T ludu Rscript docker/teste/executar_teste.R
#'
#' ```
#'
#' Os cenários 1 a 6, em `executar_cenarios.R`, rejeitam linhas de propósito e rodam com
#' `max_rejected_pct` 100; a configuração original volta mesmo quando um cenário falha. O
#' cenário do limite de 2\% e o de arquivo repetido no MERGE rodam com a configuração
#' original. O cenário 8 trava as estatísticas da `TST_CONTA` para a carga falhar depois da
#' fase `LOADED` e confere que a reexecução retoma sem duplicar linhas. O cenário 9 devolve à
#' entrada o ZIP do mês já concluído e confere que a `IngestCurrent` para com mensagem
#' clara. Em cada cenário, `CheckVoilaProgress()` confere no Voilà o estado final do pipeline
#' de cada tabela processada. Ao fim, imprime `TESTE CONCLUIDO` quando todas as verificações
#' passam.
#'
#' @references
#' Nenhuma referência verificável identificada.
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Pacotes e funcoes do projeto
source("/soft/bdq/link/ufrgs/gpc.ingestion/_Setup.R")

# Funcoes auxiliares do roteiro de teste
source("docker/teste/RunExpectedError.R")
source("docker/teste/ShowOracle.R")
source("docker/teste/WriteTestZip.R")
source("docker/teste/ComposeTestLayout.R")
source("docker/teste/dados_teste.R")
source("docker/teste/CheckVoilaProgress.R")

# Configuracao original, com o limite de 2% de volta quando uma execucao interrompida o
# deixou em 100; os cenarios 1 a 6 rejeitam linhas de proposito e rodam sem limite
configLines <- stri_replace_first_regex(
  str = readLines("Sources/config.yaml"),
  pattern = "^max_rejected_pct: 100$",
  replacement = "max_rejected_pct: 2"
)
writeLines(
  stri_replace_first_regex(configLines, "^max_rejected_pct:.*$", "max_rejected_pct: 100"),
  "Sources/config.yaml"
)

# Cenarios 1 a 6; a configuracao original volta mesmo quando um cenario falha
tryCatch(
  expr = source("docker/teste/executar_cenarios.R"),
  finally = writeLines(configLines, "Sources/config.yaml")
)

message("\n#### 7. IngestCurrent: mes 2026-12, limite de 2% de rejeitadas e arquivo repetido")
stopifnot(any(grepl("^max_rejected_pct: 2$", configLines)))
# A unidade que falha deixa a _STAGE, recriada quando a unidade roda de novo; o arquivo
# repetido nao deixa a pasta dos TXT extraidos
contaLines12 <- c("1;A;12;20250115", "2;X;22;")
bordaLines12 <- c(bordaLines, "12;7;;;;", "13;8;;;;")
WriteTestZip(
  zipPath  = "/soft/bdq/data/Entrada/extratoresantigos/bdqv01_20261201.zip",
  zipFiles = list(
    tstv01_20261201.txt = contaLines12,
    tstv01_20261201_layout.txt = ComposeTestLayout(layoutConta, contaLines12, "20261201"),
    tstv03_20261201.txt = bordaLines12,
    tstv03_20261201_layout.txt = ComposeTestLayout(layoutBorda, bordaLines12, "20261201")
  )
)
limitError <- RunExpectedError("IngestCurrent acima do limite", IngestCurrent())
stopifnot(
  grepl("TST_CONTA: .*acima do limite", conditionMessage(limitError)),
  !grepl("TST_BORDA", conditionMessage(limitError))
)
CheckVoilaProgress(c(tstv01 = "error", tstv03 = "done"))
checkDecember <- DuckdbOracleQuery(paste(
  "SELECT",
  "(SELECT COUNT(*) FROM BDQ.TST_CONTA WHERE DATA_REFERENCIA = DATE '2026-12-01') AS N_CONTA_12,",
  "(SELECT COUNT(*) FROM BDQ.DI_INGEST_MANIFEST WHERE TABLE_NAME = 'TST_CONTA'",
  "  AND DATA_REFERENCIA = DATE '2026-12-01' AND INGEST_PHASE = 'VALIDATED') AS N_VALIDATED,",
  "(SELECT COUNT(*) FROM BDQ.DI_INGEST_AUDIT WHERE TABLE_NAME = 'TST_CONTA'",
  "  AND DATA_REFERENCIA = DATE '2026-12-01') AS N_AUDIT_12,",
  # Arquivo repetido: manifesto de dezembro concluido com o mesmo FILE_SHA256 de novembro
  "(SELECT COUNT(*) FROM BDQ.DI_INGEST_MANIFEST d JOIN BDQ.DI_INGEST_MANIFEST n",
  "  ON n.TABLE_NAME = d.TABLE_NAME AND n.FILE_SHA256 = d.FILE_SHA256",
  "  WHERE d.TABLE_NAME = 'TST_BORDA' AND d.DATA_REFERENCIA = DATE '2026-12-01'",
  "  AND n.DATA_REFERENCIA = DATE '2026-11-01' AND d.INGEST_PHASE = 'CONCLUDED') AS N_SAME_FILE,",
  "(SELECT COUNT(*) FROM USER_TABLES WHERE TABLE_NAME LIKE '%\\_STAGE' ESCAPE '\\'",
  "  AND TABLE_NAME <> 'DI_EXCEPTION_STAGE') AS N_STAGE",
  "FROM DUAL"
))
print(checkDecember, row.names = FALSE)
stopifnot(
  checkDecember$N_CONTA_12 == 0,
  checkDecember$N_VALIDATED == 1,
  checkDecember$N_AUDIT_12 == 1,
  checkDecember$N_SAME_FILE == 1,
  checkDecember$N_STAGE == 1,
  !dir.exists(file.path(ConfigGet("path_store"), "20261201", "tstv03.TST_BORDA", "extracted_txt")),
  length(list.files("/soft/bdq/data/Entrada/extratoresantigos")) == 1L
)

message("\n#### 8. IngestCurrent: mes 2026-12, falha depois da carga e reexecucao que retoma")
# Linhas da TST_CONTA sem rejeicao
contaLines12Valid <- c("1;A;12;20250115", "2;E;22;", "3;A;6;20250101", "4;E;7,25;")
# Arquivo da TST_CONTA sem linhas rejeitadas; a TST_BORDA do mes ja esta concluida
WriteTestZip(
  zipPath = "/soft/bdq/data/Entrada/extratoresantigos/bdqv01_20261201.zip",
  zipFiles = list(
    tstv01_20261201.txt = contaLines12Valid,
    tstv01_20261201_layout.txt = ComposeTestLayout(layoutConta, contaLines12Valid, "20261201"),
    tstv03_20261201.txt = bordaLines12,
    tstv03_20261201_layout.txt = ComposeTestLayout(layoutBorda, bordaLines12, "20261201")
  )
)
# Estatisticas travadas: a coleta falha depois da insercao, com o manifesto em LOADED
DuckdbOracleExecute("BEGIN DBMS_STATS.LOCK_TABLE_STATS('BDQ', 'TST_CONTA'); END;")
statsError <- RunExpectedError("IngestCurrent com estatisticas travadas", IngestCurrent())
stopifnot(grepl("TST_CONTA: .*ORA-20005", conditionMessage(statsError)))
CheckVoilaProgress(c(tstv01 = "error"))
# Estatisticas liberadas: a reexecucao retoma a carga do mesmo arquivo sem inserir de novo
DuckdbOracleExecute("BEGIN DBMS_STATS.UNLOCK_TABLE_STATS('BDQ', 'TST_CONTA'); END;")
resultResume <- IngestCurrent()
print(resultResume)
stopifnot(
  identical(resultResume$TABLE_NAME, "TST_CONTA"),
  identical(resultResume$LOAD_STATUS, "COMPLETE"),
  identical(resultResume$MESSAGE, "REGISTERED")
)
CheckVoilaProgress(c(tstv01 = "done"))
checkResume <- DuckdbOracleQuery(paste(
  "SELECT",
  "(SELECT COUNT(*) FROM BDQ.TST_CONTA WHERE DATA_REFERENCIA = DATE '2026-12-01') AS N_CONTA_12,",
  # Manifesto unico do mes: o LOADED da execucao que falhou vira REGISTERED na retomada
  "(SELECT COUNT(*) FROM BDQ.DI_INGEST_MANIFEST WHERE TABLE_NAME = 'TST_CONTA'",
  "  AND DATA_REFERENCIA = DATE '2026-12-01' AND INGEST_PHASE = 'REGISTERED'",
  "  AND LOADED_ROW_COUNT = 4) AS N_REGISTERED,",
  "(SELECT COUNT(*) FROM USER_TABLES WHERE TABLE_NAME LIKE '%\\_STAGE' ESCAPE '\\'",
  "  AND TABLE_NAME <> 'DI_EXCEPTION_STAGE') AS N_STAGE",
  "FROM DUAL"
))
print(checkResume, row.names = FALSE)
stopifnot(
  checkResume$N_CONTA_12 == 4,
  checkResume$N_REGISTERED == 1,
  checkResume$N_STAGE == 0,
  length(list.files("/soft/bdq/data/Entrada/extratoresantigos")) == 0L
)

message("\n#### 9. IngestCurrent: ZIP de mes ja concluido de volta na entrada")
# ZIP de dezembro de novo na entrada, com as duas tabelas do mes ja concluidas
concludedZip <- "/soft/bdq/data/Entrada/extratoresantigos/bdqv01_20261201.zip"
WriteTestZip(
  zipPath = concludedZip,
  zipFiles = list(
    tstv01_20261201.txt = contaLines12Valid,
    tstv01_20261201_layout.txt = ComposeTestLayout(layoutConta, contaLines12Valid, "20261201"),
    tstv03_20261201.txt = bordaLines12,
    tstv03_20261201_layout.txt = ComposeTestLayout(layoutBorda, bordaLines12, "20261201")
  )
)
concludedError <- RunExpectedError("IngestCurrent com o mes concluido", IngestCurrent())
file.remove(concludedZip)
stopifnot(grepl("concluídas", conditionMessage(concludedError)))

## Ingestion Report: cada tabela, APPEND e MERGE, termina com o relatorio gerado

# Relatorios gravados nos stores das execucoes
reportFiles <- list.files(
  path = ConfigGet("path_store"),
  pattern = "^ingestion_report\\.html$",
  recursive = TRUE,
  full.names = TRUE
)
print(data.frame(REPORT_FILE = reportFiles, BYTES = file.size(reportFiles)), row.names = FALSE)
# Pelo menos um relatorio nao vazio por tabela de teste
reportTables <- c("TST_CONTA", "TST_CANAL", "TST_BORDA", "TST_MOVIMENTO")
stopifnot(
  all(file.size(reportFiles) > 0),
  all(vapply(
    X = reportTables,
    FUN = function(tableName) any(grepl(pattern = tableName, x = reportFiles, fixed = TRUE)),
    FUN.VALUE = logical(1)
  ))
)

## Db: nome com ponto le a tabela do DuckDB (dk, im, local e catalogo.schema.tabela),
## sem ponto le do Oracle; DbHints envolve a consulta sem mudar o resultado

# Tabela de conferencia em cada catalogo do DuckDB
for(catalogName in c("dk", "im", "memory")){
  dbExecute(
    conn = DuckdbConnection(),
    statement = paste0("CREATE OR REPLACE TABLE ", catalogName, ".main.TST_DB AS SELECT 1 AS N")
  )
}
# Cada prefixo devolve a linha da sua tabela
dbRows <- c(
  Db("dk.TST_DB", exibirTabela = FALSE) |> collect() |> nrow(),
  Db("im.TST_DB", exibirTabela = FALSE) |> collect() |> nrow(),
  Db(".TST_DB", exibirTabela = FALSE) |> collect() |> nrow(),
  Db("dk.main.TST_DB", exibirTabela = FALSE) |> collect() |> nrow(),
  Db("dk.TST_DB", exibirTabela = FALSE) |> DbHints("PARALLEL(2)") |> collect() |> nrow()
)
# Tabelas de conferencia apagadas
for(catalogName in c("dk", "im", "memory")){
  dbExecute(
    conn = DuckdbConnection(),
    statement = paste0("DROP TABLE ", catalogName, ".main.TST_DB")
  )
}
stopifnot(all(dbRows == 1L))

message("\nTESTE CONCLUIDO: todas as verificacoes passaram.")

####
## Fim
#
