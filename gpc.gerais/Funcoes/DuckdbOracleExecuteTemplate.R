#' @title Executar um comando Oracle a partir de template
#'
#' @usage
#' DuckdbOracleExecuteTemplate(fileTemplate, tagsTemplate = NULL, logger = TRUE)
#'
#' @description
#' Monta o comando Oracle a partir do template, com as tags substituídas quando
#' informadas, executa-o pelo DuckDB com \code{\link{DuckdbOracleExecute}} e, com
#' \code{logger = TRUE}, registra template, SQL e linhas afetadas no log do pipeline.
#'
#' @details
#' A execução interna roda com \code{logger = FALSE}, para que o comando seja
#' registrado uma única vez, com o nome do template.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DuckdbOracleExecuteTemplate, code = FALSE), "DuckdbOracleExecuteTemplate")`
#'
#' @param fileTemplate Texto com o nome do arquivo de template em \code{gpc.templates}.
#' @param tagsTemplate Lista nomeada com os valores das tags do template, ou
#'   \code{NULL} (padrão).
#' @param logger Lógico. \code{TRUE} (padrão) registra o comando no log do pipeline.
#'
#' @return \code{invisible()} com o número de linhas afetadas.
#'
#' @seealso \code{\link{DuckdbOracleExecute}}, \code{\link{DuckdbOracleQueryTemplate}},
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
#' DuckdbOracleExecuteTemplate(
#'   fileTemplate = "oracle_alter_partition_read_only.sql",
#'   tagsTemplate = partitionTags
#' )
#' }
#'
#' @export
DuckdbOracleExecuteTemplate <- function(fileTemplate, tagsTemplate = NULL, logger = TRUE){

  ## Monta o comando Oracle a partir do template

  # Template sem tags e lido como esta
  querySQL <- TemplateRead(fileTemplate)

  # Template com tags tem os marcadores substituidos
  if(!is.null(tagsTemplate)){
    querySQL <- TemplateRender(
      fileTemplate = fileTemplate,
      tagsTemplate = tagsTemplate
    )
  }

  ## Executa o comando no Oracle
  affectedRows <- DuckdbOracleExecute(
    querySQL = querySQL,
    logger = FALSE
  )

  ## Registra o comando no log do pipeline
  if(logger){
    LoggerPipelineQuery(
      TEMPLATE = fileTemplate,
      SQL = querySQL,
      ROWS = affectedRows
    )
  }

  # Retorna o numero de linhas afetadas
  return(invisible(affectedRows))
}
####
## Fim
#
