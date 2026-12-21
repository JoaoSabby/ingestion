#' @title Coletar as estatísticas da partição carregada
#'
#' @usage
#' GatherTableStatsOracle(sealedTable, tableStructure)
#'
#' @description
#' Decide o tipo de perfil final de cada coluna e coleta as estatísticas do otimizador do
#' Oracle depois da carga, com histograma de frequência nas colunas ENUM e BINARY.
#'
#' @details
#' O tipo de perfil vem da \code{\link{ReadTableStructureOracle}}. No APPEND, as colunas de
#' texto com tipo inferido (sem annotation, CHECK, `HASH` ou `ID`) são lidas numa única
#' passada pela partição do mês (`oracle_query_table_approx_distinct.sql`): com até
#' `enum_max_distinct` distintos aproximados viram ENUM, e com exatamente dois distintos
#' S/N, Y/N ou 0/1 viram BINARY; sem valores seguem NONE. A inferência funciona também
#' quando o mês já tinha sido carregado, porque lê a partição, e não o TXT.
#'
#' A coleta usa `oracle_gather_table_stats.sql` (incremental, `AUTO_SAMPLE_SIZE`,
#' granularidade `AUTO`), com `method_opt` igual a `FOR ALL COLUMNS SIZE 1` mais
#' `FOR COLUMNS SIZE 2048 <colunas ENUM e BINARY>`.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(GatherTableStatsOracle, code = FALSE), "GatherTableStatsOracle")`
#'
#' @param sealedTable `tibble` devolvido por \code{\link{SealTableOracle}}.
#' @param tableStructure `tibble` devolvido por \code{\link{ReadTableStructureOracle}}.
#'
#' @return `sealedTable` acrescido de `COLUMN_PROFILE` (lista com o `tibble` de
#'   `COLUMN_NAME`, `PROFILE_TYPE` e `PROFILE_TYPE_SOURCE`, na ordem da tabela).
#'
#' @seealso \code{\link{SealTableOracle}}, \code{\link{PublishProfile}}
#'
#' @references
#' Oracle Database 19c PL/SQL Packages and Types Reference: DBMS_STATS.
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/arpls/DBMS_STATS.html}
#'
#' Flajolet, P.; Fusy, É.; Gandouet, O.; Meunier, F. (2007). HyperLogLog: the analysis of
#' a near-optimal cardinality estimation algorithm. DMTCS Proceedings, AofA 2007.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' tableStats <- GatherTableStatsOracle(
#'   sealedTable = sealedTable,
#'   tableStructure = tableStructure
#' )
#' }
#'
#' @export
GatherTableStatsOracle <- function(sealedTable, tableStructure){

  ## Separa o tipo de perfil de cada coluna e as colunas de texto com tipo inferido
  LoggerPipelineBlock("Separa o tipo de perfil de cada coluna e as colunas de texto com tipo inferido")

  # Tipo de perfil vindo do dicionario
  columnProfile <- tableStructure$COLUMNS[[1L]] |>
    select(
      COLUMN_NAME,
      TYPE_FAMILY,
      PROFILE_TYPE,
      PROFILE_TYPE_SOURCE
    )

  # Colunas de texto com tipo inferido; a inferencia so se aplica ao APPEND, que tem a particao do mes
  inferredColumns <- columnProfile$COLUMN_NAME[
    columnProfile$TYPE_FAMILY == "TEXT" &
      columnProfile$PROFILE_TYPE_SOURCE == "INFERRED" &
      sealedTable$LOAD_MODE == "APPEND"
  ]

  # Colunas a ler
  hasInferredColumns <- (length(inferredColumns) > 0L)

  ## Le, numa unica passada pela particao do mes, os distintos aproximados e os extremos das colunas inferidas
  LoggerPipelineBlock("Le, numa unica passada pela particao do mes, os distintos aproximados e os extremos das colunas inferidas")

  # Posicao de cada coluna inferida, base dos apelidos
  columnIndex <- seq_along(inferredColumns)

  # Coluna entre aspas
  columnQuoted <- paste0('"', inferredColumns, '"')

  # Distintos, menor e maior valor de cada coluna; sem colunas, nenhum
  distinctValues <- tibble()

  # Le a particao do mes
  if(hasInferredColumns){
    distinctValues <- DuckdbOracleQueryTemplate(
      fileTemplate = "oracle_query_table_approx_distinct.sql",
      tagsTemplate = list(
        tag_table_name = sealedTable$TABLE_NAME,
        tag_partition_query = paste0("WHERE DATA_REFERENCIA = DATE '", sealedTable$DATA_REFERENCIA, "'"),
        tag_distinct_expressions = stri_flatten(
          str = paste0(
            "APPROX_COUNT_DISTINCT(", columnQuoted, ") AS D_", columnIndex,
            ", MIN(", columnQuoted, ") AS L_", columnIndex,
            ", MAX(", columnQuoted, ") AS H_", columnIndex
          ),
          collapse = ",\n  "
        )
      )
    )
  }

  ## Classifica as colunas inferidas: BINARY nos pares conhecidos, ENUM ate o limite de distintos
  LoggerPipelineBlock("Classifica as colunas inferidas: BINARY nos pares conhecidos, ENUM ate o limite de distintos")

  # Distintos aproximados de cada coluna inferida
  distinctCount <- as.integer(unlist(distinctValues[str_c("D_", columnIndex)]))

  # Par de extremos de cada coluna, em ordem; str_c devolve vazio sem colunas inferidas
  extremePairs <- str_c(
    unlist(distinctValues[str_c("L_", columnIndex)]),
    "|",
    unlist(distinctValues[str_c("H_", columnIndex)])
  )

  # Limite de distintos para ENUM, no maximo 2048 pelo histograma FREQUENCY
  enumMaxDistinct <- ConfigGet("enum_max_distinct")

  # Tipo inferido de cada coluna
  inferredProfiles <- tibble(
    COLUMN_NAME = inferredColumns,
    INFERRED_PROFILE = fcase(
      distinctCount == 2L & extremePairs %in% c("N|S", "N|Y", "0|1"),
      "BINARY",
      distinctCount > 0L & distinctCount <= enumMaxDistinct,
      "ENUM",
      default = "NONE"
    )
  )

  # Tipo final de cada coluna
  columnProfile <- columnProfile |>
    left_join(
      y = inferredProfiles,
      by = "COLUMN_NAME"
    ) |>
    transmute(
      COLUMN_NAME,
      PROFILE_TYPE = fcoalesce(INFERRED_PROFILE, PROFILE_TYPE),
      PROFILE_TYPE_SOURCE
    )

  ## Coleta as estatisticas com histograma de frequencia nas colunas ENUM e BINARY
  LoggerPipelineBlock("Coleta as estatisticas com histograma de frequencia nas colunas ENUM e BINARY")

  # Colunas com histograma de frequencia
  frequencyColumns <- columnProfile$COLUMN_NAME[columnProfile$PROFILE_TYPE %in% c("ENUM", "BINARY")]

  # Histograma so nas colunas de frequencia
  methodOpt <- "FOR ALL COLUMNS SIZE 1"

  # Acrescenta as colunas de frequencia
  if(length(frequencyColumns) > 0L){
    methodOpt <- paste0(
      methodOpt,
      " FOR COLUMNS SIZE 2048 ",
      stri_flatten(
        str = paste0('"', frequencyColumns, '"'),
        collapse = " "
      )
    )
  }

  # Coleta as estatisticas da tabela
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_gather_table_stats.sql",
    tagsTemplate = list(
      tag_table_name = sealedTable$TABLE_NAME,
      tag_method_opt = methodOpt
    )
  )

  ## Registra a coleta no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a coleta no log do pipeline",
    TABLE_NAME = sealedTable$TABLE_NAME,
    METHOD_OPT = methodOpt
  )

  ## Monta a coleta: particao selada e tipo de perfil final de cada coluna
  LoggerPipelineBlock("Monta a coleta: particao selada e tipo de perfil final de cada coluna")
  tableStats <- sealedTable |>
    mutate(COLUMN_PROFILE = list(columnProfile))

  # Retorna a particao com estatisticas coletadas
  return(tableStats)
}
####
## Fim
#
