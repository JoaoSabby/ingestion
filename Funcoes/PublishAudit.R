#' @title Gravar as pendências de auditoria da entrega
#'
#' @usage
#' PublishAudit(stageExceptions)
#'
#' @description
#' Grava em `DI_INGEST_AUDIT` uma linha por linha do arquivo com apontamento, com o
#' registro bruto e os apontamentos numerados em JSON validado pelo contrato, e acrescenta
#' as contagens finais de linhas válidas e rejeitadas.
#'
#' @details
#' Etapas:
#'
#' 1. Apaga a auditoria da tabela no mês gravada por execução anterior
#'    (`oracle_delete_DI_INGEST_AUDIT.sql`); a chave é `(DATA_REFERENCIA, TABLE_NAME,
#'    LINE_NUMBER)`.
#' 1. Monta o JSON de cada linha em `dk.INGESTION.<TABELA>_AUDIT`
#'    (`duckdb_create_table_audit.sql`): `raw_record` e `findings`.
#' 1. Confere todo JSON contra o `payload_schema` de
#'    `Sources/contract_DI_INGEST_AUDIT_AUDIT_CONTENT.json` pela extensão `json_schema`
#'    (`duckdb_query_contract_invalid.sql`); JSON fora do contrato interrompe.
#' 1. Grava as linhas com o `ID_DI_INGEST_MANIFEST` (`duckdb_insert_DI_INGEST_AUDIT.sql`).
#' 1. Conta as rejeitadas (linhas com ao menos um apontamento) e as válidas,
#'   \eqn{V = T - R}, e confere a auditoria gravada com as rejeitadas.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(PublishAudit, code = FALSE), "PublishAudit")`
#'
#' @param stageExceptions `tibble` devolvido por \code{\link{ValidateTableStageOracle}},
#'   com a chave da carga, o manifesto e `TOTAL_ROW_COUNT`.
#'
#' @return `stageExceptions` com `VALID_ROW_COUNT` e `REJECTED_ROW_COUNT` finais
#'   (`integer64`).
#'
#' @seealso \code{\link{ValidateTableStageOracle}}, \code{\link{InsertTableOracle}}
#'
#' @references
#' Bray, T. (2017). RFC 8259: The JavaScript Object Notation (JSON) Data Interchange
#' Format. \url{https://www.rfc-editor.org/rfc/rfc8259}
#'
#' JSON Schema: Draft 2020-12. \url{https://json-schema.org/draft/2020-12}
#'
#' DAMA International (2017). DAMA-DMBOK, 2nd ed., cap. 13 (Data Quality). Technics
#' Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' auditTable <- PublishAudit(stageExceptions = stageExceptions)
#' }
#'
#' @export
PublishAudit <- function(stageExceptions){

  ## Apaga a auditoria da tabela no mes gravada por execucao anterior
  LoggerPipelineBlock("Apaga a auditoria da tabela no mes gravada por execucao anterior")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_delete_DI_INGEST_AUDIT.sql",
    tagsTemplate = list(
      tag_data_referencia = as.character(stageExceptions$DATA_REFERENCIA),
      tag_table_name = stageExceptions$TABLE_NAME
    )
  )

  ## Monta o JSON de cada linha com apontamento: registro bruto e apontamentos numerados
  LoggerPipelineBlock("Monta o JSON de cada linha com apontamento: registro bruto e apontamentos numerados")
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_table_audit.sql",
    quackCatalog = "dk",
    tagsTemplate = list(tag_table_name = stageExceptions$TABLE_NAME)
  )

  ## Confere todo JSON contra o contrato do BLOB
  LoggerPipelineBlock("Confere todo JSON contra o contrato do BLOB")

  # Arquivo do contrato, na pasta Sources do projeto
  contractFile <- file.path(
    dirname(tar_path_script()),
    "Sources",
    "contract_DI_INGEST_AUDIT_AUDIT_CONTENT.json"
  )

  # Linhas com JSON fora do contrato
  invalidCount <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_contract_invalid.sql",
    tagsTemplate = list(
      tag_table_name = paste0("dk.INGESTION.", stageExceptions$TABLE_NAME, "_AUDIT"),
      tag_content_column = "AUDIT_CONTENT",
      tag_contract_file = contractFile
    )
  )$N_INVALID

  # Interrompe quando algum JSON nao atende ao contrato
  if(invalidCount > 0L){
    cli_abort("{invalidCount} linha(s) da auditoria fora do contrato {.file {basename(contractFile)}}.")
  }

  ## Grava as pendencias de auditoria ligadas ao manifesto
  LoggerPipelineBlock("Grava as pendencias de auditoria ligadas ao manifesto")
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_insert_DI_INGEST_AUDIT.sql",
    tagsTemplate = list(
      tag_oracle_schema = Sys.getenv("ORACLE_DB_NAME"),
      tag_table_name = stageExceptions$TABLE_NAME,
      tag_data_referencia = as.character(stageExceptions$DATA_REFERENCIA),
      tag_manifest_id = stageExceptions$ID_DI_INGEST_MANIFEST
    )
  )

  ## Conta as linhas lidas, validas e rejeitadas da entrega
  LoggerPipelineBlock("Conta as linhas lidas, validas e rejeitadas da entrega")

  # Linhas com ao menos um apontamento: leitura, conversao, codificacao, mes, chave repetida e constraints
  rejectedRowCount <- Db(
    tableName = paste0("dk.INGESTION.", stageExceptions$TABLE_NAME, "_AUDIT"),
    exibirTabela = FALSE
  ) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  # Linhas sem apontamento
  validRowCount <- stageExceptions$TOTAL_ROW_COUNT - rejectedRowCount

  ## Confere a auditoria gravada
  LoggerPipelineBlock("Confere a auditoria gravada")

  # Pendencias gravadas da tabela no mes
  auditRowCount <- Db("DI_INGEST_AUDIT", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!stageExceptions$DATA_REFERENCIA,
      TABLE_NAME == !!stageExceptions$TABLE_NAME
    ) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  # Interrompe quando a auditoria nao tem uma linha por linha rejeitada
  if(auditRowCount != rejectedRowCount){
    cli_abort("Auditoria com {auditRowCount} linhas; esperado {rejectedRowCount}.")
  }

  ## Registra as contagens no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra as contagens no log do pipeline",
    TABLE_NAME = stageExceptions$TABLE_NAME,
    TOTAL_ROW_COUNT = as.character(stageExceptions$TOTAL_ROW_COUNT),
    VALID_ROW_COUNT = as.character(validRowCount),
    REJECTED_ROW_COUNT = as.character(rejectedRowCount)
  )

  ## Monta a auditoria gravada: _STAGE validada e contagens finais da entrega
  LoggerPipelineBlock("Monta a auditoria gravada: _STAGE validada e contagens finais da entrega")
  auditTable <- stageExceptions |>
    mutate(
      VALID_ROW_COUNT = validRowCount,
      REJECTED_ROW_COUNT = rejectedRowCount
    )

  # Retorna a auditoria gravada com as contagens da entrega
  return(auditTable)
}
####
## Fim
#
