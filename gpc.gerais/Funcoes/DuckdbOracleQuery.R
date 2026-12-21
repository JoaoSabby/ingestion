#' @title Executar consulta nativa no Oracle pela extensão oracle
#'
#' @usage
#' DuckdbOracleQuery(querySQL, logger = TRUE)
#'
#' @description
#' `r lifecycle::badge("homologado")`
#'
#' Executa um `SELECT` nativo do Oracle pela função `oracle_query()` da extensão
#' `oracle` e devolve o resultado como data frame.
#'
#' @details
#' Usada para consultas que precisam da sintaxe ou do dicionário do Oracle (por exemplo,
#' `ALL_TAB_COLS`). A consulta vai como texto literal ao DuckDB; as aspas simples são
#' dobradas antes do envio. Colunas `NUMBER` sem precisão chegam como `DOUBLE`.
#'
#' @section Estrutura da Função:
#' `r flow_embed(flow_view(DuckdbOracleQuery, prefix = "##", code = FALSE,
#'   narrow = TRUE), "DuckdbOracleQuery_fluxo")`
#'
#' @section Funções Chamadas:
#' `r flow_embed(flow_view_deps(DuckdbOracleQuery, max_depth = 2,
#'   show_imports = "packages", lines = FALSE), "DuckdbOracleQuery_dependencias")`
#'
#' @section Ciclo de Vida:
#' Função em estágio homologado.
#'
#' @param querySQL Vetor de caracteres de comprimento 1 com uma consulta Oracle sem `;`
#'   final.
#'
#' @param logger Lógico escalar. `TRUE` (padrão) registra o SQL e as linhas no log do
#'   pipeline, somente dentro de um pipeline `targets` em execução; `FALSE` não registra.
#'
#' @returns Data frame com o resultado da consulta.
#'
#' @family Funções Gerais
#'
#' @seealso \code{\link{DuckdbOracleExecute}}, \code{\link{DuckdbGetQuery}}
#'
#' @references
#' Extensão oracle para DuckDB. \url{https://github.com/cofin/duckdb-oracle}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' DuckdbOracleQuery("SELECT COUNT(*) AS N FROM TST_CONTA")
#' }
#'
#' @importFrom cli cli_abort
#' @importFrom stringr str_replace_all str_trim
#'
#' @export
DuckdbOracleQuery <- function(querySQL, logger = TRUE){

  ## Valida a consulta recebida

  # Consulta como um unico texto nao vazio
  isQueryText <- is_string(querySQL) && nzchar(str_trim(querySQL))

  # Interrompe quando a consulta e invalida
  if(!isQueryText){
    cli_abort("{.arg querySQL} deve ser um texto com uma consulta Oracle.", call = caller_env())
  }

  ## Executa a consulta nativa

  # Consulta com as aspas simples dobradas
  queryLiteral <- str_replace_all(querySQL, fixed("'"), "''")

  # Resultado da consulta
  queryResult <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_oracle_query.sql",
    tagsTemplate = list(tag_query_literal = queryLiteral),
    logger = FALSE
  )

  ## Registra a consulta no log do pipeline
  if(logger){
    LoggerPipelineQuery(
      SQL = querySQL,
      ROWS = as.integer64(nrow(queryResult))
    )
  }

  # Retorna o resultado como data frame
  return(queryResult)
}
####
## Fim
#
