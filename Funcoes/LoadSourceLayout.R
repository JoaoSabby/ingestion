#' @title Carregar e validar o layout do arquivo de dados
#'
#' @usage
#' LoadSourceLayout(sourceLayoutFile)
#'
#' @description
#' Lê o arquivo de layout da entrega (colunas \code{POSICAO}, \code{CODIGO},
#' \code{CAMPO}, \code{TIPO}, \code{TAM}, \code{DEC} e \code{FORMATO}, com o rodapé de
#' informações da extração), valida nomes, posições, tipos, formatos e total de
#' registros, e devolve uma linha por coluna do arquivo de dados.
#'
#' @details
#' A leitura usa o template \code{duckdb_query_layout_file.sql}, que já trata os nomes
#' (sem acento, maiúsculas e sufixo \code{_n} nos repetidos), com a ordem do arquivo
#' preservada. A validação interrompe a carga quando o layout não tem colunas, quando
#' as posições saem da sequência \eqn{1, \dots, n}, quando há nomes repetidos,
#' inválidos ou reservados, quando o \code{TIPO} não está na tabela de tipos do layout
#' (AGENTS.md, seção 10), quando datas não têm \code{FORMATO} ou o formato não é
#' previsto, e quando falta a quantidade total de registros do rodapé.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(LoadSourceLayout, code = FALSE), "LoadSourceLayout")`
#'
#' @param sourceLayoutFile \code{tibble} devolvido por
#'   \code{\link{ExtractSourceLayoutFile}}, com o caminho do layout extraído.
#'
#' @return \code{tibble} com uma linha por coluna: \code{TABLE_CODE},
#'   \code{DATA_REFERENCIA}, \code{TABLE_NAME}, \code{COLUMN_NAME}, \code{DATA_TYPE}, \code{DATA_LENGTH},
#'   \code{DATA_SCALE}, \code{DUCKDB_TYPE}, \code{DATE_FORMAT} e \code{RECORD_COUNT}.
#'
#' @seealso \code{\link{ExtractSourceLayoutFile}}, \code{\link{ComposeColumnMapping}}
#'
#' @references
#' ISO/IEC 11179-5:2015. Information technology: Metadata registries (MDR), Part 5:
#' Naming principles.
#'
#' DuckDB Foundation. DuckDB Documentation: CSV Import.
#' \url{https://duckdb.org/docs/data/csv/overview}
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' sourceLayout <- LoadSourceLayout(sourceLayoutFile = sourceLayoutFile)
#' }
#'
#' @export
LoadSourceLayout <- function(sourceLayoutFile){

  ## Preserva a ordem do arquivo na leitura, base da numeracao das linhas
  LoggerPipelineBlock("Preserva a ordem do arquivo na leitura, base da numeracao das linhas")

  # Liga a preservacao da ordem de insercao
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_set_preserve_insertion_order.sql",
    tagsTemplate = list(tag_preserve_insertion_order = "TRUE")
  )

  # Desliga a preservacao ao sair, mesmo com erro
  on.exit(
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_set_preserve_insertion_order.sql",
      tagsTemplate = list(tag_preserve_insertion_order = "FALSE")
    ),
    add = TRUE
  )

  ## Le as colunas do layout e o total de registros do rodape, ja tratados pelo DuckDB
  LoggerPipelineBlock("Le as colunas do layout e o total de registros do rodape, ja tratados pelo DuckDB")

  # Nomes na ordem do arquivo, sem acentos, sem espacos nas pontas, em maiusculas e com
  # sufixo _1, _2, ... em cada ocorrencia de nome repetido; formato das datas no padrao do
  # strptime; QTD TOTAL DE REGISTROS repetida em todas as linhas
  layoutTable <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_layout_file.sql",
    tagsTemplate = list(
      tag_layout_file_path = sourceLayoutFile$FILE_PATH,
      tag_line_delimiter = intToUtf8(31L)
    )
  )

  # Nomes das colunas na ordem do arquivo de dados
  columnNames <- layoutTable$COLUMN_NAME

  ## Valida quantidade, repeticao e formato dos nomes
  LoggerPipelineBlock("Valida quantidade, repeticao e formato dos nomes")

  # Nome do arquivo para as mensagens
  layoutFileName <- sourceLayoutFile$SOURCE_FILE

  # Layout sem colunas
  isEmptyLayout <- (length(columnNames) == 0L)

  # Interrompe quando o layout nao tem colunas
  if(isEmptyLayout){
    cli_abort("Layout sem colunas: {.file {layoutFileName}}.")
  }

  # Posicoes fora da sequencia 1 a n na ordem do arquivo: linha de coluna ilegivel,
  # repetida ou fora de ordem
  hasPositionGap <- !identical(layoutTable$COLUMN_POSITION, seq_along(columnNames))

  # Interrompe quando a posicao das colunas nao confere com a ordem do arquivo
  if(hasPositionGap){
    cli_abort("Posições do layout {.file {layoutFileName}} fora da sequência 1 a n.")
  }

  # Nomes ainda repetidos depois do sufixo, como COD, COD e COD_1
  duplicatedNames <- funique(columnNames[fduplicated(columnNames)])

  # Layout com nomes repetidos
  hasDuplicatedNames <- (length(duplicatedNames) > 0L)

  # Interrompe quando ha nomes repetidos, que o DuckDB renomearia sem avisar
  if(hasDuplicatedNames){
    cli_abort("Colunas repetidas no layout {.file {layoutFileName}}: {.val {duplicatedNames}}.")
  }

  # Nomes fora do padrao de identificador do Oracle
  invalidNames <- columnNames[!grepl("^[A-Z][A-Z0-9_#$]*$", columnNames)]

  # Layout com nomes invalidos
  hasInvalidNames <- (length(invalidNames) > 0L)

  # Interrompe quando ha nomes invalidos
  if(hasInvalidNames){
    cli_abort("Nomes inválidos no layout {.file {layoutFileName}}: {.val {invalidNames}}.")
  }

  # Nomes reservados pelas colunas tecnicas da tabela tipada
  reservedNames <- columnNames[
    columnNames %in% c("LINE_NUMBER", "LINE_TEXT", "FIELD_COUNT")
  ]

  # Layout com nomes reservados
  hasReservedNames <- (length(reservedNames) > 0L)

  # Interrompe quando ha nomes reservados, que colidiriam com as colunas tecnicas
  if(hasReservedNames){
    cli_abort("Nomes reservados no layout {.file {layoutFileName}}: {.val {reservedNames}}.")
  }

  ## Valida o tipo de cada coluna pela tabela de tipos do layout
  LoggerPipelineBlock("Valida o tipo de cada coluna pela tabela de tipos do layout")

  # NUMERICO com DEC acima do TAM ou TAM acima de 38, limite do DECIMAL e do NUMBER
  isInvalidNumber <- (layoutTable$DATA_TYPE == "NUMERICO") &
    ((layoutTable$DATA_SCALE > layoutTable$DATA_LENGTH) | (layoutTable$DATA_LENGTH > 38L))

  # TIPO fora de CARACTER, NUMERICO, DATA e DATAHORA, ou NUMERICO fora dos limites
  invalidTypes <- funique(layoutTable$DATA_TYPE[is.na(layoutTable$DUCKDB_TYPE) | isInvalidNumber])

  # Layout com tipo nao previsto
  hasInvalidTypes <- (length(invalidTypes) > 0L)

  # Interrompe quando ha tipo nao previsto
  if(hasInvalidTypes){
    cli_abort("TIPO não previsto no layout {.file {layoutFileName}}: {.val {invalidTypes}}.")
  }

  # Colunas DATA e DATAHORA sem FORMATO, que a tipagem exige
  missingFormats <- columnNames[
    layoutTable$DATA_TYPE %in% c("DATA", "DATAHORA") & is.na(layoutTable$DATE_FORMAT)
  ]

  # Layout com data sem formato
  hasMissingFormats <- (length(missingFormats) > 0L)

  # Interrompe quando ha data sem formato
  if(hasMissingFormats){
    cli_abort("Datas sem FORMATO no layout {.file {layoutFileName}}: {.val {missingFormats}}.")
  }

  ## Valida o formato das datas, que entra no SQL da tipagem
  LoggerPipelineBlock("Valida o formato das datas, que entra no SQL da tipagem")

  # Formatos com algo alem de %Y, %m, %d, %H, %M, %S, %f e dos separadores / : . - e espaco
  invalidFormats <- layoutTable$DATE_FORMAT[
    !is.na(layoutTable$DATE_FORMAT) &
      !grepl("^(%[YmdHMSf]|[/:. -])+$", layoutTable$DATE_FORMAT)
  ]

  # Layout com formato de data nao previsto
  hasInvalidFormats <- (length(invalidFormats) > 0L)

  # Interrompe quando ha formato de data nao previsto
  if(hasInvalidFormats){
    cli_abort("FORMATO não previsto no layout {.file {layoutFileName}}: {.val {invalidFormats}}.")
  }

  ## Valida o total de registros do rodape
  LoggerPipelineBlock("Valida o total de registros do rodape")

  # Layout sem a linha QTD TOTAL DE REGISTROS
  isMissingRecordCount <- anyNA(layoutTable$RECORD_COUNT)

  # Interrompe quando o rodape nao informa o total de registros
  if(isMissingRecordCount){
    cli_abort("Layout sem QTD TOTAL DE REGISTROS: {.file {layoutFileName}}.")
  }

  ## Monta as colunas do arquivo de dados, uma linha por coluna, com a chave da carga
  LoggerPipelineBlock("Monta as colunas do arquivo de dados, uma linha por coluna, com a chave da carga")
  sourceLayout <- tibble(
    TABLE_CODE = sourceLayoutFile$TABLE_CODE,
    DATA_REFERENCIA = sourceLayoutFile$DATA_REFERENCIA,
    TABLE_NAME = sourceLayoutFile$TABLE_NAME,
    COLUMN_NAME = columnNames,
    DATA_TYPE = layoutTable$DATA_TYPE,
    DATA_LENGTH = layoutTable$DATA_LENGTH,
    DATA_SCALE = layoutTable$DATA_SCALE,
    DUCKDB_TYPE = layoutTable$DUCKDB_TYPE,
    DATE_FORMAT = layoutTable$DATE_FORMAT,
    RECORD_COUNT = as.integer64(layoutTable$RECORD_COUNT)
  )

  # Retorna a chave da carga e as colunas, com tipo e formato, na ordem do arquivo de dados
  return(sourceLayout)
}
####
## Fim
#
