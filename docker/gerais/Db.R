Db <- function(tableName, schemaName = NULL, exibirTabela = TRUE){

  ## Nome com ponto: tabela do DuckDB em <catalogo>.<tabela> (schema main) ou
  ## <catalogo>.<schema>.<tabela>; catalogo vazio e o DuckDB local
  if(grepl(pattern = ".", x = tableName, fixed = TRUE)){

    # Partes do nome separadas pelos pontos
    nameParts <- stri_split_fixed(
      str = tableName,
      pattern = "."
    )[[1L]]

    # Com duas partes, o schema e main
    if(length(nameParts) == 2L){
      nameParts <- c(nameParts[1L], "main", nameParts[2L])
    }

    # Sem catalogo, o DuckDB local
    if(nameParts[1L] == ""){
      nameParts[1L] <- "memory"
    }

    # Catalogos anexados ao DuckDB
    duckdbCatalogs <- DuckdbGetQuery(
      "SELECT database_name FROM duckdb_databases()"
    )$database_name

    # Nome com catalogo, schema e tabela
    hasThreeParts <- (length(nameParts) == 3L)

    # Catalogo anexado ao DuckDB
    isAttachedCatalog <- (nameParts[1L] %in% duckdbCatalogs)

    # Schema e tabela informados
    hasSchemaTable <- all(nameParts[-1L] != "")

    ## Nome valido: le a tabela preguicosa do DuckDB
    if(hasThreeParts && isAttachedCatalog && hasSchemaTable){

      # Catalogo, schema e tabela
      tableId <- Id(
        catalog = nameParts[1L],
        schema = nameParts[2L],
        table = nameParts[3L]
      )

      # Tabela preguicosa do dbplyr
      duckdbTable <- tbl(
        src = DuckdbConnection(),
        from = tableId
      )

      # Retorna a tabela preguicosa do dbplyr
      return(duckdbTable)
    }

    # Nome invalido para o DuckDB segue para o Oracle
    cli_warn(
      "O nome {.val {tableName}} não aponta para o DuckDB; a leitura segue pelo Oracle."
    )
  }

  ## Nome sem ponto ou invalido: tabela do Oracle. Substituto de teste da Db corporativa,
  ## que le pelo ROracle; no Docker le pelo catalogo ora e exibirTabela e ignorado
  if(is.null(schemaName)){
    schemaName <- Sys.getenv("GPC_ORACLE_DB_SCHE")
  }

  # Catalogo ora, schema e tabela
  tableId <- Id(
    catalog = "ora",
    schema = schemaName,
    table = tableName
  )

  ## Le a tabela preguicosa do dbplyr
  oracleTable <- tbl(
    src = DuckdbConnection(),
    from = tableId
  )

  # Retorna a tabela preguicosa do dbplyr
  return(oracleTable)
}
####
## Fim
#
