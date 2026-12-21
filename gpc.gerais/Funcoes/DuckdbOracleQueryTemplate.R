#' @title Executar uma consulta Oracle a partir de template
#'
#' @usage
#' DuckdbOracleQueryTemplate(fileTemplate, tagsTemplate = NULL, logger = TRUE)
#'
#' @description
#' Monta a consulta Oracle a partir do template, com as tags substituídas quando
#' informadas, executa-a pelo DuckDB com \code{\link{DuckdbOracleQuery}} e, com
#' \code{logger = TRUE}, registra template, SQL e linhas no log do pipeline.
#'
#' @details
#' A consulta interna roda com \code{logger = FALSE}, para que a consulta seja
#' registrada uma única vez, com o nome do template.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DuckdbOracleQueryTemplate, code = FALSE), "DuckdbOracleQueryTemplate")`
#'
#' @param fileTemplate Texto com o nome do arquivo de template em \code{gpc.templates}.
#' @param tagsTemplate Lista nomeada com os valores das tags do template, ou
#'   \code{NULL} (padrão).
#' @param logger Lógico. \code{TRUE} (padrão) registra a consulta no log do pipeline.
#'
#' @return \code{tibble} com o resultado da consulta.
#'
#' @seealso \code{\link{DuckdbOracleQuery}}, \code{\link{DuckdbOracleExecuteTemplate}},
#'   \code{\link{LoggerPipelineQuery}}
#'
#' @references
#' Oracle (2024). Database SQL Language Reference 19c.
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/sqlrf/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' partitionCount <- DuckdbOracleQueryTemplate(
#'   fileTemplate = "oracle_query_table_partition_count.sql",
#'   tagsTemplate = list(tag_table_name = "TST_CONTA", tag_partition_query = "")
#' )
#' }
#'
#' @export
DuckdbOracleQueryTemplate <- function(fileTemplate, tagsTemplate = NULL, logger = TRUE){

  ## Monta a consulta Oracle a partir do template

  # Template sem tags e lido como esta
  querySQL <- TemplateRead(fileTemplate)

  # Template com tags tem os marcadores substituidos
  if(!is.null(tagsTemplate)){
    querySQL <- TemplateRender(
      fileTemplate = fileTemplate,
      tagsTemplate = tagsTemplate
    )
  }

  ## Executa a consulta no Oracle
  queryResult <- DuckdbOracleQuery(
    querySQL = querySQL,
    logger = FALSE
  )

  ## Registra a consulta no log do pipeline
  if(logger){
    LoggerPipelineQuery(
      TEMPLATE = fileTemplate,
      SQL = querySQL,
      ROWS = as.integer64(nrow(queryResult))
    )
  }

  # Retorna o resultado da consulta
  return(queryResult)
}
####
## Fim
#
