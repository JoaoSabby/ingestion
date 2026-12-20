#' @title Converter as colunas lidas nos tipos da carga
#'
#' @usage
#' CastDataType(sourceData, columnMapping)
#'
#' @description
#' Nó da fase Staging. Cria a tabela tipada `dk.INGESTION.<TABELA>_TYPE`, a única tabela
#' com os tipos da carga, a partir da tabela de leitura e do mapeamento das colunas.
#'
#' @details
#' Só entram as linhas com a quantidade de campos do layout. Conversão por tipo do motor:
#'
#' - **Texto tratado** pela macro `VARCHAR_HANDLING` (`IS_TEXT_CLEANSED`, colunas `VARCHAR2` e
#'   `CHAR` do Oracle sem annotation `HASH`), nesta ordem: `NA`, vazio e `""` viram nulo;
#'   U+FFFD vira espaço; acentuados ficam sem acento e `¹²³` vira `123`; maiúsculas;
#'   caracteres fora da lista aprovada (A-Z, 0-9, espaço e
#'   `. , - / ( ) & ' : ; % + _ * ! @ # $ = < > [ ] { } | \`) viram espaço;
#'   espaços repetidos viram um e as pontas são aparadas. Não há outro
#'   tratamento de controle nem de vazio.
#' - **Outro texto** (coluna `HASH`): como lido.
#' - **DECIMAL**: sem os espaços das pontas (o TXT traz espaço antes do número) e com a
#'   vírgula decimal trocada por ponto; vazio é nulo.
#' - **DATE** e **TIMESTAMP**: pelo `FORMATO` do layout; a fração de segundo é cortada em
#'   seis dígitos.
#'
#' O valor que não converte fica nulo. Na mesma leitura, sobre o valor já tipado, a coluna
#' `LINE_FINDINGS` guarda os apontamentos de conversão e de codificação da linha, que a
#' \code{\link{DetectDataFinding}} desdobra sem refazer a conversão. No
#' APPEND, quando o TXT não traz `DATA_REFERENCIA`, a coluna entra com o mês da carga ou,
#' quando ela é virtual no Oracle (`IS_MONTH_SOURCE`), com o mês da coluna de origem. A
#' tabela é materializada, e não uma view, para que as etapas seguintes não refaçam a
#' conversão.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(CastDataType, code = FALSE), "CastDataType")`
#'
#' @param sourceData `tibble` devolvido por \code{\link{LoadSourceData}}.
#' @param columnMapping `tibble` devolvido por \code{\link{ComposeColumnMapping}}.
#'
#' @return `sourceData` acrescido de `TYPE_ROW_COUNT` (`integer64`, linhas tipadas).
#'
#' @seealso \code{\link{LoadSourceData}}, \code{\link{DetectDataFinding}},
#'   \code{\link{CopyTableStageOracle}}
#'
#' @references
#' DuckDB Foundation. Text Functions (strip_accents, translate, regexp_replace).
#' \url{https://duckdb.org/docs/stable/sql/functions/text}
#'
#' ISO/IEC 8859-1:1998. Information technology: 8-bit single-byte coded graphic character
#' sets, Part 1: Latin alphabet No. 1.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' dataType <- CastDataType(
#'   sourceData = sourceData,
#'   columnMapping = columnMapping
#' )
#' }
#'
#' @export
CastDataType <- function(sourceData, columnMapping){

  ## Monta os nomes de cada coluna: lida, sem espacos nas pontas e tipada
  LoggerPipelineBlock("Monta os nomes de cada coluna: lida, sem espacos nas pontas e tipada")

  # Coluna lida entre aspas
  columnQuoted <- paste0('"', columnMapping$COLUMN_NAME, '"')

  # Valor de numero e data sem espacos nas pontas, calculado uma vez por coluna
  trimQuoted <- paste0('"', columnMapping$COLUMN_NAME, ':TRIM"')

  # Valor tipado, calculado uma vez por coluna e usado na saida e no apontamento
  typeQuoted <- paste0('"', columnMapping$COLUMN_NAME, ':TYPE"')

  # Tipo do motor de cada coluna
  duckdbTypes <- columnMapping$DUCKDB_TYPE

  # Formato da data no layout, no padrao do strptime
  dateFormats <- columnMapping$TXT_FORMAT

  ## Monta o valor sem espacos nas pontas das colunas de numero e data
  LoggerPipelineBlock("Monta o valor sem espacos nas pontas das colunas de numero e data")

  # Colunas de numero e data; o texto e tratado pela macro ou fica como lido
  isTrimmed <- (duckdbTypes != "VARCHAR")

  # Vazio vira nulo para nao ser apontado como erro de conversao
  # Filtro depois do paste0, que sem colunas de numero e data ainda devolveria um texto
  trimExpressions <- paste0(
    "nullif(trim(",
    columnQuoted,
    "), '') AS ",
    trimQuoted
  )[isTrimmed]

  ## Monta o valor tipado de cada coluna pelo tipo do motor
  LoggerPipelineBlock("Monta o valor tipado de cada coluna pelo tipo do motor")

  # Texto tratado pela macro VARCHAR_HANDLING, criada no Setup; texto da coluna HASH como
  # lido; numero com virgula ou ponto decimal; data e data e hora pelo FORMATO do layout,
  # com a fracao de segundo cortada em seis digitos (microssegundos)
  typedExpressions <- fcase(
    columnMapping$IS_TEXT_CLEANSED,
    paste0("dk.INGESTION.VARCHAR_HANDLING(", columnQuoted, ")"),
    duckdbTypes == "VARCHAR",
    columnQuoted,
    duckdbTypes == "DATE",
    paste0("CAST(try_strptime(", trimQuoted, ", '", dateFormats, "') AS DATE)"),
    duckdbTypes == "TIMESTAMP",
    paste0(
      "try_strptime(regexp_replace(", trimQuoted, r"(, '([.,][0-9]{6})[0-9]+', '\1'), ')",
      dateFormats, "')"
    ),
    default = paste0("TRY_CAST(replace(", trimQuoted, ", ',', '.') AS ", duckdbTypes, ")")
  )

  # Valor tipado com o nome de trabalho
  typedExpressions <- paste0(typedExpressions, " AS ", typeQuoted)

  ## Monta o apontamento de cada coluna sobre o valor ja tipado
  LoggerPipelineBlock("Monta o apontamento de cada coluna sobre o valor ja tipado")

  # Codificacao no texto tratado; texto da coluna HASH sem apontamento; valor nao nulo que nao
  # converteu e casas decimais ou fracao de segundo nao nulas alem do aceito nos demais tipos
  findingConditions <- fcase(
    columnMapping$IS_TEXT_CLEANSED,
    paste0(
      "contains(", columnQuoted, ", chr(65533)) OR regexp_matches(", columnQuoted,
      ", '[[:alpha:]][?][[:alpha:]]')"
    ),
    duckdbTypes == "VARCHAR",
    "FALSE",
    duckdbTypes == "DATE",
    paste0(trimQuoted, " IS NOT NULL AND ", typeQuoted, " IS NULL"),
    duckdbTypes == "TIMESTAMP",
    paste0(
      trimQuoted, " IS NOT NULL AND (", typeQuoted, " IS NULL OR regexp_matches(", trimQuoted,
      ", '[.,][0-9]{6}[0-9]*[1-9]'))"
    ),
    default = paste0(
      trimQuoted, " IS NOT NULL AND (", typeQuoted, " IS NULL OR regexp_matches(", trimQuoted,
      ", '[.,][0-9]{", columnMapping$TXT_DEC, "}[0-9]*[1-9]'))"
    )
  )

  # Regra de cada coluna: codificacao no texto tratado, conversao nos demais
  findingRules <- fifelse(
    test = columnMapping$IS_TEXT_CLEANSED,
    yes = "ENCODING",
    no = "CONVERSION"
  )

  # Um apontamento por coluna, nulo quando a coluna esta conforme
  findingExpressions <- paste0(
    "CASE WHEN ", findingConditions, " THEN {'RULE': '", findingRules, "', 'COLUMN_NAME': '",
    columnMapping$COLUMN_NAME, "', 'OBSERVED_VALUE': ", columnQuoted, "} END"
  )

  ## Monta as colunas da tabela tipada e a lista de apontamentos da linha
  LoggerPipelineBlock("Monta as colunas da tabela tipada e a lista de apontamentos da linha")

  # Valor tipado com o nome da coluna
  outputExpressions <- paste0(typeQuoted, " AS ", columnQuoted)

  # Tabela por mes de referencia sem a coluna DATA_REFERENCIA no TXT
  isMonthColumn <- (sourceData$LOAD_MODE == "APPEND") &&
    !("DATA_REFERENCIA" %in% columnMapping$COLUMN_NAME)

  # Valor da coluna DATA_REFERENCIA: o mes da carga
  monthExpression <- paste0("DATE '", sourceData$DATA_REFERENCIA, "'")

  # Mes de cada linha pela coluna de origem, quando a DATA_REFERENCIA do Oracle e virtual
  if(any(columnMapping$IS_MONTH_SOURCE)){
    monthExpression <- paste0(
      "CAST(date_trunc('month', ",
      typeQuoted[columnMapping$IS_MONTH_SOURCE],
      ") AS DATE)"
    )
  }

  # Coluna DATE do mes, no APPEND quando o TXT nao a traz
  if(isMonthColumn){
    outputExpressions <- c(
      outputExpressions,
      paste0(monthExpression, " AS DATA_REFERENCIA")
    )
  }

  # Apontamentos da linha sem os nulos, lidos depois pela DetectDataFinding
  outputExpressions <- c(
    outputExpressions,
    paste0(
      "list_distinct(list_value(\n    ",
      stri_flatten(
        str = findingExpressions,
        collapse = ",\n    "
      ),
      "\n  )) AS LINE_FINDINGS"
    )
  )

  ## Cria a tabela tipada e os apontamentos numa leitura
  LoggerPipelineBlock("Cria a tabela tipada e os apontamentos numa leitura")
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_TABLE_DATA_TYPE.sql",
    quackCatalog = "dk",
    tagsTemplate = list(
      tag_table_name = sourceData$TABLE_NAME,
      tag_field_count = nrow(columnMapping),
      tag_trim_expressions = stri_flatten(
        str = c("*", trimExpressions),
        collapse = ",\n      "
      ),
      tag_typed_expressions = stri_flatten(
        str = c("*", typedExpressions),
        collapse = ",\n    "
      ),
      tag_output_expressions = stri_flatten(
        str = outputExpressions,
        collapse = ",\n  "
      )
    )
  )

  ## Conta as linhas tipadas
  LoggerPipelineBlock("Conta as linhas tipadas")
  typeRowCount <- Db(
    tableName = paste0("dk.INGESTION.", sourceData$TABLE_NAME, "_TYPE"),
    exibirTabela = FALSE
  ) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  ## Registra a tipagem no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a tipagem no log do pipeline",
    TYPE_ROW_COUNT = as.character(typeRowCount)
  )

  ## Monta a tipagem: leitura e linhas tipadas
  LoggerPipelineBlock("Monta a tipagem: leitura e linhas tipadas")
  dataType <- sourceData |>
    mutate(TYPE_ROW_COUNT = typeRowCount)

  # Retorna a tipagem
  return(dataType)
}
####
## Fim
#
