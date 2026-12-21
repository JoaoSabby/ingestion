#' @title Ingerir as tabelas do mês corrente
#'
#' @usage
#' IngestCurrent()
#'
#' @description
#' Executa a ingestão do mês corrente: trava a ingestão, carrega a configuração, monta a
#' lista de ZIPs da entrada, registra a execução e roda um pipeline \code{targets} por
#' tabela ainda não processada, em sequência, arquivando os ZIPs quando todas as tabelas
#' concluem.
#'
#' @details
#' A trava de \code{\link{CreateIngestionLock}} é criada antes de tudo em
#' \code{<path_store>/pipeline.lock}, com o caminho lido direto do \code{config.yaml} por
#' \code{\link{ReadYamlFile}}, porque a configuração ainda não foi carregada e outra
#' execução pode estar usando o armazenamento da configuração. A trava é liberada por
#' \code{on.exit(DirDelete(lockPath))}. Em seguida, a configuração é limpa por
#' \code{ConfigReset()} e gravada por \code{\link{ConfigPipeline}}.
#'
#' Sem ZIP na entrada, a função devolve \code{FALSE}. O período corrente é definido por
#' \code{\link{DefineIngestCurrent}}, e as tabelas qualificadas, por
#' \code{\link{ComposeIngestionTableList}}. O pipeline só recebe o que ainda não foi
#' totalmente processado: a tabela com manifesto final no mês em
#' \code{DI_INGEST_MANIFEST} (\code{CONCLUDED} ou \code{REGISTERED}) sai por
#' \code{anti_join} pelo \code{TABLE_NAME}. Sem tabela restante, com os ZIPs do mês ainda na
#' entrada, a função interrompe com \code{cli_abort()} antes de registrar a execução.
#'
#' A execução recebe um UUID v7 (\code{ingest_run_id}), registrado em
#' \code{DI_INGEST_RUN} por \code{\link{Publish_DI_INGEST_RUN}}; o processo
#' \code{IngestCurrent} fica em \code{ingest_process} para o log do pipeline. Cada tabela
#' é processada por \code{\link{RunPipeline}}, uma por vez, e o resultado de cada uma fica
#' no Ingestion Report do seu store. Se alguma tabela falhar, os ZIPs permanecem na
#' entrada e a função interrompe com \code{cli_abort()}; caso contrário,
#' \code{\link{ArchiveCurrentSourceZips}} os arquiva.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(IngestCurrent, code = FALSE), "IngestCurrent")`
#'
#' @return \code{tibble} com o resultado de cada tabela processada, ou \code{FALSE}
#'   quando não há ZIP na entrada.
#'
#' @seealso \code{\link{RunPipeline}}, \code{\link{IngestBackup}},
#'   \code{\link{BuildPipeline}}, \code{\link{Publish_DI_INGEST_RUN}}
#'
#' @references
#' Landau, W. M. (2021). The targets R package: a dynamic Make-like function-oriented
#' pipeline toolkit for reproducibility and high-performance computing. Journal of Open
#' Source Software, 6(57), 2959. \url{https://doi.org/10.21105/joss.02959}
#'
#' DAMA International (2017). DAMA-DMBOK: Data Management Body of Knowledge, 2nd ed.,
#' cap. 8 (Data Integration and Interoperability). Technics Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ingestionResults <- IngestCurrent()
#' }
#'
#' @export
IngestCurrent <- function(){

  ## Trava a ingestao antes de alterar a configuracao, que outra execucao pode estar usando

  # Pasta da trava no store, com o caminho lido direto do arquivo de configuracao
  lockPath <- CreateIngestionLock(
    lockDescription = "IngestCurrent",
    lockPath = file.path(ReadYamlFile("Sources/config.yaml")$path_store, "pipeline.lock")
  )

  # Libera a trava ao final da ingestao, mesmo com erro
  on.exit(DirDelete(lockPath), add = TRUE)

  # Informa a trava criada
  cli_progress_message("Bloqueio de pipeline em execução em {col_yellow(lockPath)}")

  ## Inicializa e carrega as configuracoes (config.yaml)

  # Limpa o armazenamento da configuracao
  ConfigReset()

  # Grava as configuracoes iniciais do projeto
  ConfigPipeline()

  # Schema Oracle das tabelas do projeto, lido pelos nos de carga e publicacao
  if(!nzchar(Sys.getenv("GPC_ORACLE_DB_SCHE"))){
    cli_abort("Defina {.envvar GPC_ORACLE_DB_SCHE} no {.file .Renviron} (schema Oracle, ex. BDQ).")
  }

  ## Monta tabela de zips para processar

  # Informa a busca dos ZIPs
  cli_progress_message(
    "Busca arquivos zips disponíveis para extração de txt das tabelas {.file ./Sources/config.yaml}"
  )

  # ZIPs disponiveis na entrada
  zipFilesTable <- GenerateZipFilesTable()

  # Informa a quantidade de ZIPs
  cli_progress_message("Há {nrow(zipFilesTable)} arquivos zip")

  # Lista os ZIPs encontrados
  cli_verbatim(col_silver(capture.output(print(
    x = zipFilesTable,
    n = Inf
  ))))

  # Se nao possui zips para processar
  if(nrow(zipFilesTable) == 0L){
    return(FALSE)
  }

  ## Definicao do periodo corrente de ingestao

  # Define o mes de referencia da ingestao e o grava na configuracao
  DefineIngestCurrent(zipFilesTable)

  # Mes de referencia da ingestao
  dataReferencia <- ConfigGet("data_referencia")

  # Informa o mes de referencia
  cli_progress_message("Data de referência {col_yellow(dataReferencia)} para processamento")

  ## Tabelas que ainda nao foram totalmente processadas no mes

  # Tabelas com manifesto final no mes, que nao entram no pipeline
  concludedTables <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
    filter(
      INGEST_PHASE %in% c("CONCLUDED", "REGISTERED"),
      DATA_REFERENCIA == dataReferencia
    ) |>
    distinct(TABLE_NAME) |>
    DbCollect()

  # Pasta do mes no store (AAAAMMDD)
  storeMonth <- str_remove_all(
    string = ConfigGet("data_referencia_edit"),
    pattern = "-"
  )

  # Tabelas com ZIP no mes, fora as concluidas, com o store de cada uma
  ingestionTableList <- ComposeIngestionTableList(zipFilesTable) |>
    anti_join(
      y = concludedTables,
      by = "TABLE_NAME"
    ) |>
    mutate(
      STORE_PIPELINE = file.path(
        ConfigGet("path_store"),
        storeMonth,
        TABLE_NAME
      )
    )

  # Informa a quantidade de tabelas
  cli_progress_message(
    "Há {col_yellow(nrow(ingestionTableList))} tabela(?s) para processamento"
  )

  # Interrompe quando todas as tabelas do mes ja estao concluidas e os ZIPs seguem na entrada
  if(nrow(ingestionTableList) == 0L){
    cli_abort(
      "Todas as tabelas do mês {dataReferencia} já estão concluídas, mas os ZIPs do mês seguem na entrada; mova-os para o backup.",
      call = caller_env()
    )
  }

  ## Registro da execucao

  # Grava o processo, que identifica a execucao no log do pipeline
  ConfigSet(
    configKey = "ingest_process",
    configValue = "IngestCurrent"
  )

  # Identificador UUIDv7 gerado no DuckDB
  ingestRunId <- DuckdbGetQueryTemplate("duckdb_query_uuidv7.sql")$ID

  # Informa o identificador da execucao
  cli_progress_message("ID de execução {col_yellow(ingestRunId)}")

  # Grava o identificador no armazenamento da configuracao
  ConfigSet(
    configKey = "ingest_run_id",
    configValue = ingestRunId
  )

  # Registra a execucao no Oracle antes dos pipelines, que apontam para ela
  Publish_DI_INGEST_RUN(
    dataReferencia = dataReferencia,
    ingestRunId = ingestRunId,
    sourceKind = "CURRENT",
    runReason = "NEW_MONTH"
  )

  # Informa o mes e a execucao
  cli_inform("IngestCurrent do mês {ConfigGet('data_referencia_edit')}; execução {ingestRunId}.")

  ## Processamento do pipeline de cada ingestao de tabela

  # Uma tabela por elemento, pelo nome da tabela
  ingestionTables <- split(
    x = ingestionTableList,
    f = ingestionTableList$TABLE_NAME
  )

  # Pipeline de cada tabela, em sequencia; o erro fatal interrompe a ingestao
  ingestionResults <- try_fetch(
    expr = map(
      .x = ingestionTables,
      .f = RunPipeline
    ) |>
      bind_rows(),
    error = function(pipelineError){
      cli_abort(
        "Erro fatal no processamento dos pipelines das tabelas.",
        parent = pipelineError,
        call = caller_env()
      )
    }
  )

  # Adiciona o identificador da execucao
  ingestionResults$ID_DI_INGEST_RUN <- ingestRunId

  ## Mantem os ZIPs na entrada quando alguma tabela falhou

  # Quantidade de tabelas com falha
  failCount <- sum(ingestionResults$LOAD_STATUS == "FAIL")

  # Nome e motivo de cada tabela com falha
  failDetails <- ingestionResults |>
    filter(
      LOAD_STATUS == "FAIL"
    ) |>
    mutate(
      FAIL_DETAIL = paste0(TABLE_NAME, ": ", MESSAGE)
    ) |>
    pull(FAIL_DETAIL) |>
    str_flatten(collapse = "; ")

  # Interrompe sem transferir os ZIPs para o backup
  if(failCount > 0L){
    cli_abort(
      "Ingestão com {failCount} falha{?s}; os ZIPs permanecem na entrada. {failDetails}",
      call = caller_env()
    )
  }

  # Transfere zip em backup
  ArchiveCurrentSourceZips(zipFilesTable)

  # Retorna resultados do pipeline
  return(ingestionResults)
}
####
## Fim
#
