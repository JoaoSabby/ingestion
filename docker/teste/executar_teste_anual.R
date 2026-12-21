#' @title Roteiro do teste anual
#'
#' @description
#' Roda a `IngestCurrent` mês a mês sobre um ano de dados (2026) de sete tabelas, com
#' meses perfeitos e meses com violações variadas, e confere cargas, auditoria e o
#' acompanhamento pelo Voilà.
#'
#' @details
#' Executado a partir da pasta do projeto, depois do `docker/teste/preparar_teste.R`, que
#' recria as tabelas:
#'
#' ```bash
#'
#' Rscript docker/teste/preparar_teste.R
#' Rscript docker/teste/executar_teste_anual.R
#'
#' ```
#'
#' 1. Esvazia a entrada e, na `DI_INGEST_MAPPING`, suspende as tabelas do teste
#'     integrado e qualifica as sete do teste anual, nos mesmos lotes 1 e 2.
#' 1. Para cada mês, grava os ZIPs `bdqv01` e `bdqv02` com as linhas de
#'     `docker/teste/dados_teste_anual.R` e roda a `IngestCurrent`, que liga o Voilà pelo
#'     `voilatargets` em cada pipeline.
#' 1. Confere no Voilà o estado final de cada tabela (`CheckVoilaProgress()`).
#' 1. No mês em que a tabela passa do limite de 2% de propósito, regrava o ZIP sem as
#'     violações e roda de novo: só a tabela que falhou é reprocessada.
#' 1. Falha inesperada fica registrada, o ZIP que sobrou sai da entrada e o ano segue.
#' 1. Ao fim, confere no Oracle as linhas de cada mês, a auditoria e o tratamento de
#'     texto, imprime o resumo, devolve o estágio de cada tabela na `DI_INGEST_MAPPING` e
#'     para com erro se alguma conferência falhou.
#'
#' A `TST_LANCAMENTO_DIARIO` é exploratória: o layout não traz `DATA_REFERENCIA`,
#' que no Oracle é coluna virtual. O resultado dela aparece no resumo, sem conferência.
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

# Funcoes auxiliares e dados do teste
source("docker/teste/WriteTestZip.R")
source("docker/teste/ComposeTestLayout.R")
source("docker/teste/CheckVoilaProgress.R")
source("docker/teste/dados_teste_anual.R")

## Prepara a entrada e a configuracao

# Entrada vazia e pasta dos ZIPs que sobram de falhas inesperadas
pathInput <- "/soft/bdq/data/Entrada/extratoresantigos"
pathFailed <- "/soft/bdq/data/Entrada/teste_anual_falhas"
unlink(list.files(pathInput, full.names = TRUE))
dir.create(pathFailed, showWarnings = FALSE)

# O teste exige o limite de 2% da configuracao
configLines <- readLines("/soft/bdq/link/ufrgs/gpc.ingestion/Sources/config.yaml")
stopifnot(any(grepl("^max_rejected_pct: 2$", configLines)))

# Estagio de cada tabela antes do teste, devolvido no fim para os testes seguintes
mappingStages <- DuckdbOracleQuery("SELECT TABLE_CODE, LIFECYCLE_STAGE FROM DI_INGEST_MAPPING")

# So as sete tabelas do teste anual ficam qualificadas na ingestao
DuckdbOracleExecute(paste(
  "UPDATE DI_INGEST_MAPPING SET LIFECYCLE_STAGE = CASE",
  "WHEN TABLE_CODE IN ('tstv05', 'tstv06', 'tstv07', 'tstv08', 'tstv09', 'tstv10', 'tstv11')",
  "THEN 'QUALIFIED' ELSE 'SUSPENDED' END"
))

# Grava os ZIPs do mes; as tabelas de cleanTables vao sem violacoes e, quando ha alguma,
# so os ZIPs delas sao regravados
WriteAnnualZips <- function(monthNumber, cleanTables){
  dataReferencia <- ComposeExtractorDate(ComposeMonthStart(monthNumber))
  zipNames <- unique(annualZips)
  if(length(cleanTables) > 0L){
    zipNames <- unique(annualZips[cleanTables])
  }
  walk(
    .x = zipNames,
    .f = function(zipName){
      zipTables <- names(annualZips)[annualZips == zipName]
      tableLines <- map(
        .x = zipTables,
        .f = function(tableCode){
          ComposeAnnualLines(
            tableCode = tableCode,
            monthNumber = monthNumber,
            withViolations = !(tableCode %in% cleanTables)
          )
        }
      )
      layoutLines <- map2(
        .x = annualLayouts[zipTables],
        .y = tableLines,
        .f = function(layoutColumns, txtLines){
          ComposeTestLayout(
            layoutColumns = layoutColumns,
            txtLines = txtLines,
            dataReferencia = dataReferencia
          )
        }
      )
      WriteTestZip(
        zipPath = file.path(pathInput, paste0(zipName, "_", dataReferencia, ".zip")),
        zipFiles = c(
          set_names(tableLines, paste0(zipTables, "_", dataReferencia, ".txt")),
          set_names(layoutLines, paste0(zipTables, "_", dataReferencia, "_layout.txt"))
        )
      )
    }
  )
}

# Roda a IngestCurrent e devolve os codigos das tabelas que falharam, com a mensagem
RunAnnualIngest <- function(){
  ingestError <- tryCatch(
    expr = {
      IngestCurrent()
      NULL
    },
    error = function(caughtError) caughtError
  )
  if(is.null(ingestError)){
    return(character())
  }
  errorText <- conditionMessage(ingestError)
  failedTables <- names(annualTables)[str_detect(errorText, paste0(annualTables, ":"))]
  # Erro sem tabela identificada vale para todas
  if(length(failedTables) == 0L){
    failedTables <- names(annualTables)
  }
  attr(failedTables, "message") <- errorText
  return(failedTables)
}

# Confere no Voila o estado de cada tabela da execucao; devolve a divergencia, se houver
CheckAnnualVoila <- function(tableCodes, failedTables){
  expectedStatus <- set_names(
    x = fifelse(
      test = (tableCodes %in% failedTables),
      yes = "error",
      no = "done"
    ),
    nm = tableCodes
  )
  voilaError <- tryCatch(
    expr = {
      CheckVoilaProgress(expectedStatus)
      character()
    },
    error = function(caughtError) conditionMessage(caughtError)
  )
  return(voilaError)
}

# Roda um mes e devolve as ocorrencias: falhas inesperadas, da tabela exploratoria e
# divergencias do Voila
RunAnnualMonth <- function(monthNumber){
  message("\n#### Mês ", monthNumber, " de 2026")

  # ZIPs do mes com as violacoes do plano e a carga
  WriteAnnualZips(monthNumber = monthNumber, cleanTables = character())
  failedTables <- RunAnnualIngest()
  voilaErrors <- CheckAnnualVoila(tableCodes = names(annualTables), failedTables = failedTables)

  # Tabelas que deveriam passar do limite neste mes
  expectedFailures <- annualFailures$TABLE_CODE[annualFailures$MONTH == monthNumber]
  missedFailures <- setdiff(expectedFailures, failedTables)

  # Falha esperada: ZIP regravado sem as violacoes e nova carga so do que falhou
  retryTables <- intersect(expectedFailures, failedTables)
  if(length(retryTables) > 0L){
    message("Falha esperada em ", paste(annualTables[retryTables], collapse = ", "),
      "; nova carga sem as violações.")
    WriteAnnualZips(monthNumber = monthNumber, cleanTables = retryTables)
    rerunTables <- as.character(failedTables)
    failedTables <- RunAnnualIngest()
    voilaErrors <- c(
      voilaErrors,
      CheckAnnualVoila(tableCodes = rerunTables, failedTables = failedTables)
    )
  }

  # ZIPs que sobraram na entrada saem para o mes seguinte rodar
  file.rename(
    from = list.files(pathInput, full.names = TRUE),
    to = file.path(pathFailed, list.files(pathInput))
  )

  # Ocorrencias do mes; falha que sobrou e exploratoria so na TST_LANCAMENTO_DIARIO
  monthEvents <- bind_rows(
    tibble(MONTH = monthNumber, TABLE_CODE = NA_character_, EVENT = "VOILA",
      MESSAGE = voilaErrors),
    tibble(MONTH = monthNumber, TABLE_CODE = missedFailures, EVENT = "INESPERADO",
      MESSAGE = "Deveria passar do limite de 2% e foi carregada."),
    tibble(
      MONTH = monthNumber,
      TABLE_CODE = as.character(failedTables),
      EVENT = fifelse(
        test = (as.character(failedTables) == "tstv11"),
        yes = "EXPLORATORIA",
        no = "INESPERADO"
      ),
      MESSAGE = attr(failedTables, "message") %||% character()
    )
  )

  # Retorna as ocorrencias do mes
  return(monthEvents)
}

## Roda o ano, mes a mes
annualEvents <- list_rbind(map(.x = 1:12, .f = RunAnnualMonth))

## Confere no Oracle as linhas, a auditoria e o tratamento de texto

# Linhas e violacoes esperadas de cada tabela e mes
expectedRows <- expand_grid(TABLE_CODE = names(annualTables), MONTH = 1:12) |>
  mutate(
    TABLE_NAME = annualTables[TABLE_CODE],
    TOTAL_ROWS = map2_int(
      .x = TABLE_CODE,
      .y = MONTH,
      .f = function(tableCode, monthNumber){
        length(ComposeAnnualLines(tableCode, monthNumber, withViolations = FALSE))
      }
    ),
    DATA_REFERENCIA = ComposeExtractorDate(ComposeMonthStart(MONTH))
  ) |>
  left_join(
    y = count(distinct(annualViolations, TABLE_CODE, MONTH, ROW), TABLE_CODE, MONTH,
      name = "BAD_ROWS"),
    by = c("TABLE_CODE", "MONTH")
  ) |>
  left_join(
    y = mutate(annualFailures, IS_RETRY = TRUE),
    by = c("TABLE_CODE", "MONTH")
  ) |>
  mutate(
    BAD_ROWS = coalesce(BAD_ROWS, 0L),
    IS_RETRY = coalesce(IS_RETRY, FALSE)
  )

# Linhas de cada mes nas tabelas APPEND
appendRows <- DuckdbOracleQuery(paste(
  "SELECT 'TST_PARCELA' AS TABLE_NAME, TO_CHAR(DATA_REFERENCIA, 'YYYYMMDD') AS DATA_REFERENCIA,",
  "  COUNT(*) AS LOADED_ROWS FROM BDQ.TST_PARCELA GROUP BY DATA_REFERENCIA",
  "UNION ALL SELECT 'TST_SALDO_CONTA', TO_CHAR(DATA_REFERENCIA, 'YYYYMMDD'), COUNT(*)",
  "  FROM BDQ.TST_SALDO_CONTA GROUP BY DATA_REFERENCIA",
  "UNION ALL SELECT 'TST_TRANSACAO', TO_CHAR(DATA_REFERENCIA, 'YYYYMMDD'), COUNT(*)",
  "  FROM BDQ.TST_TRANSACAO GROUP BY DATA_REFERENCIA",
  "UNION ALL SELECT 'TST_LANCAMENTO_DIARIO', TO_CHAR(DATA_REFERENCIA, 'YYYYMMDD'), COUNT(*)",
  "  FROM BDQ.TST_LANCAMENTO_DIARIO GROUP BY DATA_REFERENCIA"
))

# Linhas auditadas de cada tabela e mes
auditRows <- DuckdbOracleQuery(paste(
  "SELECT TABLE_NAME, TO_CHAR(DATA_REFERENCIA, 'YYYYMMDD') AS DATA_REFERENCIA,",
  "  COUNT(*) AS AUDIT_ROWS FROM BDQ.DI_INGEST_AUDIT GROUP BY TABLE_NAME, DATA_REFERENCIA"
))

# Resultado de cada tabela e mes ao lado do esperado
annualResult <- expectedRows |>
  left_join(y = appendRows, by = c("TABLE_NAME", "DATA_REFERENCIA")) |>
  left_join(y = auditRows, by = c("TABLE_NAME", "DATA_REFERENCIA")) |>
  mutate(
    LOAD_MODE = fifelse(
      test = (TABLE_CODE %in% c("tstv06", "tstv08", "tstv10")),
      yes = "MERGE",
      no = "APPEND"
    ),
    LOADED_ROWS = as.numeric(coalesce(LOADED_ROWS, 0)),
    AUDIT_ROWS = as.numeric(coalesce(AUDIT_ROWS, 0)),
    # Mes perfeito: tudo carregado e nada auditado; mes com violacoes: cada violacao
    # auditada (chave repetida pode reprovar as duas linhas) e o resto carregado; mes
    # que passou do limite: carga completa do arquivo regravado
    IS_OK = case_when(
      TABLE_CODE == "tstv11" ~ NA,
      IS_RETRY & LOAD_MODE == "APPEND" ~ (LOADED_ROWS == TOTAL_ROWS),
      IS_RETRY ~ TRUE,
      LOAD_MODE == "MERGE" ~ (AUDIT_ROWS == BAD_ROWS),
      .default = (AUDIT_ROWS >= BAD_ROWS) & (AUDIT_ROWS <= 2 * BAD_ROWS) &
        (LOADED_ROWS == TOTAL_ROWS - AUDIT_ROWS)
    )
  )
print(
  select(annualResult, TABLE_NAME, MONTH, TOTAL_ROWS, BAD_ROWS, LOADED_ROWS, AUDIT_ROWS, IS_OK),
  n = Inf
)

# Linhas das tabelas MERGE: todas as chaves de dezembro (o mes 2 da TST_GRUPO_GESTAO repete
# o mes 1 e as violacoes so caem em chaves ja carregadas)
mergeRows <- DuckdbOracleQuery(paste(
  "SELECT",
  "(SELECT COUNT(*) FROM BDQ.TST_GRUPO_GESTAO) AS N_GRUPO,",
  "(SELECT COUNT(*) FROM BDQ.TST_AGENCIA) AS N_AGENCIA,",
  "(SELECT COUNT(*) FROM BDQ.TST_PRODUTO) AS N_PRODUTO,",
  # Texto tratado: nenhuma minuscula, acento ou espaco duplicado nos nomes do mes 8
  "(SELECT COUNT(*) FROM BDQ.TST_AGENCIA WHERE NOME_AGENCIA <> UPPER(NOME_AGENCIA)",
  "  OR NOME_AGENCIA <> ASCIISTR(NOME_AGENCIA) OR NOME_AGENCIA LIKE '%  %'",
  "  OR NOME_AGENCIA <> TRIM(NOME_AGENCIA)) AS N_TEXTO_SUJO",
  "FROM DUAL"
))
print(mergeRows, row.names = FALSE)

# Ocorrencias do ano, com a mensagem inteira de cada uma
print(annualEvents, n = Inf)
walk(.x = annualEvents$MESSAGE, .f = message)
message("ZIPs que sobraram de falhas: ", pathFailed)

# Devolve o estagio de cada tabela, como estava antes do teste
DuckdbOracleExecute(paste(
  "UPDATE DI_INGEST_MAPPING SET LIFECYCLE_STAGE = CASE TABLE_CODE",
  stri_flatten(
    str = paste0(
      "WHEN '", mappingStages$TABLE_CODE,
      "' THEN '", mappingStages$LIFECYCLE_STAGE, "'"
    ),
    collapse = " "
  ),
  "END"
))

## Para com erro se alguma conferencia falhou
stopifnot(
  all(annualResult$IS_OK, na.rm = TRUE),
  mergeRows$N_GRUPO == 96,
  mergeRows$N_AGENCIA == 102,
  mergeRows$N_PRODUTO == 82,
  mergeRows$N_TEXTO_SUJO == 0,
  !any(annualEvents$EVENT %in% c("INESPERADO", "VOILA"))
)
message("TESTE ANUAL CONCLUIDO")

####
## Fim
#
