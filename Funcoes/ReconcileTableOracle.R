#' @title Conferir a carga na tabela oficial (R3)
#'
#' @usage
#' ReconcileTableOracle(insertedTable)
#'
#' @description
#' Confere a carga gravada no Oracle: o manifesto deve estar na fase \code{LOADED}, as
#' linhas carregadas não podem passar das válidas e, no \code{APPEND}, a partição do
#' mês deve ter exatamente as linhas carregadas.
#'
#' @details
#' As linhas carregadas \eqn{L} vêm do manifesto, gravadas na mesma transação da carga.
#' No \code{APPEND} vale \eqn{L = V = P}, em que \eqn{V} são as linhas válidas e
#' \eqn{P} as linhas da partição, contadas pelo template
#' \code{oracle_query_table_partition_count.sql}. No \code{MERGE}, a linha igual não é
#' tocada, e vale \eqn{L \le V}. Qualquer divergência interrompe a carga com
#' \code{cli_abort()}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ReconcileTableOracle, code = FALSE), "ReconcileTableOracle")`
#'
#' @param insertedTable \code{tibble} devolvido por \code{\link{InsertTableOracle}}.
#'
#' @return O \code{insertedTable} sem \code{PARTITION_QUERY} e acrescido de
#'   \code{LOADED_ROW_COUNT}.
#'
#' @seealso \code{\link{InsertTableOracle}}, \code{\link{SealTableOracle}}
#'
#' @references
#' DAMA International (2017). DAMA-DMBOK, 2nd ed., cap. 8 (Data Integration and
#' Interoperability). Technics Publications.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' reconciledTable <- ReconcileTableOracle(insertedTable = insertedTable)
#' }
#'
#' @export
ReconcileTableOracle <- function(insertedTable){

  ## Le as linhas carregadas registradas no manifesto pela mesma transacao da carga
  LoggerPipelineBlock("Le as linhas carregadas registradas no manifesto pela mesma transacao da carga")

  # Fase e linhas carregadas do manifesto da entrega
  loadedManifest <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!insertedTable$DATA_REFERENCIA,
      TABLE_NAME == !!insertedTable$TABLE_NAME
    ) |>
    select(
      INGEST_PHASE,
      LOADED_ROW_COUNT
    ) |>
    DbCollect()

  # Manifesto na fase LOADED
  isLoaded <- identical(
    x = loadedManifest$INGEST_PHASE,
    y = "LOADED"
  )

  # Interrompe quando a carga nao foi registrada no manifesto
  if(!isLoaded){
    cli_abort("Manifesto de {.val {insertedTable$TABLE_NAME}} em {insertedTable$DATA_REFERENCIA} fora da fase LOADED.")
  }

  # Linhas inseridas no APPEND ou inseridas e atualizadas no MERGE
  loadedRowCount <- as.integer64(loadedManifest$LOADED_ROW_COUNT)

  ## R3: no APPEND, carregadas = validas = linhas da particao do mes; no MERGE, a linha igual nao e tocada, e carregadas <= validas
  LoggerPipelineBlock("R3: no APPEND, carregadas = validas = linhas da particao do mes; no MERGE, a linha igual nao e tocada, e carregadas <= validas")

  # Carregadas diferentes das validas no APPEND ou acima delas no MERGE
  hasLoadedDifference <- fifelse(
    test = insertedTable$LOAD_MODE == "APPEND",
    yes = loadedRowCount != insertedTable$VALID_ROW_COUNT,
    no = loadedRowCount > insertedTable$VALID_ROW_COUNT
  )

  # Interrompe quando as carregadas divergem das validas
  if(hasLoadedDifference){
    cli_abort("R3: {loadedRowCount} linhas carregadas; válidas {insertedTable$VALID_ROW_COUNT}.")
  }

  # Linhas na particao do mes; no MERGE a particao acumula e nao e comparada
  partitionRowCount <- loadedRowCount

  # No APPEND, conta as linhas da particao do mes no Oracle
  if(insertedTable$LOAD_MODE == "APPEND"){
    partitionRowCount <- DuckdbOracleQueryTemplate(
      fileTemplate = "oracle_query_table_partition_count.sql",
      tagsTemplate = list(
        tag_table_name = insertedTable$TABLE_NAME,
        tag_partition_query = insertedTable$PARTITION_QUERY
      )
    )$N_ROWS |>
      as.integer64()
  }

  # Interrompe quando a particao do mes diverge das linhas carregadas
  if(partitionRowCount != loadedRowCount){
    cli_abort("R3: partição com {partitionRowCount} linhas; carregadas {loadedRowCount}.")
  }

  ## Monta a carga conferida: chave da carga, tabela, particao e linhas carregadas
  LoggerPipelineBlock("Monta a carga conferida: chave da carga, tabela, particao e linhas carregadas")
  reconciledTable <- insertedTable |>
    mutate(LOADED_ROW_COUNT = loadedRowCount) |>
    select(-PARTITION_QUERY)

  # Retorna a carga conferida
  return(reconciledTable)
}
####
## Fim
#
