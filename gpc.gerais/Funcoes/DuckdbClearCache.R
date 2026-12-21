#' @title Limpar o catálogo remoto guardado pelo cliente quack
#'
#' @usage
#' DuckdbClearCache()
#'
#' @description
#' Descarta o catálogo remoto guardado pelo cliente quack do DuckDB, para que o
#' processo enxergue as tabelas criadas por outros processos.
#'
#' @details
#' O cliente quack mantém em cache o catálogo do servidor; sem a limpeza, um worker do
#' \code{crew} não vê a tabela criada pelo nó anterior em outro worker. A consulta usa
#' o template \code{duckdb_query_quack_clear_cache.sql} com \code{logger = FALSE},
#' pois roda antes do logger configurado no hook.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(DuckdbClearCache, code = FALSE), "DuckdbClearCache")`
#'
#' @return \code{invisible(NULL)}.
#'
#' @seealso \code{\link{HookBeforeOperation}}, \code{\link{DuckdbGetQueryTemplate}}
#'
#' @references
#' DuckDB Foundation. DuckDB Documentation. \url{https://duckdb.org/docs/}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' DuckdbClearCache()
#' }
#'
#' @export
DuckdbClearCache <- function(){

  ## Descarta o catalogo remoto guardado pelo cliente quack, para enxergar as tabelas criadas
  ## por outros processos
  DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_quack_clear_cache.sql",
    logger = FALSE
  )

  # Retorna sem valor
  return(invisible(NULL))
}
####
## Fim
#
