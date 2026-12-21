#' @title Executar comando nativo no Oracle pela extensão oracle
#'
#' @usage
#' DuckdbOracleExecute(querySQL, logger = TRUE)
#'
#' @description
#' `r lifecycle::badge("homologado")`
#'
#' Envia ao Oracle um comando ou um bloco PL/SQL pela função `oracle_execute()` da
#' extensão `oracle`, usando a conexão devolvida por `DuckdbConnection()` e o catálogo
#' `ora`.
#'
#' @details
#' O comando é passado como texto literal ao DuckDB; por isso as aspas simples do
#' comando são dobradas antes do envio. A extensão executa o comando em sessão própria
#' e faz commit ao final de cada chamada; não há transação entre chamadas. Depois de
#' DDL, a extensão limpa o cache do catálogo `ora`.
#'
#' A extensão devolve uma mensagem de texto; quando ela informa linhas afetadas
#' (`INSERT`, `UPDATE`, `DELETE`, `MERGE`), o número é extraído e devolvido.
#'
#' @section Estrutura da Função:
#' `r flow_embed(flow_view(DuckdbOracleExecute, prefix = "##", code = FALSE,
#'   narrow = TRUE), "DuckdbOracleExecute_fluxo")`
#'
#' @section Funções Chamadas:
#' `r flow_embed(flow_view_deps(DuckdbOracleExecute, max_depth = 2,
#'   show_imports = "packages", lines = FALSE), "DuckdbOracleExecute_dependencias")`
#'
#' @section Ciclo de Vida:
#' Função em estágio homologado.
#'
#' @param querySQL Vetor de caracteres de comprimento 1 com um único comando Oracle sem
#'   `;` final, ou um único bloco PL/SQL terminado em `END;`. Não pode ser `SELECT`.
#'
#' @param logger Lógico escalar. `TRUE` (padrão) registra o SQL e as linhas no log do
#'   pipeline, somente dentro de um pipeline `targets` em execução; `FALSE` não registra.
#'
#' @returns `integer64` com as linhas afetadas; `0` para DDL e blocos PL/SQL.
#'
#' @family Funções Gerais
#'
#' @seealso \code{\link{DuckdbOracleQuery}}, \code{\link{DuckdbGetQuery}}
#'
#' @references
#' Extensão oracle para DuckDB. \url{https://github.com/cofin/duckdb-oracle}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' DuckdbOracleExecute("TRUNCATE TABLE TST_CONTA_LOAD")
#' }
#'
#' @importFrom cli cli_abort
#' @importFrom stringr str_match str_replace_all str_trim
#'
#' @export
DuckdbOracleExecute <- function(querySQL, logger = TRUE){

  ## Valida o comando recebido

  # Comando como um unico texto nao vazio
  isQueryText <- is_string(querySQL) && nzchar(str_trim(querySQL))

  # Interrompe quando o comando e invalido
  if(!isQueryText){
    cli_abort("{.arg querySQL} deve ser um texto com um comando Oracle.", call = caller_env())
  }

  ## Envia o comando como literal do DuckDB

  # Comando com as aspas simples dobradas
  queryLiteral <- str_replace_all(querySQL, fixed("'"), "''")

  # Mensagem devolvida pela extensao
  resultMessage <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_oracle_execute.sql",
    tagsTemplate = list(tag_query_literal = queryLiteral),
    logger = FALSE
  )$RESULT_MESSAGE

  ## Extrai as linhas afetadas da mensagem

  # Numero antes de "rows affected"; ausente em DDL e blocos PL/SQL
  rowsText <- str_match(resultMessage, "([0-9]+) rows affected")[, 2L]

  # Comandos sem contagem devolvem zero
  affectedRows <- as.integer64(0L)

  # Com contagem informada, converte o texto
  if(!is.na(rowsText)){
    affectedRows <- as.integer64(rowsText)
  }

  ## Registra o comando no log do pipeline
  if(logger){
    LoggerPipelineQuery(
      SQL = querySQL,
      ROWS = affectedRows
    )
  }

  # Retorna as linhas afetadas
  return(affectedRows)
}
####
## Fim
#
