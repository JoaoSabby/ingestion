#' @title Gravar o perfil da tabela e das colunas da entrega
#'
#' @usage
#' PublishProfile(tableStats, tableStructure)
#'
#' @description
#' Nó da fase Publication. Grava o perfil da partição do mês em `DQ_PROFILE_TABLE` (uma
#' linha) e em `DQ_PROFILE_COLUMN` (uma linha por coluna), a partir das estatísticas que a
#' \code{\link{GatherTableStatsOracle}} acabou de coletar e das medidas que o dicionário
#' não traz, calculadas no próprio Oracle.
#'
#' @details
#' No MERGE não há perfil: a função devolve contagem 0 sem gravar (o perfil periódico das
#' tabelas MERGE está no backlog). No APPEND:
#'
#' 1. **Dicionário.** `NUM_NULLS`, `NUM_DISTINCT`, `SAMPLE_SIZE`, `AVG_COL_LEN`,
#'    `HISTOGRAM`, `NUM_BUCKETS` e `LAST_ANALYZED` de `SYS.USER_PART_COL_STATISTICS`, pela `Db()`.
#' 2. **Medidas.** Numa passada pela partição: mínimo e máximo de todas as colunas; nas
#'    `CONTINUOUS`, média, desvio-padrão, quantis de 1\% a 99\%, zeros e negativos; nas
#'    `DATE`, dias entre a mínima e a máxima, datas fora do mês, valores com hora e as datas
#'    sentinela (0001-01-01, 1900-01-01 e 9999-12-31).
#' 3. **Outliers.** Segunda passada com as cercas de Tukey,
#'    \eqn{q_{25} - 1.5\,IQR} e \eqn{q_{75} + 1.5\,IQR}.
#' 4. **Frequências.** Contagem exata de cada valor das colunas `ENUM` e `BINARY`, por dia
#'    da semana ISO das `DATE` e por hora quando a coluna tem hora.
#' 5. **Gravação.** O JSON de cada coluna é montado conforme o contrato
#'    `contract_DQ_PROFILE_COLUMN_PROFILE_CONTENT.json`, conferido na tabela temporária
#'    `dk.main.<TABELA>_PROFILE_COLUMN` e gravado depois de apagar o perfil anterior do mês.
#'
#' A coluna sem nenhum valor vira `NONE`, porque não tem medida nem frequência.
#'
#' @section Flow Chart:
#' `r flow_embed(flow_view(PublishProfile, code = FALSE), "PublishProfile")`
#'
#' @param tableStats `tibble` devolvido por \code{\link{GatherTableStatsOracle}}, com a
#'   partição selada e `COLUMN_PROFILE` (tipo de perfil final de cada coluna).
#' @param tableStructure `tibble` devolvido por \code{\link{ReadTableStructureOracle}}.
#'
#' @return `tibble` de uma linha com `TABLE_CODE`, `DATA_REFERENCIA`, `TABLE_NAME`,
#'   `LOAD_MODE`, `PARTITION_NAME`, `ID_DI_INGEST_RUN`, `ID_DI_INGEST_MANIFEST` e
#'   `PROFILE_COLUMN_COUNT` (`integer64`, colunas gravadas; 0 no MERGE).
#'
#' @seealso \code{\link{GatherTableStatsOracle}}, \code{\link{PublishManifest}}
#'
#' @references
#' Abedjan, Z.; Golab, L.; Naumann, F. (2015). Profiling relational data: a survey. The
#' VLDB Journal, 24(4), 557-581. \url{https://doi.org/10.1007/s00778-015-0389-y}
#'
#' Tukey, J. W. (1977). Exploratory Data Analysis. Addison-Wesley.
#'
#' ISO 8601-1:2019. Date and time: Representations for information interchange.
#'
#' @author
#' {{< include /authors/authors.qmd >}}
#'
#' @examples
#' \dontrun{
#' profileColumn <- PublishProfile(
#'   tableStats = tableStats,
#'   tableStructure = tableStructure
#' )
#' }
#'
#' @export
PublishProfile <- function(tableStats, tableStructure){

  ## Le a execucao e o manifesto da entrega
  LoggerPipelineBlock("Le a execucao e o manifesto da entrega")

  # Execucao em curso
  ingestRunId <- ConfigGet("ingest_run_id")

  # Manifesto da tabela no mes
  manifestId <- Db("DI_INGEST_MANIFEST", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!tableStats$DATA_REFERENCIA,
      TABLE_NAME == !!tableStats$TABLE_NAME
    ) |>
    DbPull("ID_DI_INGEST_MANIFEST")

  # Perfil da entrega, ainda sem colunas gravadas
  profileColumn <- tableStats |>
    select(
      TABLE_CODE,
      DATA_REFERENCIA,
      TABLE_NAME,
      LOAD_MODE,
      PARTITION_NAME
    ) |>
    mutate(
      ID_DI_INGEST_RUN = ingestRunId,
      ID_DI_INGEST_MANIFEST = manifestId,
      PROFILE_COLUMN_COUNT = as.integer64(0L)
    )

  ## Nao grava perfil no MERGE
  if(tableStats$LOAD_MODE == "MERGE"){
    return(profileColumn)
  }

  ## Le as estatisticas da particao coletadas pelo Oracle
  LoggerPipelineBlock("Le as estatisticas da particao coletadas pelo Oracle")
  # Linhas da particao
  partitionRows <- Db(
    tableName = "USER_TAB_PARTITIONS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      TABLE_NAME == !!tableStats$TABLE_NAME,
      PARTITION_NAME == !!tableStats$PARTITION_NAME
    ) |>
    DbPull(columnName = "NUM_ROWS")

  # Estatisticas de cada coluna na particao, com a data da coleta em texto ISO 8601
  columnStats <- Db(
    tableName = "USER_PART_COL_STATISTICS",
    schemaName = "SYS",
    exibirTabela = FALSE
  ) |>
    filter(
      TABLE_NAME == !!tableStats$TABLE_NAME,
      PARTITION_NAME == !!tableStats$PARTITION_NAME
    ) |>
    transmute(
      COLUMN_NAME,
      NUM_DISTINCT,
      NUM_NULLS,
      SAMPLE_SIZE,
      AVG_COL_LEN,
      HISTOGRAM,
      NUM_BUCKETS,
      LAST_ANALYZED = strftime(LAST_ANALYZED, "%Y-%m-%dT%H:%M:%S")
    ) |>
    DbCollect() |>
    mutate(NUM_ROWS = partitionRows)

  ## Junta tipo Oracle, tipo de perfil e estatisticas de cada coluna, na ordem do Oracle
  LoggerPipelineBlock("Junta tipo Oracle, tipo de perfil e estatisticas de cada coluna, na ordem do Oracle")
  profileColumns <- tableStructure$COLUMNS[[1L]] |>
    select(
      COLUMN_NAME,
      DATA_TYPE,
      DATA_PRECISION,
      DATA_SCALE,
      CHAR_LENGTH,
      TYPE_FAMILY
    ) |>
    inner_join(
      y = tableStats$COLUMN_PROFILE[[1L]],
      by = "COLUMN_NAME"
    ) |>
    inner_join(
      y = columnStats,
      by = "COLUMN_NAME"
    ) |>
    mutate(
      COLUMN_INDEX = seq_along(COLUMN_NAME),
      COLUMN_QUOTED = paste0('"', COLUMN_NAME, '"'),
      COLUMN_TYPE = fcase(
        DATA_TYPE == "NUMBER",
        paste0("NUMBER(", DATA_PRECISION, ",", DATA_SCALE, ")"),
        DATA_TYPE %in% c("VARCHAR2", "CHAR"),
        paste0(DATA_TYPE, "(", CHAR_LENGTH, ")"),
        default = DATA_TYPE
      ),
      ISO_FORMAT = fifelse(
        test = DATA_TYPE == "DATE",
        yes = r"(YYYY-MM-DD"T"HH24:MI:SS)",
        no = r"(YYYY-MM-DD"T"HH24:MI:SS.FF6)"
      ),
      NUM_ROWS = as.integer64(NUM_ROWS),
      QTD_NULL = as.integer64(NUM_NULLS),
      QTD_DISTINCT = as.integer64(NUM_DISTINCT)
    )

  # Coluna sem nenhum valor nao tem medida nem frequencia
  profileColumns <- profileColumns |>
    mutate(
      PROFILE_TYPE = fifelse(
        test = QTD_NULL == NUM_ROWS,
        yes = "NONE",
        no = PROFILE_TYPE
      )
    )

  ## Monta as medidas de uma passada pela particao: extremos, continuas e datas
  LoggerPipelineBlock("Monta as medidas de uma passada pela particao: extremos, continuas e datas")

  # Filtro da particao do mes
  partitionQuery <- paste0("WHERE DATA_REFERENCIA = DATE '", tableStats$DATA_REFERENCIA, "'")

  # Datas sentinela procuradas nas colunas DATE
  sentinelDates <- c("0001-01-01", "1900-01-01", "9999-12-31")

  # Quantis do contrato
  quantileLevels <- c("01", "05", "25", "50", "75", "95", "99")

  # Menor e maior valor de todas as colunas; datas no formato ISO 8601
  extremeExpressions <- with(
    data = profileColumns,
    expr = fifelse(
      test = TYPE_FAMILY == "DATETIME",
      yes = paste0(
        "TO_CHAR(MIN(", COLUMN_QUOTED, "), '", ISO_FORMAT, "') AS L_", COLUMN_INDEX,
        ", TO_CHAR(MAX(", COLUMN_QUOTED, "), '", ISO_FORMAT, "') AS H_", COLUMN_INDEX
      ),
      no = paste0(
        "MIN(", COLUMN_QUOTED, ") AS L_", COLUMN_INDEX,
        ", MAX(", COLUMN_QUOTED, ") AS H_", COLUMN_INDEX
      )
    )
  )

  # Colunas continuas
  continuousColumns <- profileColumns |>
    filter(PROFILE_TYPE == "CONTINUOUS")

  # Colunas de data
  dateColumns <- profileColumns |>
    filter(PROFILE_TYPE == "DATE")

  # Media, desvio, quantis, zeros e negativos das continuas
  continuousExpressions <- map2_chr(
    .x = continuousColumns$COLUMN_QUOTED,
    .y = continuousColumns$COLUMN_INDEX,
    .f = function(columnQuoted, columnIndex){

      # Quantis da coluna
      quantileExpressions <- paste0(
        "PERCENTILE_CONT(0.", quantileLevels, ") WITHIN GROUP (ORDER BY ", columnQuoted,
        ") AS Q", quantileLevels, "_", columnIndex
      )

      # Medidas da coluna
      columnExpressions <- stri_flatten(
        str = c(
          paste0("AVG(", columnQuoted, ") AS A_", columnIndex),
          paste0("STDDEV(", columnQuoted, ") AS SD_", columnIndex),
          quantileExpressions,
          paste0("COUNT(CASE WHEN ", columnQuoted, " = 0 THEN 1 END) AS Z_", columnIndex),
          paste0("COUNT(CASE WHEN ", columnQuoted, " < 0 THEN 1 END) AS N_", columnIndex)
        ),
        collapse = ",\n  "
      )

      # Retorna as medidas da coluna
      return(columnExpressions)
    }
  )

  # Dias entre extremos, datas fora do mes, valores com hora e datas sentinela
  dateExpressions <- map2_chr(
    .x = dateColumns$COLUMN_QUOTED,
    .y = dateColumns$COLUMN_INDEX,
    .f = function(columnQuoted, columnIndex){

      # Contagem de cada data sentinela
      sentinelExpressions <- paste0(
        "COUNT(CASE WHEN TRUNC(", columnQuoted, ") = DATE '", sentinelDates,
        "' THEN 1 END) AS X", seq_along(sentinelDates), "_", columnIndex
      )

      # Medidas da coluna
      columnExpressions <- stri_flatten(
        str = c(
          paste0(
            "TRUNC(MAX(", columnQuoted, ")) - TRUNC(MIN(", columnQuoted, ")) AS R_", columnIndex
          ),
          paste0(
            "COUNT(CASE WHEN TRUNC(", columnQuoted, ", 'MM') <> DATE '",
            tableStats$DATA_REFERENCIA, "' THEN 1 END) AS O_", columnIndex
          ),
          paste0(
            "COUNT(CASE WHEN ", columnQuoted, " <> TRUNC(", columnQuoted, ") THEN 1 END) AS T_",
            columnIndex
          ),
          sentinelExpressions
        ),
        collapse = ",\n  "
      )

      # Retorna as medidas da coluna
      return(columnExpressions)
    }
  )

  # Le as medidas numa unica passada; atalho: limite de 1000 itens do SELECT, cerca de 70 colunas continuas, dividir a consulta se aparecer tabela maior
  columnMeasures <- DuckdbOracleQueryTemplate(
    fileTemplate = "oracle_query_partition_column_measures.sql",
    tagsTemplate = list(
      tag_table_name = tableStats$TABLE_NAME,
      tag_partition_query = partitionQuery,
      tag_measure_expressions = stri_flatten(
        str = c(
          extremeExpressions,
          continuousExpressions,
          dateExpressions
        ),
        collapse = ",\n  "
      )
    )
  )

  ## Conta os outliers das continuas pelas cercas de Tukey
  LoggerPipelineBlock("Conta os outliers das continuas pelas cercas de Tukey")

  # Quartis de cada continua
  firstQuartiles <- map_dbl(
    .x = continuousColumns$COLUMN_INDEX,
    .f = function(columnIndex){
      as.numeric(columnMeasures[[paste0("Q25_", columnIndex)]])
    }
  )
  thirdQuartiles <- map_dbl(
    .x = continuousColumns$COLUMN_INDEX,
    .f = function(columnIndex){
      as.numeric(columnMeasures[[paste0("Q75_", columnIndex)]])
    }
  )

  # Cercas de Tukey
  continuousColumns <- continuousColumns |>
    mutate(
      LOWER_FENCE = firstQuartiles - 1.5 * (thirdQuartiles - firstQuartiles),
      UPPER_FENCE = thirdQuartiles + 1.5 * (thirdQuartiles - firstQuartiles)
    )

  # Valores fora das cercas; atalho: cercas passadas como literal com 15 digitos, ler os quartis no proprio Oracle se a precisao importar
  outlierCounts <- tibble()

  # Le as contagens quando ha continuas
  if(nrow(continuousColumns) > 0L){
    outlierCounts <- DuckdbOracleQueryTemplate(
      fileTemplate = "oracle_query_partition_column_measures.sql",
      tagsTemplate = list(
        tag_table_name = tableStats$TABLE_NAME,
        tag_partition_query = partitionQuery,
        tag_measure_expressions = stri_flatten(
          str = with(
            data = continuousColumns,
            expr = paste0(
              "COUNT(CASE WHEN ", COLUMN_QUOTED, " < ", as.character(LOWER_FENCE), " OR ",
              COLUMN_QUOTED, " > ", as.character(UPPER_FENCE), " THEN 1 END) AS U_", COLUMN_INDEX
            )
          ),
          collapse = ",\n  "
        )
      )
    )
  }

  ## Conta os valores das colunas ENUM e BINARY, os dias da semana e as horas das datas
  LoggerPipelineBlock("Conta os valores das colunas ENUM e BINARY, os dias da semana e as horas das datas")

  # Valor de cada coluna como texto: numero com ponto decimal, data no formato ISO 8601
  profileColumns <- profileColumns |>
    mutate(
      VALUE_TEXT = fcase(
        TYPE_FAMILY == "NUMBER",
        paste0("TO_CHAR(", COLUMN_QUOTED, ", 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,''')"),
        TYPE_FAMILY == "DATETIME",
        paste0("TO_CHAR(", COLUMN_QUOTED, ", '", ISO_FORMAT, "')"),
        default = COLUMN_QUOTED
      )
    )

  # Valores com hora diferente de meia-noite em cada coluna de data
  timeCounts <- map_dbl(
    .x = dateColumns$COLUMN_INDEX,
    .f = function(columnIndex){
      as.numeric(columnMeasures[[paste0("T_", columnIndex)]])
    }
  )

  # Colunas de data com hora
  timeColumns <- dateColumns$COLUMN_NAME[timeCounts > 0]

  # Agrupamentos: valor nas ENUM e BINARY, dia da semana nas DATE, hora nas DATE com hora
  frequencyBuckets <- bind_rows(
    profileColumns |>
      filter(PROFILE_TYPE %in% c("ENUM", "BINARY")) |>
      transmute(
        COLUMN_NAME,
        COLUMN_QUOTED,
        BUCKET_KIND = "VALUE",
        BUCKET_EXPRESSION = VALUE_TEXT
      ),
    dateColumns |>
      transmute(
        COLUMN_NAME,
        COLUMN_QUOTED,
        BUCKET_KIND = "WEEKDAY",
        BUCKET_EXPRESSION = paste0(
          "TO_CHAR(TRUNC(", COLUMN_QUOTED, ") - TRUNC(", COLUMN_QUOTED, ", 'IW') + 1)"
        )
      ),
    dateColumns |>
      filter(COLUMN_NAME %in% timeColumns) |>
      transmute(
        COLUMN_NAME,
        COLUMN_QUOTED,
        BUCKET_KIND = "HOUR",
        BUCKET_EXPRESSION = paste0("TO_CHAR(", COLUMN_QUOTED, ", 'HH24')")
      )
  )

  # Contagem de cada agrupamento; sem agrupamentos, nenhuma
  valueFrequencies <- tibble(
    COLUMN_NAME = character(),
    BUCKET_KIND = character(),
    BUCKET_VALUE = character(),
    BUCKET_COUNT = numeric()
  )

  # Le as contagens numa consulta, um GROUP BY por agrupamento
  if(nrow(frequencyBuckets) > 0L){
    valueFrequencies <- DuckdbOracleQueryTemplate(
      fileTemplate = "oracle_query_partition_value_frequency.sql",
      tagsTemplate = list(
        tag_frequency_queries = stri_flatten(
          str = with(
            data = frequencyBuckets,
            expr = paste0(
              "SELECT /*+ PARALLEL */ CAST('", COLUMN_NAME,
              "' AS VARCHAR2(128)) AS COLUMN_NAME, CAST('",
              BUCKET_KIND, "' AS VARCHAR2(7)) AS BUCKET_KIND, CAST(", BUCKET_EXPRESSION,
              " AS VARCHAR2(4000)) AS BUCKET_VALUE, COUNT(*) AS BUCKET_COUNT FROM ",
              tableStats$TABLE_NAME, " ", partitionQuery, " AND ", COLUMN_QUOTED,
              " IS NOT NULL GROUP BY ", BUCKET_EXPRESSION
            )
          ),
          collapse = "\nUNION ALL\n"
        )
      )
    )
  }

  ## Monta o JSON de cada coluna conforme o contrato
  LoggerPipelineBlock("Monta o JSON de cada coluna conforme o contrato")

  # Versao do calculo do no computed
  calcVersion <- "1.0.0"

  # JSON de cada coluna
  profileContents <- map_chr(
    .x = seq_len(nrow(profileColumns)),
    .f = function(rowIndex){

      # Coluna do perfil
      profileRow <- profileColumns[rowIndex, ]

      # Apelido das medidas da coluna
      columnIndex <- profileRow$COLUMN_INDEX

      # Contagens da coluna por agrupamento
      columnBuckets <- valueFrequencies |>
        filter(COLUMN_NAME == profileRow$COLUMN_NAME)

      # Extremos lidos na particao; numero como numero no JSON
      lowValue <- columnMeasures[[paste0("L_", columnIndex)]]
      highValue <- columnMeasures[[paste0("H_", columnIndex)]]
      if(profileRow$TYPE_FAMILY == "NUMBER"){
        lowValue <- as.numeric(lowValue)
        highValue <- as.numeric(highValue)
      }

      # Estatisticas do dicionario
      oracleNode <- list(
        last_analyzed = profileRow$LAST_ANALYZED,
        sample_size = fcoalesce(as.numeric(profileRow$SAMPLE_SIZE), 0),
        avg_col_len = fcoalesce(as.numeric(profileRow$AVG_COL_LEN), 0),
        low_value = lowValue,
        high_value = highValue,
        histogram = fcoalesce(profileRow$HISTOGRAM, "NONE"),
        num_buckets = fcoalesce(as.numeric(profileRow$NUM_BUCKETS), 0)
      )

      # Valores com contagem nas ENUM e BINARY; numero volta a ser numero
      valueBuckets <- columnBuckets |>
        filter(BUCKET_KIND == "VALUE")
      bucketValues <- valueBuckets$BUCKET_VALUE

      # Numero como numero no JSON
      if(profileRow$TYPE_FAMILY == "NUMBER"){
        bucketValues <- as.numeric(bucketValues)
      }

      # Frequencias so nas ENUM e BINARY
      if(profileRow$PROFILE_TYPE %in% c("ENUM", "BINARY")){
        oracleNode$frequencies <- map2(
          .x = bucketValues,
          .y = as.numeric(valueBuckets$BUCKET_COUNT),
          .f = function(bucketValue, bucketCount){
            list(
              value = bucketValue,
              count = bucketCount
            )
          }
        )
      }

      # Perfil da coluna: versao do contrato e estatisticas do dicionario
      profileContent <- list(
        schema_version = "1.0.0",
        oracle = oracleNode
      )

      # Medidas das continuas
      if(profileRow$PROFILE_TYPE == "CONTINUOUS"){

        # Cercas e outliers da coluna
        fenceRow <- continuousColumns |>
          filter(COLUMN_NAME == profileRow$COLUMN_NAME)

        # No computed das continuas
        profileContent$computed <- list(
          calc_version = calcVersion,
          continuous = c(
            list(
              mean = as.numeric(columnMeasures[[paste0("A_", columnIndex)]]),
              std = as.numeric(columnMeasures[[paste0("SD_", columnIndex)]])
            ),
            set_names(
              x = map(
                .x = quantileLevels,
                .f = function(quantileLevel){
                  as.numeric(columnMeasures[[paste0("Q", quantileLevel, "_", columnIndex)]])
                }
              ),
              nm = paste0("q", quantileLevels)
            ),
            list(
              qtd_zeros = as.numeric(columnMeasures[[paste0("Z_", columnIndex)]]),
              qtd_negative = as.numeric(columnMeasures[[paste0("N_", columnIndex)]]),
              tukey_lower_fence = fenceRow$LOWER_FENCE,
              tukey_upper_fence = fenceRow$UPPER_FENCE,
              qtd_outliers = as.numeric(outlierCounts[[paste0("U_", columnIndex)]])
            )
          )
        )
      }

      # Medidas das datas
      if(profileRow$PROFILE_TYPE == "DATE"){

        # Contagem por dia da semana ISO, com zero nos dias ausentes
        weekdayBuckets <- columnBuckets |>
          filter(BUCKET_KIND == "WEEKDAY")
        weekdayKeys <- as.character(1:7)
        weekdayCounts <- fcoalesce(
          as.numeric(weekdayBuckets$BUCKET_COUNT)[fmatch(weekdayKeys, weekdayBuckets$BUCKET_VALUE)],
          0
        )

        # Contagem de cada data sentinela encontrada
        sentinelCounts <- map_dbl(
          .x = seq_along(sentinelDates),
          .f = function(sentinelIndex){
            as.numeric(columnMeasures[[paste0("X", sentinelIndex, "_", columnIndex)]])
          }
        )

        # Datas sentinela presentes na coluna
        sentinelFound <- (sentinelCounts > 0)

        # No date
        dateNode <- list(
          days_span = as.numeric(columnMeasures[[paste0("R_", columnIndex)]]),
          count_by_weekday = as.list(set_names(x = weekdayCounts, nm = weekdayKeys)),
          qtd_outside_reference = as.numeric(columnMeasures[[paste0("O_", columnIndex)]]),
          sentinels = map2(
            .x = sentinelDates[sentinelFound],
            .y = sentinelCounts[sentinelFound],
            .f = function(sentinelDate, sentinelCount){
              list(
                value = sentinelDate,
                count = sentinelCount
              )
            }
          )
        )

        # Contagem por hora so quando a coluna tem hora
        if(profileRow$COLUMN_NAME %in% timeColumns){
          hourBuckets <- columnBuckets |>
            filter(BUCKET_KIND == "HOUR")
          hourKeys <- stri_pad_left(
            str = as.character(0:23),
            width = 2L,
            pad = "0"
          )
          hourCounts <- fcoalesce(
            as.numeric(hourBuckets$BUCKET_COUNT)[fmatch(hourKeys, hourBuckets$BUCKET_VALUE)],
            0
          )
          dateNode$count_by_hour <- as.list(set_names(x = hourCounts, nm = hourKeys))
        }

        # No computed das datas
        profileContent$computed <- list(
          calc_version = calcVersion,
          date = dateNode
        )
      }

      # JSON da coluna
      profileJson <- as.character(
        toJSON(
          x = profileContent,
          auto_unbox = TRUE,
          null = "null",
          na = "null",
          digits = NA
        )
      )

      # Retorna o JSON da coluna
      return(profileJson)
    }
  )

  ## Monta as linhas do perfil das colunas
  LoggerPipelineBlock("Monta as linhas do perfil das colunas")
  profileRows <- profileColumns |>
    transmute(
      DATA_REFERENCIA = as.Date(tableStats$DATA_REFERENCIA),
      TABLE_NAME = tableStats$TABLE_NAME,
      COLUMN_NAME,
      COLUMN_TYPE,
      PROFILE_TYPE,
      PROFILE_TYPE_SOURCE,
      QTD_NULL,
      NULL_PERCENTAGE = fifelse(
        test = NUM_ROWS > 0,
        yes = round(100 * as.numeric(QTD_NULL) / as.numeric(NUM_ROWS), 6L),
        no = 0
      ),
      QTD_DISTINCT,
      ID_DI_INGEST_RUN = ingestRunId,
      PROFILE_CONTENT = profileContents
    )

  ## Grava as linhas na tabela temporaria do DuckDB, apagada ao sair
  LoggerPipelineBlock("Grava as linhas na tabela temporaria do DuckDB, apagada ao sair")

  # Tags da tabela temporaria
  profileTags <- list(tag_table_name = tableStats$TABLE_NAME)

  # Cria a tabela temporaria
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_create_table_profile_column.sql",
    tagsTemplate = profileTags
  )

  # Apaga a tabela temporaria ao sair, com ou sem erro
  on.exit(
    DuckdbExecuteTemplate(
      fileTemplate = "duckdb_drop_table_profile_column.sql",
      tagsTemplate = profileTags
    ),
    add = TRUE
  )

  # Grava as linhas
  DuckdbWriteTable(
    tableCatalog = "dk",
    tableName = paste0(tableStats$TABLE_NAME, "_PROFILE_COLUMN"),
    tableValue = profileRows
  )

  ## Confere todo JSON contra o contrato do BLOB
  LoggerPipelineBlock("Confere todo JSON contra o contrato do BLOB")

  # Arquivo do contrato, na pasta Sources do projeto
  contractFile <- file.path(
    dirname(tar_path_script()),
    "Sources",
    "contract_DQ_PROFILE_COLUMN_PROFILE_CONTENT.json"
  )

  # Colunas com JSON fora do contrato
  invalidCount <- DuckdbGetQueryTemplate(
    fileTemplate = "duckdb_query_contract_invalid.sql",
    tagsTemplate = list(
      tag_table_name = paste0("dk.main.", tableStats$TABLE_NAME, "_PROFILE_COLUMN"),
      tag_content_column = "PROFILE_CONTENT",
      tag_contract_file = contractFile
    )
  )$N_INVALID

  # Interrompe quando algum JSON nao atende ao contrato
  if(invalidCount > 0L){
    cli_abort("{invalidCount} coluna(s) do perfil fora do contrato {.file {basename(contractFile)}}.")
  }

  ## Apaga o perfil do mes gravado por execucao anterior
  LoggerPipelineBlock("Apaga o perfil do mes gravado por execucao anterior")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_delete_dq_profile.sql",
    tagsTemplate = list(
      tag_data_referencia = as.character(tableStats$DATA_REFERENCIA),
      tag_table_name = tableStats$TABLE_NAME
    )
  )

  ## Grava o perfil da tabela ligado a execucao e ao manifesto
  LoggerPipelineBlock("Grava o perfil da tabela ligado a execucao e ao manifesto")
  DuckdbOracleExecuteTemplate(
    fileTemplate = "oracle_insert_DQ_PROFILE_TABLE.sql",
    tagsTemplate = list(
      tag_data_referencia = as.character(tableStats$DATA_REFERENCIA),
      tag_table_name = tableStats$TABLE_NAME,
      tag_partition_name = tableStats$PARTITION_NAME,
      tag_ingest_run_id = ingestRunId,
      tag_manifest_id = manifestId
    )
  )

  ## Grava o perfil das colunas
  LoggerPipelineBlock("Grava o perfil das colunas")
  DuckdbExecuteTemplate(
    fileTemplate = "duckdb_insert_DQ_PROFILE_COLUMN.sql",
    tagsTemplate = list(
      tag_oracle_schema = Sys.getenv("ORACLE_DB_NAME"),
      tag_table_name = tableStats$TABLE_NAME
    )
  )

  ## Confere o perfil gravado
  LoggerPipelineBlock("Confere o perfil gravado")

  # Colunas esperadas
  profileColumnCount <- as.integer64(nrow(profileRows))

  # Colunas gravadas da tabela no mes
  savedColumnCount <- Db("DQ_PROFILE_COLUMN", exibirTabela = FALSE) |>
    filter(
      DATA_REFERENCIA == !!tableStats$DATA_REFERENCIA,
      TABLE_NAME == !!tableStats$TABLE_NAME
    ) |>
    count() |>
    DbPull("n") |>
    as.integer64()

  # Interrompe quando falta ou sobra coluna
  if(savedColumnCount != profileColumnCount){
    cli_abort("Perfil com {savedColumnCount} colunas gravadas; esperado {profileColumnCount}.")
  }

  ## Registra o perfil no log do pipeline
  LoggerPipelineBlock(
    blockDescription = "Registra o perfil no log do pipeline",
    TABLE_NAME = tableStats$TABLE_NAME,
    PROFILE_COLUMN_COUNT = as.character(profileColumnCount)
  )

  ## Monta o perfil gravado com a quantidade de colunas
  LoggerPipelineBlock("Monta o perfil gravado com a quantidade de colunas")
  profileColumn <- profileColumn |>
    mutate(PROFILE_COLUMN_COUNT = profileColumnCount)

  # Retorna o perfil gravado
  return(profileColumn)
}
####
## Fim
#
