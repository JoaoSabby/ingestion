#' @title Ler um arquivo YAML pelo DuckDB
#'
#' @usage
#' ReadYamlFile(yamlFile)
#'
#' @description
#' Lê um arquivo YAML de um único documento pela extensão \code{yaml} do DuckDB e
#' devolve suas chaves com os valores como lista.
#'
#' @details
#' O arquivo deve existir; caso contrário, a função interrompe. O caminho absoluto
#' entra no template \code{duckdb_query_yaml_file.sql} com as aspas simples escapadas.
#' O documento é lido como uma linha com uma coluna por chave; mais de um documento
#' interrompe a leitura. As colunas são convertidas em lista de valores simples.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ReadYamlFile, code = FALSE), "ReadYamlFile")`
#'
#' @param yamlFile Texto com o caminho do arquivo YAML.
#'
#' @return Lista nomeada com as chaves do arquivo e seus valores.
#'
#' @seealso \code{\link{ConfigPipeline}}
#'
#' @references
#' YAML Language Development Team (2021). YAML Ain't Markup Language, version 1.2.2.
#' \url{https://yaml.org/spec/1.2.2/}
#'
#' DuckDB yaml extension.
#' \url{https://duckdb.org/community_extensions/extensions/yaml.html}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' yamlValues <- ReadYamlFile(yamlFile = "config.yaml")
#' }
#'
#' @export
ReadYamlFile <- function(yamlFile){

  ## Valida o arquivo

  # Arquivo informado como um unico caminho existente
  isYamlFile <- is_string(yamlFile) && file.exists(yamlFile)

  # Interrompe quando o arquivo nao existe
  if(!isYamlFile){
    cli_abort("Arquivo YAML inexistente: {.path {yamlFile}}.", call = caller_env())
  }

  ## Le o arquivo pela extensao yaml do motor de processamento

  # Carrega a extensao yaml
  DuckdbExecute("LOAD yaml")

  # Caminho absoluto com aspas simples escapadas para o literal SQL
  yamlFilePath <- str_replace_all(
    string = normalizePath(yamlFile),
    pattern = fixed("'"),
    replacement = "''"
  )

  # Le o documento como uma linha com uma coluna por chave
  yamlData <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_yaml_file.sql",
    tagsTemplate = list(tag_yaml_file_path = yamlFilePath)
  )

  # Interrompe quando o arquivo tem mais de um documento
  if(nrow(yamlData) != 1L){
    cli_abort("O YAML {.path {yamlFile}} deve ter um único documento.", call = caller_env())
  }

  ## Converte as colunas em lista de valores simples
  yamlValues <- map(
    .x = as.list(yamlData),
    .f = unlist
  )

  # Retorna as chaves do arquivo com seus valores
  return(yamlValues)
}
####
## Fim
#
