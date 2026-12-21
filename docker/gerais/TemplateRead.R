#' @title Ler um Template SQL de gpc.templates
#'
#' @usage
#' TemplateRead(fileTemplate)
#'
#' @description
#' `r lifecycle::badge("homologado")`
#'
#' Lê o arquivo `<fileTemplate>.template` da pasta indicada pela variável de
#' ambiente `R_DIR_TEMPLATE` (`/soft/bdq/link/ufrgs/gpc.templates`) e devolve o
#' conteúdo como uma única cadeia de caracteres, sem o cabeçalho de documentação.
#'
#' @details
#' Os templates seguem o padrão de documentação roxy2: o arquivo começa com um
#' comentário de bloco `/* ... */` cujas linhas internas iniciam por `#'`. Esse
#' cabeçalho é removido na leitura por dois motivos:
#'
#' 1. O cabeçalho contém a linha `{{< include /authors/authors.qmd >}}`, que seria
#'     interpretada como placeholder por `TemplateRender()`.
#' 1. A documentação não precisa ser enviada ao banco de dados.
#'
#' Apenas o primeiro comentário de bloco é removido, e somente quando a primeira
#' linha interna começa por `#'`. Comentários técnicos do template, como a lista
#' de placeholders, são preservados.
#'
#' @section Funções Chamadas:
#' ```{mermaid}
#' flowchart LR
#'   TemplateRead --> readLines
#'   TemplateRead --> sub
#' ```
#'
#' @section Estrutura da Função:
#' `r flow_embed(flow_view(TemplateRead, code = FALSE),
#'   "TemplateRead_fluxo")`
#'
#' @param fileTemplate Vetor de caracteres de comprimento 1 com o nome do
#'   arquivo sem a extensão `.template` (ex.: `"oracle_query_execution_plan.sql"`).
#'
#' @returns Vetor de caracteres de comprimento 1 com o conteúdo do template, sem o
#'   cabeçalho de documentação, com as linhas unidas por `"\n"`.
#'
#' @examples
#' \dontrun{
#' TemplateRead("ctas_create_table_inmemory_as_select.sql")
#' }
#'
#' @seealso \code{\link{TemplateRender}}, \code{\link{DbExecuteTemplate}}
#'
#' @references
#' R Core Team. The R Base Package: readLines.
#' \url{https://stat.ethz.ch/R-manual/R-devel/library/base/html/readLines.html}
#'
#' @importFrom glue glue
#'
#' @export
TemplateRead <- function(fileTemplate){

  # Caminho absoluto do template na pasta configurada em R_DIR_TEMPLATE
  templatefileTemplate <- glue::glue('{Sys.getenv("R_DIR_TEMPLATE")}/{fileTemplate}.template')

  # Interrompe se o arquivo nao existe
  if(!file.exists(templatefileTemplate)){
    stop(paste0("Arquivo nao encontrado no caminho: ", templatefileTemplate))
  }

  # Leitura integral do arquivo, preservando a codificacao UTF-8
  templateLines <- readLines(con = templatefileTemplate, warn = FALSE, encoding = "UTF-8")

  # Consolidacao das linhas em uma unica cadeia de caracteres
  templateContent <- paste0(templateLines, collapse = "\n")

  # Remocao do cabecalho de documentacao roxy2
  # O cabecalho e o primeiro comentario de bloco cuja primeira linha interna
  # comeca por #'; ele contem a linha de include do Quarto, que seria lida
  # como placeholder, e nao precisa ser enviado ao banco
  templateContent <- sub(
    pattern = "(?s)^\\s*/\\*\\s*\\n#'.*?\\n\\*/\\s*\\n",
    replacement = "",
    x = templateContent,
    perl = TRUE
  )

  # Retorna o conteudo do template
  return(templateContent)
}
####
## Fim
#
