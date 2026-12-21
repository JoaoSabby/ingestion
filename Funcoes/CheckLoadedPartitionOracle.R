#' @title Conferir a partição do mês já carregada no Oracle
#'
#' @usage
#' CheckLoadedPartitionOracle(targetTable)
#'
#' @description
#' No modo APPEND, confere se o mês já tem linhas na tabela de destino porque uma execução
#' anterior chegou ao `INSERT` e caiu depois dele. Nesse caso, marca os nós de carga para
#' serem dispensados, e o pipeline só sela, coleta estatísticas, grava o perfil e registra
#' o manifesto em `REGISTERED`.
#'
#' @details
#' A contagem do mês vem de `oracle_query_table_partition_count.sql`, com
#' `WHERE DATA_REFERENCIA = DATE '...'`, que não falha quando a partição ainda não existe.
#'
#' | Partição | Manifesto do mês | Ação |
#' |---|---|---|
#' | vazia | qualquer um | carga normal |
#' | com linhas | `LOADED`, com `LOADED_ROW_COUNT` igual à contagem | dispensa a carga |
#' | com linhas | outra fase, ausente ou contagem diferente | interrompe com erro |
#'
#' A conferência é segura porque o `INSERT` do APPEND e o `UPDATE` do manifesto para
#' `LOADED` acontecem numa única transação. A partição com linhas de origem desconhecida
#' pede decisão humana, porque a regra do projeto proíbe `DELETE` na tabela de destino.
#'
#' Os nós dispensados são gravados em `ConfigSet("pipeline_skipped_steps")`, lido pela
#' \code{\link{HookOuterOperation}}; fora desse caso a chave recebe `""`. No MERGE a
#' função não consulta nada.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CheckLoadedPartitionOracle, code = FALSE), "CheckLoadedPartitionOracle")`
#'
#' @param targetTable `tibble` devolvido por \code{\link{CheckTableOracle}}, com
#'   `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME` e `LOAD_MODE`.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `LOADED_PARTITION` (`TRUE` quando a carga é dispensada) e `PARTITION_ROW_COUNT`
#'   (`integer64`, linhas do mês na tabela de destino).
#'
#' @seealso \code{\link{CreateManifest}}, \code{\link{PublishManifest}},
#'   \code{\link{HookOuterOperation}}
#'
#' @references
#' Oracle (2024). Database VLDB and Partitioning Guide 19c.
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/vldbg/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' loadedPartition <- CheckLoadedPartitionOracle(targetTable = targetTable)
#' }
#'
#' @export
CheckLoadedPartitionOracle <- function(targetTable){

  ## Conta as linhas do mes na tabela de destino, so no APPEND
  LoggerPipelineBlock("Conta as linhas do mes na tabela de destino, so no APPEND")

  # Linhas do mes; no MERGE a conferencia nao se aplica
  partitionRowCount <- as.integer64(0L)

  # Mes de referencia no formato do literal DATE do Oracle
  referenceText <- as.character(targetTable$DATA_REFERENCIA)

  # Conta as linhas do mes no APPEND
  if(targetTable$LOAD_MODE == "APPEND"){
    partitionRowCount <- DuckdbOracleQueryTemplate(
      fileTemplate = "oracle_query_table_partition_count.sql",
      tagsTemplate = list(
        tag_table_name = targetTable$TABLE_NAME,
        tag_partition_query = paste0("WHERE DATA_REFERENCIA = DATE '", referenceText, "'")
      )
    )$N_ROWS |>
      as.integer64()
  }

  # Mes com linhas na tabela de destino
  hasPartitionRows <- (partitionRowCount > 0L)

  ## Confere, quando ha linhas, que vieram de uma carga anterior registrada no manifesto
  LoggerPipelineBlock("Confere, quando ha linhas, que vieram de uma carga anterior registrada no manifesto")

  # Manifesto do mes; vazio quando o mes nao tem linhas
  monthManifest <- tibble(
    INGEST_PHASE = character(0L),
    LOADED_ROW_COUNT = integer64(0L)
  )

  # Le o manifesto do mes quando ha linhas
  if(hasPartitionRows){
    monthManifest <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
      filter(
        DATA_REFERENCIA == !!targetTable$DATA_REFERENCIA,
        TABLE_NAME == !!targetTable$TABLE_NAME
      ) |>
      select(
        INGEST_PHASE,
        LOADED_ROW_COUNT
      ) |>
      DbCollect()
  }

  # Manifesto em LOADED com a mesma contagem do mes
  isLoadedManifest <- nrow(monthManifest) == 1L &&
    identical(
      x = monthManifest$INGEST_PHASE,
      y = "LOADED"
    ) &&
    isTRUE(as.integer64(monthManifest$LOADED_ROW_COUNT) == partitionRowCount)

  # Interrompe quando as linhas do mes nao vieram de uma carga registrada
  if(hasPartitionRows && !isLoadedManifest){
    cli_abort("Tabela {.val {targetTable$TABLE_NAME}} já tem {partitionRowCount} linha(s) em {referenceText} sem manifesto {.val LOADED} com a mesma contagem: a decisão é humana, porque não há DELETE na tabela de destino.")
  }

  ## Marca os nos de carga a dispensar quando a particao ja foi carregada
  LoggerPipelineBlock("Marca os nos de carga a dispensar quando a particao ja foi carregada")

  # Nenhum no dispensado na carga normal
  skippedSteps <- ""

  # Nos de extracao, leitura, validacao e carga, ja feitos pela execucao anterior
  if(hasPartitionRows){
    skippedSteps <- c(
      "sourceZipHash",
      "sourceDataFile",
      "sourceLayoutFile",
      "sourceLayout",
      "columnMapping",
      "uniqueKey",
      "sourceData",
      "dataType",
      "dataFinding",
      "sourceDate",
      "dataCount",
      "dataBatch",
      "stageTable",
      "stageExceptions",
      "auditTable",
      "insertedTable",
      "reconciledTable"
    )
  }

  # Grava os nos dispensados, lidos pela HookOuterOperation
  ConfigSet(
    configKey = "pipeline_skipped_steps",
    configValue = skippedSteps
  )

  ## Registra a conferencia no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a conferencia no log do pipeline",
    TABLE_NAME = targetTable$TABLE_NAME,
    PARTITION_ROW_COUNT = as.character(partitionRowCount),
    LOADED_PARTITION = hasPartitionRows
  )

  ## Monta a conferencia da particao: chave da carga, marca e contagem
  LoggerPipelineBlock("Monta a conferencia da particao: chave da carga, marca e contagem")
  loadedPartition <- tibble(
    TABLE_CODE = targetTable$TABLE_CODE,
    DATA_REFERENCIA = targetTable$DATA_REFERENCIA,
    TABLE_NAME = targetTable$TABLE_NAME,
    LOADED_PARTITION = hasPartitionRows,
    PARTITION_ROW_COUNT = partitionRowCount
  )

  # Retorna a conferencia da particao do mes
  return(loadedPartition)
}
####
## Fim
#
