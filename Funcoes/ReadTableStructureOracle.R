#' @title Ler a estrutura da tabela de destino no Oracle
#'
#' @usage
#' ReadTableStructureOracle(targetTable)
#'
#' @description
#' Primeiro nó da fase Contract. Lê do dicionário do Oracle as colunas da tabela de
#' destino, com tipo, tamanho e nulidade, os CHECKs habilitados e as annotations de coluna,
#' e classifica o tipo de perfil de cada coluna.
#'
#' @details
#' As consultas leem pela `Db()` as visões `SYS.USER_TAB_COLS`, `SYS.USER_CONSTRAINTS`,
#' `SYS.USER_CONS_COLUMNS`, `SYS.USER_ANNOTATIONS_USAGE` e `SYS.NLS_DATABASE_PARAMETERS`; o
#' schema da tabela é o do usuário da conexão.
#'
#' Marcas por coluna: `IS_HASH` e `IS_ID` pelas annotations `HASH` e `ID`. O tipo de perfil
#' (`PROFILE_TYPE`: CONTINUOUS, ENUM, BINARY, DATE ou NONE) e sua origem
#' (`PROFILE_TYPE_SOURCE`) seguem esta ordem:
#'
#' 1. **ANNOTATION.** Annotation `PROFILE` com o tipo como valor; colunas `HASH` e `ID`
#'    ficam NONE.
#' 2. **CHECK.** CHECK de uma coluna na forma `COLUNA IN (...)`: BINARY quando os dois
#'    valores são S/N, Y/N ou 0/1; ENUM nos demais casos.
#' 3. **INFERRED.** Pelo tipo: NUMBER é CONTINUOUS, DATE e TIMESTAMP são DATE, texto é NONE.
#'    O texto ainda pode virar ENUM ou BINARY na \code{\link{GatherTableStatsOracle}}.
#'
#' A `DATA_REFERENCIA` virtual fica fora das colunas; sua coluna de origem vai para
#' `MONTH_SOURCE_COLUMN`. Outra expressão que não `TRUNC(<coluna>, 'MM')` interrompe
#' a carga.
#'
#' A leitura das chaves únicas fica na \code{\link{ComposeUniqueKey}}.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(ReadTableStructureOracle, code = FALSE), "ReadTableStructureOracle")`
#'
#' @param targetTable `tibble` devolvido por \code{\link{CheckTableOracle}}, com
#'   `TABLE_CODE`, `DATA_REFERENCIA` e `TABLE_NAME`.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `COLUMNS` (lista com o `tibble` das colunas: as de
#'   `USER_TAB_COLS` mais `CHARACTER_SET`, `DUCKDB_TYPE`, `TYPE_FAMILY`, `IS_HASH`, `IS_ID`, `PROFILE_TYPE` e
#'   `PROFILE_TYPE_SOURCE`) e `CHECKS` (lista com o `tibble` dos CHECKs, com
#'   `CONSTRAINT_NAME`, `SEARCH_CONDITION` e `CHECK_COLUMN`, nula no CHECK de várias
#'   colunas) e `MONTH_SOURCE_COLUMN` (coluna de origem da `DATA_REFERENCIA` virtual na
#'   forma `TRUNC(<coluna>, 'MM')`; nula quando ela é real).
#'
#' @seealso \code{\link{ComposeColumnMapping}}, \code{\link{ComposeUniqueKey}},
#'   \code{\link{GatherTableStatsOracle}}, \code{\link{PublishProfile}}
#'
#' @references
#' Oracle Database 19c Reference: ALL_TAB_COLS, ALL_CONSTRAINTS e ALL_CONS_COLUMNS
#' (visões USER_*).
#' \url{https://docs.oracle.com/en/database/oracle/oracle-database/19/refrn/}
#'
#' ISO/IEC 11179-3:2023. Information technology: Metadata registries (MDR), Part 3.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' tableStructure <- ReadTableStructureOracle(targetTable = targetTable)
#' }
#'
#' @export
ReadTableStructureOracle <- function(targetTable){

  ## Le do dicionario do Oracle as colunas, os CHECKs e as annotations da tabela de destino
  LoggerPipelineBlock("Le do dicionario do Oracle as colunas, os CHECKs e as annotations da tabela de destino")

  # Nome da tabela de destino
  tableName <- targetTable$TABLE_NAME

  # Conjunto de caracteres do banco
  characterSet <- Db(
    tableName = "NLS_DATABASE_PARAMETERS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(PARAMETER == "NLS_CHARACTERSET") |>
    DbPull(columnName = "VALUE")

  # Colunas com tipo do motor de processamento, familia, escala e tamanho
  oracleColumns <- Db(
    tableName = "USER_TAB_COLS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      TABLE_NAME == !!tableName,
      VIRTUAL_COLUMN == "NO",
      HIDDEN_COLUMN == "NO"
    ) |>
    arrange(COLUMN_ID) |>
    select(
      COLUMN_NAME,
      DATA_TYPE,
      DATA_PRECISION,
      DATA_SCALE,
      DATA_LENGTH,
      CHAR_LENGTH,
      CHAR_USED,
      NULLABLE
    ) |>
    DbCollect() |>
    mutate(
      CHARACTER_SET = characterSet,
      DUCKDB_TYPE = fcase(
        DATA_TYPE == "NUMBER",
        str_c("DECIMAL(", DATA_PRECISION, ",", DATA_SCALE, ")"),
        DATA_TYPE %in% c("VARCHAR2", "CHAR"),
        "VARCHAR",
        DATA_TYPE == "DATE",
        "DATE",
        default = "TIMESTAMP"
      ),
      TYPE_FAMILY = fcase(
        DATA_TYPE == "NUMBER",
        "NUMBER",
        DATA_TYPE %in% c("VARCHAR2", "CHAR"),
        "TEXT",
        default = "DATETIME"
      )
    )

  # Expressao da DATA_REFERENCIA virtual, vazia quando a coluna e real ou nao existe
  monthExpression <- Db(
    tableName = "USER_TAB_COLS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      TABLE_NAME == !!tableName,
      COLUMN_NAME == "DATA_REFERENCIA",
      VIRTUAL_COLUMN == "YES"
    ) |>
    DbPull(columnName = "DATA_DEFAULT")

  # Coluna de origem do mes na forma TRUNC(COLUNA, 'MM'); nula sem DATA_REFERENCIA virtual
  monthSourceColumn <- str_match(
    string = str_trim(c(monthExpression, NA_character_)[1L]),
    pattern = "(?i)^TRUNC\\s*\\(\\s*\"?([A-Z][A-Z0-9_#$]*)\"?\\s*,\\s*'(MM|MON|MONTH)'\\s*\\)$"
  )[1L, 2L]

  # DATA_REFERENCIA virtual com outra expressao: sem mes por linha, a carga nao segue
  if(length(monthExpression) == 1L && is.na(monthSourceColumn)){
    cli_abort(c(
      "x" = "DATA_REFERENCIA virtual da tabela {.val {tableName}} com expressão não suportada.",
      "i" = "Expressão: {.code {monthExpression}}. Esperado: TRUNC(<coluna>, 'MM')."
    ))
  }

  # CHECKs habilitados, sem os de nulidade simples
  oracleChecks <- Db(
    tableName = "USER_CONSTRAINTS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      TABLE_NAME == !!tableName,
      CONSTRAINT_TYPE == "C",
      STATUS == "ENABLED"
    ) |>
    select(
      CONSTRAINT_NAME,
      SEARCH_CONDITION = SEARCH_CONDITION_VC
    ) |>
    DbCollect() |>
    filter(!str_detect(
      string = SEARCH_CONDITION,
      pattern = "(?i)^\\s*\"?[A-Z][A-Z0-9_#$]*\"?\\s+IS\\s+NOT\\s+NULL\\s*$"
    )) |>
    arrange(CONSTRAINT_NAME)

  # Coluna dos CHECKs de uma unica coluna
  checkColumns <- Db(
    tableName = "USER_CONS_COLUMNS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(TABLE_NAME == !!tableName) |>
    select(
      CONSTRAINT_NAME,
      COLUMN_NAME
    ) |>
    DbCollect() |>
    filter(CONSTRAINT_NAME %in% oracleChecks$CONSTRAINT_NAME) |>
    group_by(CONSTRAINT_NAME) |>
    filter(n() == 1L) |>
    ungroup() |>
    select(
      CONSTRAINT_NAME,
      CHECK_COLUMN = COLUMN_NAME
    )

  # Annotations de coluna: HASH, ID e PROFILE
  columnAnnotations <- Db(
    tableName = "USER_ANNOTATIONS_USAGE",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      OBJECT_NAME == !!tableName,
      OBJECT_TYPE == "TABLE",
      !is.na(COLUMN_NAME)
    ) |>
    select(
      COLUMN_NAME,
      ANNOTATION_NAME,
      ANNOTATION_VALUE
    ) |>
    DbCollect() |>
    mutate(
      ANNOTATION_NAME = str_to_upper(ANNOTATION_NAME),
      ANNOTATION_VALUE = str_to_upper(ANNOTATION_VALUE)
    )

  ## Liga cada CHECK a sua coluna, nula no CHECK de varias colunas
  LoggerPipelineBlock("Liga cada CHECK a sua coluna, nula no CHECK de varias colunas")
  oracleChecks <- oracleChecks |>
    left_join(
      y = checkColumns,
      by = "CONSTRAINT_NAME"
    )

  ## Le a lista de valores dos CHECKs IN de uma coluna
  LoggerPipelineBlock("Le a lista de valores dos CHECKs IN de uma coluna")

  # Lista entre parenteses do CHECK na forma COLUNA IN (...); nula nos demais
  inLists <- str_match(
    string = oracleChecks$SEARCH_CONDITION,
    pattern = "(?i)^\\s*\"?[A-Z][A-Z0-9_#$]*\"?\\s+IN\\s*\\((.+)\\)\\s*$"
  )[, 2L]

  # CHECK IN de uma coluna
  isInCheck <- !is.na(inLists) & !is.na(oracleChecks$CHECK_COLUMN)

  # Valores de cada lista, sem as aspas, em ordem
  inValues <- map(
    .x = inLists[isInCheck],
    .f = function(inList){

      # Literais de texto ou numero da lista
      listValues <- str_extract_all(
        string = inList,
        pattern = "'[^']*'|-?[0-9.]+"
      )[[1L]]

      # Valores sem as aspas, em ordem
      listValues <- sort(str_remove_all(listValues, "'"))

      # Retorna os valores da lista
      return(listValues)
    }
  )

  # Pares de valores que formam uma coluna binaria
  binaryPairs <- c("N|S", "N|Y", "0|1")

  # Tipo de perfil de cada CHECK IN: binario nos pares conhecidos, enumerado nos demais
  checkProfiles <- tibble(
    COLUMN_NAME = oracleChecks$CHECK_COLUMN[isInCheck],
    CHECK_PROFILE = fifelse(
      test = map_chr(.x = inValues, .f = str_flatten, collapse = "|") %in% binaryPairs,
      yes = "BINARY",
      no = "ENUM"
    )
  ) |>
    distinct(
      COLUMN_NAME,
      .keep_all = TRUE
    )

  ## Classifica cada coluna: marcas HASH e ID e tipo de perfil pela annotation, pelo CHECK ou pelo tipo
  LoggerPipelineBlock("Classifica cada coluna: marcas HASH e ID e tipo de perfil pela annotation, pelo CHECK ou pelo tipo")

  # Colunas com annotation HASH
  hashColumns <- columnAnnotations$COLUMN_NAME[columnAnnotations$ANNOTATION_NAME == "HASH"]

  # Colunas com annotation ID
  idColumns <- columnAnnotations$COLUMN_NAME[columnAnnotations$ANNOTATION_NAME == "ID"]

  # Tipo de perfil declarado pela annotation PROFILE
  annotationProfiles <- columnAnnotations |>
    filter(ANNOTATION_NAME == "PROFILE") |>
    select(
      COLUMN_NAME,
      ANNOTATION_PROFILE = ANNOTATION_VALUE
    )

  # Colunas com as marcas e o tipo de perfil, na ordem da tabela
  oracleColumns <- oracleColumns |>
    left_join(
      y = annotationProfiles,
      by = "COLUMN_NAME"
    ) |>
    left_join(
      y = checkProfiles,
      by = "COLUMN_NAME"
    ) |>
    mutate(
      IS_HASH = COLUMN_NAME %in% hashColumns,
      IS_ID = COLUMN_NAME %in% idColumns,
      PROFILE_TYPE = fcase(
        IS_HASH | IS_ID,
        "NONE",
        !is.na(ANNOTATION_PROFILE),
        ANNOTATION_PROFILE,
        !is.na(CHECK_PROFILE),
        CHECK_PROFILE,
        TYPE_FAMILY == "NUMBER",
        "CONTINUOUS",
        TYPE_FAMILY == "DATETIME",
        "DATE",
        default = "NONE"
      ),
      PROFILE_TYPE_SOURCE = fcase(
        IS_HASH | IS_ID | !is.na(ANNOTATION_PROFILE),
        "ANNOTATION",
        !is.na(CHECK_PROFILE),
        "CHECK",
        default = "INFERRED"
      )
    ) |>
    select(
      -ANNOTATION_PROFILE,
      -CHECK_PROFILE
    )

  ## Registra a estrutura lida no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra a estrutura lida no log do pipeline",
    TABLE_NAME = targetTable$TABLE_NAME,
    COLUMN_COUNT = nrow(oracleColumns),
    CHECK_COUNT = nrow(oracleChecks)
  )

  ## Reune a estrutura da tabela de destino
  LoggerPipelineBlock("Reune a estrutura da tabela de destino")
  tableStructure <- tibble(
    TABLE_CODE = targetTable$TABLE_CODE,
    DATA_REFERENCIA = targetTable$DATA_REFERENCIA,
    TABLE_NAME = targetTable$TABLE_NAME,
    COLUMNS = list(oracleColumns),
    CHECKS = list(oracleChecks),
    MONTH_SOURCE_COLUMN = monthSourceColumn
  )

  # Retorna a chave da carga, a tabela, as colunas e os CHECKs
  return(tableStructure)
}
####
## Fim
#
