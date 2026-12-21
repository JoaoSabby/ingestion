#' @title Selar a partição carregada no Oracle
#'
#' @usage
#' SealTableOracle(reconciledTable, targetTable)
#'
#' @description
#' Dá à partição carregada o nome final e a coloca em modo somente leitura, protegendo
#' a carga conferida contra escrita.
#'
#' @details
#' A partição é montada a partir de `targetTable`, porque `reconciledTable` pode vir
#' dispensado quando o mês já tinha sido carregado (\code{\link{CheckLoadedPartitionOracle}});
#' `reconciledTable` só garante a ordem dos nós. No APPEND a partição é
#' `FOR (DATE '<DATA_REFERENCIA>')`, renomeada para
#' `P_<TABELA>_DATA_REFERENCIA_<AAAAMMDD>`; no MERGE é a única `P_ALL`, reaberta pelo
#' bloco da carga e selada de novo aqui. A operação usa o template
#' `oracle_alter_partition_read_only.sql`, sobre `USER_TAB_PARTITIONS`. Partições somente
#' leitura são recurso do Oracle a partir da versão 12.2.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(SealTableOracle, code = FALSE), "SealTableOracle")`
#'
#' @param reconciledTable `tibble` devolvido por \code{\link{ReconcileTableOracle}}.
#' @param targetTable `tibble` devolvido por \code{\link{CheckTableOracle}}.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `LOAD_MODE` e `PARTITION_NAME`.
#'
#' @seealso \code{\link{ReconcileTableOracle}}, \code{\link{GatherTableStatsOracle}}
#'
#' @references
#' Oracle (2024). VLDB and Partitioning Guide 19c: Read-Only Partitions.
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/vldbg/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sealedTable <- SealTableOracle(
#'   reconciledTable = reconciledTable,
#'   targetTable = targetTable
#' )
#' }
#'
#' @export
SealTableOracle <- function(reconciledTable, targetTable){

  ## Define a particao da carga: a do mes no APPEND e a unica P_ALL no MERGE
  LoggerPipelineBlock("Define a particao da carga: a do mes no APPEND e a unica P_ALL no MERGE")

  # Carga por mes de referencia
  isAppend <- (targetTable$LOAD_MODE == "APPEND")

  # Particao a renomear: a do mes no APPEND e a P_ALL no MERGE
  partitionAlter <- "P_ALL"

  # Nome final da particao
  partitionName <- "P_ALL"

  # No APPEND, a particao do mes e seu nome padrao
  if(isAppend){
    partitionAlter <- paste0("FOR (DATE '", targetTable$DATA_REFERENCIA, "')")
    partitionName <- paste0(
      "P_",
      targetTable$TABLE_NAME,
      "_DATA_REFERENCIA_",
      str_remove_all(as.character(targetTable$DATA_REFERENCIA), "-")
    )
  }

  ## Nomeia a particao e a fecha para escrita
  LoggerPipelineBlock("Nomeia a particao e a fecha para escrita")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_alter_partition_read_only.sql",
    tagsTemplate = list(
      tag_table_name = targetTable$TABLE_NAME,
      tag_partition_name = partitionName,
      tag_partition_alter = partitionAlter
    )
  )

  ## Monta a particao selada: chave da carga, tabela, modo de carga e nome final da particao
  LoggerPipelineBlock("Monta a particao selada: chave da carga, tabela, modo de carga e nome final da particao")
  sealedTable <- targetTable |>
    select(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      LOAD_MODE
    ) |>
    mutate(PARTITION_NAME = partitionName)

  # Retorna a particao selada
  return(sealedTable)
}
####
## Fim
#
