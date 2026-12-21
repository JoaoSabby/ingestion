#' @title Ler os manifestos da ingestão para o relatório
#'
#' @usage
#' ReadIngestManifests()
#'
#' @description
#' Lê da \code{DI_INGEST_MANIFEST} o manifesto de cada tabela em cada mês, com tabela,
#' modo de carga e a última execução, e acrescenta o mês de referência.
#'
#' @details
#' A leitura usa o template \code{oracle_query_DI_INGEST_MANIFEST_history.sql}; o
#' manifesto é único por \code{(DATA_REFERENCIA, TABLE_NAME)}. O mês (\code{MONTH}, no
#' formato \code{AAAA-MM}) vai para o título do relatório. As contagens de linhas viram
#' número, porque servem só à exibição.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ReadIngestManifests, code = FALSE), "ReadIngestManifests")`
#'
#' @return \code{tibble} com uma linha por manifesto, nas colunas do template e mais
#'   \code{MONTH}.
#'
#' @seealso \code{\link{RenderIngestionReport}}, \code{\link{CreatePanelManifest}}
#'
#' @references
#' Nenhuma referência verificável identificada.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ingestManifests <- ReadIngestManifests()
#' }
#'
#' @export
ReadIngestManifests <- function(){

  ## Le o manifesto de cada tabela em cada mes, com a execucao que o atualizou por ultimo
  ingestManifests <- DuckdbOracleQueryTemplate(
    fileTemplate = "oracle_query_DI_INGEST_MANIFEST_history.sql",
    logger = FALSE
  ) |>
    as_tibble()

  ## Acrescenta o mes e converte as contagens em numero, so para exibicao nos paineis
  ingestManifests <- ingestManifests |>
    mutate(
      MONTH = str_sub(DATA_REFERENCIA, 1L, 7L),
      across(ends_with("_ROW_COUNT"), as.numeric)
    )

  # Retorna as entregas do historico
  return(ingestManifests)
}
####
## Fim
#
