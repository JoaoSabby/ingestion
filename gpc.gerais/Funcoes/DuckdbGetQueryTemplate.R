#' @title Executar uma consulta DuckDB a partir de template
#'
#' @usage
#' DuckdbGetQueryTemplate(fileTemplate, tagsTemplate = NULL, logger = TRUE)
#'
#' @description
#' Monta o SQL a partir do template, com as tags substituídas quando informadas,
#' executa a consulta no DuckDB por \code{DuckdbGetQuery()} e, com \code{logger =
#' TRUE}, registra template, SQL e linhas no log do pipeline.
#'
#' @details
#' Sem tags, o template é lido como está por \code{TemplateRead()}; com tags, os
#' marcadores são substituídos por \code{TemplateRender()}. O SQL é gravado no log já
#' renderizado, pronto para executar, por \code{\link{LoggerPipelineQuery}}.
#'
#' O erro do DuckDB na consulta é capturado por \code{try_fetch()} e relançado por
#' \code{cli_abort()} com o template e o SQL renderizado (cortado em 1000 caracteres),
#' tendo o erro original como causa (\code{parent}). As funções \code{DuckdbOracle*}
#' passam por aqui e herdam esse tratamento.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DuckdbGetQueryTemplate, code = FALSE), "DuckdbGetQueryTemplate")`
#'
#' @param fileTemplate Texto com o nome do arquivo de template em \code{gpc.templates}.
#' @param tagsTemplate Lista nomeada com os valores das tags do template, ou
#'   \code{NULL} (padrão) para template sem tags.
#' @param logger Lógico. \code{TRUE} (padrão) registra a consulta no log do pipeline.
#'
#' @return \code{tibble} com o resultado da consulta.
#'
#' @seealso \code{\link{DuckdbExecuteTemplate}},
#'   \code{\link{DuckdbOracleQueryTemplate}}, \code{\link{LoggerPipelineQuery}}
#'
#' @references
#' DuckDB Foundation. DuckDB Documentation: R Client.
#' \url{https://duckdb.org/docs/api/r}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' ingestRunId <- DuckdbGetQueryTemplate(fileTemplate = "duckdb_query_uuidv7.sql")$ID
#' }
#'
#' @export
DuckdbGetQueryTemplate <- function(fileTemplate, tagsTemplate = NULL, logger = TRUE){

  ## Monta o SQL a partir do template

  # Template sem tags e lido como esta
  querySQL <- TemplateRead(fileTemplate)

  # Template com tags tem os marcadores substituidos
  if(!is.null(tagsTemplate)){
    querySQL <- TemplateRender(
      fileTemplate = fileTemplate,
      tagsTemplate = tagsTemplate
    )
  }

  ## Executa a consulta no DuckDB; o erro do banco volta com o template e o SQL
  queryResult <- try_fetch(
    expr = DuckdbGetQuery(querySQL),
    error = function(duckdbError){

      # SQL cortado em 1000 caracteres para a mensagem
      sqlExcerpt <- str_trunc(
        string = querySQL,
        width = 1000L,
        ellipsis = " [cortado]"
      )

      # Interrompe com o template e o SQL, tendo o erro do banco como causa
      cli_abort(
        "Falha ao executar a consulta do template {.file {fileTemplate}} no DuckDB: {sqlExcerpt}",
        parent = duckdbError
      )
    }
  )

  ## Registra o SQL no log do pipeline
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
