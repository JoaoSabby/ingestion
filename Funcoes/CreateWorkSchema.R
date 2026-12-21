#' @title Criar o schema de trabalho da carga
#'
#' @usage
#' CreateWorkSchema(sourceZip, targetTable)
#'
#' @description
#' Nó da fase Setup. Cria o schema `dk.INGESTION`, onde ficam as tabelas de trabalho da
#' carga, e nele a macro `VARCHAR_HANDLING` do tratamento de texto, e devolve a descrição do
#' ZIP com o schema.
#'
#' @details
#' Depende do ZIP e da tabela de destino conferidos, de modo que nada é criado antes de as
#' dependências serem conferidas. O schema é criado pelo template genérico
#' `duckdb_create_schema.sql` e apagado, com tudo o que contém, pela
#' \code{\link{DropWorkTables}} no Teardown.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CreateWorkSchema, code = FALSE), "CreateWorkSchema")`
#'
#' @param sourceZip `tibble` devolvido por \code{\link{CheckSourceZip}}.
#' @param targetTable `tibble` devolvido por \code{\link{CheckTableOracle}}.
#'
#' @return `sourceZip` acrescido de `WORK_SCHEMA` (`"dk.INGESTION"`).
#'
#' @seealso \code{\link{DropWorkTables}}, \code{\link{CreateManifest}}
#'
#' @references
#' DuckDB 2.0 documentation: CREATE SCHEMA.
#' \url{https://duckdb.org/docs/stable/sql/statements/create_schema}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' workSchema <- CreateWorkSchema(
#'   sourceZip = sourceZip,
#'   targetTable = targetTable
#' )
#' }
#'
#' @export
CreateWorkSchema <- function(sourceZip, targetTable){

  ## Cria o schema das tabelas de trabalho no motor de processamento
  LoggerPipelineBlock("Cria o schema das tabelas de trabalho no motor de processamento")

  # Schema dk.INGESTION, apagado no Teardown; o USE vale so para a sessao do worker, por isso as tabelas de trabalho sao sempre qualificadas
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_schema.sql",
    tagsTemplate = list(
      tag_catalog = "dk",
      tag_schema = "INGESTION"
    )
  )

  ## Cria no schema de trabalho a macro do tratamento de texto
  LoggerPipelineBlock("Cria no schema de trabalho a macro do tratamento de texto")

  # Criada no servidor Quack, onde roda a tipagem; some com o schema no Teardown
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_macro_VARCHAR_HANDLING.sql",
    quackCatalog = "dk"
  )

  ## Registra o schema no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o schema no log do pipeline",
    TABLE_NAME = targetTable$TABLE_NAME,
    WORK_SCHEMA = "dk.INGESTION"
  )

  ## Registra o ambiente de execucao no log do pipeline
  LoggerPipelineBlock("Registra o ambiente de execucao no log do pipeline")

  # Lancamento do R, sessao e versao dos bancos, uma vez por carga
  LoggerPipelineEnvironment()

  ## Monta a descricao da carga: ZIP e schema de trabalho
  LoggerPipelineBlock("Monta a descricao da carga: ZIP e schema de trabalho")
  workSchema <- sourceZip |>
    mutate(WORK_SCHEMA = "dk.INGESTION")

  # Retorna a descricao da carga com o schema de trabalho
  return(workSchema)
}
####
## Fim
#
