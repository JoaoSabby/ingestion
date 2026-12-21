#' @title Validar o lote importado contra a tabela de destino
#'
#' @usage
#' ValidateTableBatch(dataCount, uniqueKey)
#'
#' @description
#' Nó da fase Validation. Valida o lote importado como um todo: no `MERGE` o arquivo não
#' pode ser de mês anterior ao da última entrega concluída, e as linhas que repetem a chave
#' única recebem o apontamento `DUPLICATE_KEY`.
#'
#' @details
#' No `MERGE`, o mês da última entrega `CONCLUDED` da tabela é lido em
#' `DI_INGEST_MANIFEST`; arquivo de mês anterior interrompe a carga, pois voltaria a tabela
#' a uma versão anterior. A chave repetida é procurada só entre as linhas tipadas sem outro
#' apontamento, e todas as linhas da chave recebem o apontamento, com a chave em texto
#' (`col1|col2|...`) como valor observado, por
#' `duckdb_insert_data_finding_duplicate_key.sql`. A coluna nova no TXT (`EXTRA_COLUMN`) já
#' foi barrada pela \code{\link{ComposeColumnMapping}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ValidateTableBatch, code = FALSE), "ValidateTableBatch")`
#'
#' @param dataCount `tibble` devolvido por \code{\link{CheckDataCount}}.
#' @param uniqueKey `tibble` devolvido por \code{\link{ComposeUniqueKey}}, com
#'   `COLUMN_TABLE`.
#'
#' @return `dataCount` acrescido de `DUPLICATE_ROW_COUNT` (`integer64`).
#'
#' @seealso \code{\link{ComposeUniqueKey}}, \code{\link{EnrichTable}},
#'   \code{\link{CopyTableStageOracle}}
#'
#' @references
#' ISO 8000-8:2015. Data quality, Part 8: Information and data quality: Concepts and
#' measuring.
#'
#' DAMA International (2017). DAMA-DMBOK, 2nd ed., cap. 13 (Data Quality). Technics
#' Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' dataBatch <- ValidateTableBatch(
#'   dataCount = dataCount,
#'   uniqueKey = uniqueKey
#' )
#' }
#'
#' @export
ValidateTableBatch <- function(dataCount, uniqueKey){

  ## Regra do MERGE: o arquivo nao pode ser de mes anterior ao da ultima entrega concluida
  LoggerPipelineBlock("Regra do MERGE: o arquivo nao pode ser de mes anterior ao da ultima entrega concluida")

  # Ultima entrega concluida da tabela no MERGE; vazia no APPEND ou sem entrega
  lastManifest <- tibble(DATA_REFERENCIA = as_date(character(0L)))

  # No MERGE, le o mes da ultima entrega concluida
  if(dataCount$LOAD_MODE == "MERGE"){
    lastManifest <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
      filter(
        TABLE_NAME == !!dataCount$TABLE_NAME,
        INGEST_PHASE == "CONCLUDED"
      ) |>
      arrange(desc(DATA_REFERENCIA)) |>
      head(1L) |>
      select(DATA_REFERENCIA) |>
      DbCollect()
  }

  # Mes da ultima entrega concluida; vazio sem entrega
  lastMonthLoaded <- as_date(lastManifest$DATA_REFERENCIA)

  # Mes do arquivo anterior ao da ultima entrega concluida
  isOlderMonth <- (length(lastMonthLoaded) == 1L) &&
    (as_date(dataCount$DATA_REFERENCIA) < lastMonthLoaded)

  # Interrompe quando o MERGE voltaria a tabela a uma versao anterior
  if(isOlderMonth){
    cli_abort("MERGE do mês {dataCount$DATA_REFERENCIA}; última entrega: {lastMonthLoaded}.")
  }

  ## Aponta todas as linhas sem outro apontamento que repetem a chave unica da tabela
  LoggerPipelineBlock("Aponta todas as linhas sem outro apontamento que repetem a chave unica da tabela")

  # Colunas da chave entre aspas
  keyQuoted <- paste0('"', uniqueKey$COLUMN_TABLE, '"')

  # Acrescenta os apontamentos DUPLICATE_KEY a tabela de apontamentos
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_insert_data_finding_duplicate_key.sql",
    quackCatalog = "dk",
    tagsTemplate = list(
      tag_table_name = dataCount$TABLE_NAME,
      tag_key_columns = stri_flatten(
        str = paste0("t.", keyQuoted),
        collapse = ", "
      ),
      tag_key_text = paste0(
        "concat_ws('|', ",
        stri_flatten(
          str = paste0("CAST(t.", keyQuoted, " AS VARCHAR)"),
          collapse = ", "
        ),
        ")"
      )
    )
  )

  ## Conta as linhas com chave repetida
  LoggerPipelineBlock("Conta as linhas com chave repetida")
  duplicateRowCount <- Db(
    tableName = paste0("dk.INGESTION.", dataCount$TABLE_NAME, "_FINDING"),
    exibirTabela = FALSE
  ) |>
    filter(RULE == "DUPLICATE_KEY") |>
    count() |>
    DbPull("n") |>
    as.integer64()

  ## Registra a validacao do lote no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a validacao do lote no log do pipeline",
    TABLE_NAME = dataCount$TABLE_NAME,
    DUPLICATE_ROW_COUNT = as.character(duplicateRowCount)
  )

  ## Monta o lote validado: contagens e linhas com chave repetida
  LoggerPipelineBlock("Monta o lote validado: contagens e linhas com chave repetida")
  dataBatch <- dataCount |>
    mutate(DUPLICATE_ROW_COUNT = duplicateRowCount)

  # Retorna o lote validado
  return(dataBatch)
}
####
## Fim
#
