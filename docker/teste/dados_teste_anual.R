#' @title Layouts, linhas e violações do teste anual
#'
#' @description
#' Define os layouts das sete tabelas do teste anual, no formato da
#' extração, as funções que montam as linhas de cada tabela em cada mês de 2026
#' e o plano de violações de cada mês.
#'
#' @details
#' Lido por `docker/teste/executar_teste_anual.R`. Os valores seguem o formato
#' do extrator: `;` como separador, sem cabeçalho, `NUMERICO` com casas decimais escrito
#' com espaço ou sinal, zeros à esquerda e vírgula (` 0000000000000650,30`), `DATA` em
#' `YYYYMMDD` e `DATAHORA` em `DD/MM/YYYY HH24:MI:SS.FF` com nove dígitos de fração.
#'
#' `annualViolations` tem uma linha por valor inválido: tabela, mês, linha do TXT,
#' coluna e valor posto no lugar. A coluna `LINHA` troca a linha inteira: `curta`
#' tira o último campo e `longa` acrescenta um campo. Meses sem linha no plano são
#' perfeitos. As violações das tabelas `MERGE` caem só em chaves já carregadas no
#' mês 1 e ficam em uma por mês, abaixo do limite de 2%. `annualFailures` traz os
#' meses em que a tabela passa do limite de propósito.
#'
#' No mês 2 a `TST_GRUPO_GESTAO` repete o arquivo do mês 1. No mês 8 os textos
#' chegam em minúsculas, com acentos e espaços duplicados, sem ser violação. A
#' `TST_LANCAMENTO_DIARIO` não traz `DATA_REFERENCIA` no layout: no Oracle ela é
#' coluna virtual com o mês da `DATA_MOVIMENTO`. Todos os dados são fictícios.
#'
#' A variável de ambiente `TEST_SEED_OFFSET` (padrão 0) desloca as sementes: o Docker do
#' GitHub usa outro valor, e os valores das linhas mudam sem mudar o plano de violações.
#'
#' @references
#' Nenhuma referência verificável identificada.
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

## Layouts das tabelas, no formato do layout da extracao

# Layout de cada tabela pelo codigo
annualLayouts <- list(
  # Parcelas mensais (APPEND), no formato do extrator
  tstv05 = tibble(
    CAMPO = c("DATA_REFERENCIA", "COD_CONTA_BIB", "SEQUENCIA_CLIENTE", "VALOR_PARCELA",
      "CONTA_CORRENTE", "COD_AGENCIA", "IND_PESSOA_FISCAL", "QUANTIDADE_11"),
    TIPO = c("DATA", "CARACTER", "CARACTER", "NUMERICO", "CARACTER", "NUMERICO", "CARACTER",
      "NUMERICO"),
    TAM = c(8L, 8L, 15L, 20L, 10L, 4L, 1L, 11L),
    DEC = c(0L, 0L, 0L, 2L, 0L, 0L, 0L, 0L),
    FORMATO = c("YYYYMMDD", "", "", "", "", "", "", "")
  ),
  # Saldos mensais das contas (APPEND)
  tstv07 = tibble(
    CAMPO = c("DATA_REFERENCIA", "COD_AGENCIA", "CONTA_CORRENTE", "SALDO_DISPONIVEL",
      "LIMITE_CREDITO", "DATA_ABERTURA", "IND_SITUACAO"),
    TIPO = c("DATA", "NUMERICO", "CARACTER", "NUMERICO", "NUMERICO", "DATA", "CARACTER"),
    TAM = c(8L, 4L, 10L, 18L, 15L, 8L, 1L),
    DEC = c(0L, 0L, 0L, 2L, 2L, 0L, 0L),
    FORMATO = c("YYYYMMDD", "", "", "", "", "YYYYMMDD", "")
  ),
  # Transacoes mensais (APPEND)
  tstv09 = tibble(
    CAMPO = c("DATA_REFERENCIA", "ID_TRANSACAO", "DATAHORA_TRANSACAO", "COD_CANAL",
      "VALOR_TRANSACAO", "TIPO_LANCAMENTO", "DESCRICAO"),
    TIPO = c("DATA", "NUMERICO", "DATAHORA", "NUMERICO", "NUMERICO", "CARACTER", "CARACTER"),
    TAM = c(8L, 14L, 29L, 2L, 17L, 1L, 40L),
    DEC = c(0L, 0L, 0L, 0L, 2L, 0L, 0L),
    FORMATO = c("YYYYMMDD", "", "DD/MM/YYYY HH24:MI:SS.FF", "", "", "", "")
  ),
  # Grupos de gestao (MERGE), no formato do extrator
  tstv06 = tibble(
    CAMPO = c("COD_GRUPO_GESTAO_BIB", "NOME_GRUPO_GESTAO", "IND_SITUACAO", "ULT_ATUALIZACAO"),
    TIPO = c("CARACTER", "CARACTER", "CARACTER", "DATAHORA"),
    TAM = c(3L, 30L, 1L, 29L),
    DEC = c(0L, 0L, 0L, 0L),
    FORMATO = c("", "", "", "DD/MM/YYYY HH24:MI:SS.FF")
  ),
  # Agencias (MERGE)
  tstv08 = tibble(
    CAMPO = c("COD_AGENCIA", "NOME_AGENCIA", "UF", "DATA_INAUGURACAO", "ULT_ATUALIZACAO"),
    TIPO = c("NUMERICO", "CARACTER", "CARACTER", "DATA", "DATAHORA"),
    TAM = c(4L, 40L, 2L, 8L, 29L),
    DEC = c(0L, 0L, 0L, 0L, 0L),
    FORMATO = c("", "", "", "YYYYMMDD", "DD/MM/YYYY HH24:MI:SS.FF")
  ),
  # Produtos (MERGE)
  tstv10 = tibble(
    CAMPO = c("COD_PRODUTO", "NOME_PRODUTO", "TAXA_MENSAL", "IND_SITUACAO", "ULT_ATUALIZACAO"),
    TIPO = c("CARACTER", "CARACTER", "NUMERICO", "CARACTER", "DATAHORA"),
    TAM = c(5L, 30L, 8L, 1L, 29L),
    DEC = c(0L, 0L, 4L, 0L, 0L),
    FORMATO = c("", "", "", "", "DD/MM/YYYY HH24:MI:SS.FF")
  ),
  # Lancamentos diarios (APPEND), sem DATA_REFERENCIA no layout
  tstv11 = tibble(
    CAMPO = c("DATA_MOVIMENTO", "ID_LANCAMENTO", "COD_AGENCIA", "VALOR_LANCAMENTO", "HISTORICO"),
    TIPO = c("DATA", "NUMERICO", "NUMERICO", "NUMERICO", "CARACTER"),
    TAM = c(8L, 12L, 4L, 15L, 30L),
    DEC = c(0L, 0L, 0L, 2L, 0L),
    FORMATO = c("YYYYMMDD", "", "", "", "")
  )
)

# Nome da tabela Oracle de cada codigo
annualTables <- c(
  tstv05 = "TST_PARCELA",
  tstv07 = "TST_SALDO_CONTA",
  tstv09 = "TST_TRANSACAO",
  tstv06 = "TST_GRUPO_GESTAO",
  tstv08 = "TST_AGENCIA",
  tstv10 = "TST_PRODUTO",
  tstv11 = "TST_LANCAMENTO_DIARIO"
)

# Lote (ZIP) de cada codigo
annualZips <- c(
  tstv05 = "bdqv01",
  tstv07 = "bdqv01",
  tstv09 = "bdqv01",
  tstv06 = "bdqv02",
  tstv08 = "bdqv02",
  tstv10 = "bdqv02",
  tstv11 = "bdqv01"
)

## Formatos do extrator

# Data em YYYYMMDD
ComposeExtractorDate <- function(dateValue){
  extractorDate <- str_remove_all(as.character(dateValue), "-")
  return(extractorDate)
}

# Instante em DD/MM/YYYY HH24:MI:SS.FF, com seis digitos de microssegundo e tres zeros
ComposeExtractorInstant <- function(dateValue, secondValue, microValue){
  dateText <- as.character(dateValue)
  extractorInstant <- paste0(
    str_sub(dateText, 9L, 10L), "/", str_sub(dateText, 6L, 7L), "/", str_sub(dateText, 1L, 4L),
    " ", str_pad(string = secondValue %/% 3600L, width = 2L, pad = "0"),
    ":", str_pad(string = secondValue %% 3600L %/% 60L, width = 2L, pad = "0"),
    ":", str_pad(string = secondValue %% 60L, width = 2L, pad = "0"),
    ".", str_pad(string = microValue, width = 6L, pad = "0"), "000"
  )
  return(extractorInstant)
}

# Numero com casas decimais a partir do valor inteiro escalado (centavos, por exemplo):
# espaco ou sinal, parte inteira com zeros a esquerda, virgula e as casas
ComposeExtractorNumber <- function(scaledValue, numberSize, numberDecimal){
  scaleFactor <- 10L^numberDecimal
  integerPart <- str_pad(
    string = as.character(as.integer(abs(scaledValue) %/% scaleFactor)),
    width = numberSize - numberDecimal - 2L,
    pad = "0"
  )
  decimalPart <- str_pad(
    string = as.character(as.integer(abs(scaledValue) %% scaleFactor)),
    width = numberDecimal,
    pad = "0"
  )
  signText <- fifelse(
    test = (scaledValue < 0L),
    yes = "-",
    no = " "
  )
  extractorNumber <- paste0(signText, integerPart, ",", decimalPart)
  return(extractorNumber)
}

# Texto como o extrator manda: maiusculas sem acento; no mes 8, minusculas com acentos e
# espacos duplicados, que o pipeline deve tratar
ComposeExtractorText <- function(textValue, monthNumber){
  extractorText <- stri_trans_general(str = toupper(textValue), id = "Latin-ASCII")
  if(monthNumber == 8L){
    extractorText <- paste0(" ", str_replace(tolower(textValue), " ", "  "), " ")
  }
  return(extractorText)
}

## Colunas de cada tabela no mes, em texto e na ordem do layout

# Deslocamento das sementes: cada ambiente de teste gera valores proprios
annualSeed <- as.integer(Sys.getenv("TEST_SEED_OFFSET", unset = "0"))

# Primeiro dia do mes de 2026
ComposeMonthStart <- function(monthNumber){
  monthStart <- make_date(year = 2026L, month = monthNumber, day = 1L)
  return(monthStart)
}

# Parcelas: 1.500 linhas por mes, 5.000 em dezembro
ComposeParcelaColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 5L + annualSeed)
  rowCount <- fifelse(
    test = (monthNumber == 12L),
    yes = 5000L,
    no = 1500L
  )
  rowIds <- seq_len(rowCount)
  parcelaColumns <- tibble(
    DATA_REFERENCIA = ComposeExtractorDate(ComposeMonthStart(monthNumber)),
    COD_CONTA_BIB = as.character(50000000L + rowIds),
    SEQUENCIA_CLIENTE = str_pad(string = rowIds, width = 15L, pad = "0"),
    VALOR_PARCELA = ComposeExtractorNumber(
      scaledValue = sample.int(n = 10000000L, size = rowCount, replace = TRUE),
      numberSize = 20L,
      numberDecimal = 2L
    ),
    CONTA_CORRENTE = paste0("35", str_pad(string = rowIds, width = 8L, pad = "0")),
    COD_AGENCIA = str_pad(string = rowIds %% 300L + 1L, width = 4L, pad = "0"),
    IND_PESSOA_FISCAL = sample(x = c("F", "J"), size = rowCount, replace = TRUE),
    QUANTIDADE_11 = as.character(sample.int(n = 12L, size = rowCount, replace = TRUE))
  )
  return(parcelaColumns)
}

# Saldos: 800 contas por mes, saldo negativo permitido
ComposeSaldoColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 7L + annualSeed)
  rowCount <- 800L
  rowIds <- seq_len(rowCount)
  saldoColumns <- tibble(
    DATA_REFERENCIA = ComposeExtractorDate(ComposeMonthStart(monthNumber)),
    COD_AGENCIA = str_pad(string = rowIds %% 300L + 1L, width = 4L, pad = "0"),
    CONTA_CORRENTE = paste0("35", str_pad(string = rowIds, width = 8L, pad = "0")),
    SALDO_DISPONIVEL = ComposeExtractorNumber(
      scaledValue = sample.int(n = 100000000L, size = rowCount, replace = TRUE) - 50000000L,
      numberSize = 18L,
      numberDecimal = 2L
    ),
    LIMITE_CREDITO = ComposeExtractorNumber(
      scaledValue = sample.int(n = 5000000L, size = rowCount, replace = TRUE) - 1L,
      numberSize = 15L,
      numberDecimal = 2L
    ),
    DATA_ABERTURA = ComposeExtractorDate(make_date(2000L, 1L, 1L) + (rowIds * 37L) %% 9000L),
    IND_SITUACAO = sample(x = c("A", "B", "E"), size = rowCount, replace = TRUE)
  )
  return(saldoColumns)
}

# Transacoes: 1.200 por mes, identificador unico no ano
ComposeTransacaoColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 9L + annualSeed)
  rowCount <- 1200L
  rowIds <- seq_len(rowCount)
  monthStart <- ComposeMonthStart(monthNumber)
  transacaoColumns <- tibble(
    DATA_REFERENCIA = ComposeExtractorDate(monthStart),
    ID_TRANSACAO = as.character(monthNumber * 1000000L + rowIds),
    DATAHORA_TRANSACAO = ComposeExtractorInstant(
      dateValue = monthStart + rowIds %% days_in_month(monthStart),
      secondValue = (rowIds * 97L) %% 86400L,
      microValue = (rowIds * 7919L) %% 1000000L
    ),
    COD_CANAL = str_pad(
      string = sample.int(n = 12L, size = rowCount, replace = TRUE),
      width = 2L,
      pad = "0"
    ),
    VALOR_TRANSACAO = ComposeExtractorNumber(
      scaledValue = sample.int(n = 2000000L, size = rowCount, replace = TRUE),
      numberSize = 17L,
      numberDecimal = 2L
    ),
    TIPO_LANCAMENTO = sample(x = c("C", "D"), size = rowCount, replace = TRUE),
    DESCRICAO = ComposeExtractorText(
      textValue = sample(
        x = c("Pagamento de boleto", "Pix recebido", "Transferência enviada", "Saque no caixa",
          "Depósito em espécie", "Compra no débito", "Tarifa de manutenção"),
        size = rowCount,
        replace = TRUE
      ),
      monthNumber = monthNumber
    )
  )
  return(transacaoColumns)
}

# Grupos de gestao: 74 no mes 1, mais 2 por mes; o mes 2 repete o arquivo do mes 1
ComposeGrupoColumns <- function(monthNumber){
  sourceMonth <- fifelse(
    test = (monthNumber == 2L),
    yes = 1L,
    no = monthNumber
  )
  set.seed(sourceMonth * 1000L + 6L + annualSeed)
  rowCount <- 74L + 2L * (sourceMonth - 1L)
  rowIds <- seq_len(rowCount)
  grupoNames <- c("Cartas de crédito", "Câmbio importação", "Crédito rural", "Poupança",
    "Consórcio", "Previdência", "Seguros", "Cartões")
  grupoColumns <- tibble(
    COD_GRUPO_GESTAO_BIB = str_pad(string = rowIds, width = 3L, pad = "0"),
    NOME_GRUPO_GESTAO = ComposeExtractorText(
      textValue = paste(grupoNames[rowIds %% 8L + 1L], rowIds),
      monthNumber = sourceMonth
    ),
    IND_SITUACAO = sample(x = c("A", "I"), size = rowCount, replace = TRUE),
    ULT_ATUALIZACAO = ComposeExtractorInstant(
      dateValue = ComposeMonthStart(sourceMonth) + rowIds %% 28L,
      secondValue = (rowIds * 613L) %% 86400L,
      microValue = (rowIds * 104729L) %% 1000000L
    )
  )
  return(grupoColumns)
}

# Agencias: 80 no mes 1, mais 2 por mes
ComposeAgenciaColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 8L + annualSeed)
  rowCount <- 80L + 2L * (monthNumber - 1L)
  rowIds <- seq_len(rowCount)
  agenciaNames <- c("Centro", "São João", "Moinhos de Vento", "Petrópolis", "Menino Deus",
    "Três Figueiras", "Cristal", "Navegantes")
  agenciaColumns <- tibble(
    COD_AGENCIA = str_pad(string = rowIds, width = 4L, pad = "0"),
    NOME_AGENCIA = ComposeExtractorText(
      textValue = paste("Agência", agenciaNames[rowIds %% 8L + 1L], rowIds),
      monthNumber = monthNumber
    ),
    UF = sample(x = c("RS", "SC", "PR", "SP", "RJ", "MG", "DF"), size = rowCount, replace = TRUE),
    DATA_INAUGURACAO = ComposeExtractorDate(make_date(1990L, 1L, 1L) + rowIds * 53L),
    ULT_ATUALIZACAO = ComposeExtractorInstant(
      dateValue = ComposeMonthStart(monthNumber) + rowIds %% 28L,
      secondValue = (rowIds * 389L) %% 86400L,
      microValue = (rowIds * 15485L) %% 1000000L
    )
  )
  return(agenciaColumns)
}

# Produtos: 60 no mes 1, mais 2 por mes
ComposeProdutoColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 10L + annualSeed)
  rowCount <- 60L + 2L * (monthNumber - 1L)
  rowIds <- seq_len(rowCount)
  produtoNames <- c("Crédito pessoal", "Financiamento", "Cheque especial", "Capital de giro",
    "Antecipação", "Crédito consignado")
  produtoColumns <- tibble(
    COD_PRODUTO = paste0("P", str_pad(string = rowIds, width = 4L, pad = "0")),
    NOME_PRODUTO = ComposeExtractorText(
      textValue = paste(produtoNames[rowIds %% 6L + 1L], rowIds),
      monthNumber = monthNumber
    ),
    TAXA_MENSAL = ComposeExtractorNumber(
      scaledValue = sample.int(n = 50000L, size = rowCount, replace = TRUE),
      numberSize = 8L,
      numberDecimal = 4L
    ),
    IND_SITUACAO = sample(x = c("A", "I"), size = rowCount, replace = TRUE),
    ULT_ATUALIZACAO = ComposeExtractorInstant(
      dateValue = ComposeMonthStart(monthNumber) + rowIds %% 28L,
      secondValue = (rowIds * 211L) %% 86400L,
      microValue = (rowIds * 32452L) %% 1000000L
    )
  )
  return(produtoColumns)
}

# Lancamentos diarios: 600 por mes, um dia do mes por linha, valor nunca zero
ComposeLancamentoColumns <- function(monthNumber){
  set.seed(monthNumber * 1000L + 11L + annualSeed)
  rowCount <- 600L
  rowIds <- seq_len(rowCount)
  monthStart <- ComposeMonthStart(monthNumber)
  lancamentoColumns <- tibble(
    DATA_MOVIMENTO = ComposeExtractorDate(monthStart + (rowIds - 1L) %% days_in_month(monthStart)),
    ID_LANCAMENTO = as.character(rowIds),
    COD_AGENCIA = str_pad(string = rowIds %% 300L + 1L, width = 4L, pad = "0"),
    VALOR_LANCAMENTO = ComposeExtractorNumber(
      scaledValue = sample(x = c(-1L, 1L), size = rowCount, replace = TRUE) *
        sample.int(n = 500000L, size = rowCount, replace = TRUE),
      numberSize = 15L,
      numberDecimal = 2L
    ),
    HISTORICO = ComposeExtractorText(
      textValue = sample(
        x = c("Pix recebido", "TED enviada", "Tarifa bancária", "Rendimento", "Estorno"),
        size = rowCount,
        replace = TRUE
      ),
      monthNumber = monthNumber
    )
  )
  return(lancamentoColumns)
}

# Funcao das colunas de cada codigo
annualColumns <- list(
  tstv05 = ComposeParcelaColumns,
  tstv07 = ComposeSaldoColumns,
  tstv09 = ComposeTransacaoColumns,
  tstv06 = ComposeGrupoColumns,
  tstv08 = ComposeAgenciaColumns,
  tstv10 = ComposeProdutoColumns,
  tstv11 = ComposeLancamentoColumns
)

## Plano de violacoes: tabela, mes, linha do TXT, coluna e valor posto no lugar

annualViolations <- tribble(
  ~TABLE_CODE, ~MONTH, ~ROW, ~COLUMN, ~VALUE,
  # Mes 3: CHECK de dominio, de valor negativo e de faixa
  "tstv05", 3L, 10L, "IND_PESSOA_FISCAL", "X",
  "tstv05", 3L, 20L, "VALOR_PARCELA", "-0000000000000010,00",
  "tstv07", 3L, 5L, "LIMITE_CREDITO", "-00000000100,00",
  "tstv10", 3L, 7L, "TAXA_MENSAL", "150,0000",
  # Mes 4: NOT NULL, chave repetida, UF fora do dominio e valor zero
  "tstv05", 4L, 30L, "SEQUENCIA_CLIENTE", "",
  "tstv05", 4L, 31L, "CONTA_CORRENTE", "",
  "tstv09", 4L, 40L, "ID_TRANSACAO", "4000041",
  "tstv08", 4L, 3L, "UF", "XX",
  "tstv11", 4L, 10L, "VALOR_LANCAMENTO", " 000000000000,00",
  # Mes 6: mes de referencia errado, numero invalido, escala acima da declarada, data
  # impossivel, dominio e data diaria de outro mes
  "tstv05", 6L, 50L, "DATA_REFERENCIA", "20260501",
  "tstv05", 6L, 51L, "QUANTIDADE_11", "abc",
  "tstv05", 6L, 52L, "VALOR_PARCELA", " 0000000000000012,345",
  "tstv07", 6L, 60L, "DATA_ABERTURA", "20261301",
  "tstv06", 6L, 4L, "IND_SITUACAO", "Z",
  "tstv11", 6L, 20L, "DATA_MOVIMENTO", "20260515",
  # Mes 7: canal fora da faixa
  "tstv09", 7L, 70L, "COD_CANAL", "00",
  # Mes 8: texto acima do tamanho
  "tstv08", 8L, 6L, "NOME_AGENCIA", str_dup("A", 41L),
  # Mes 10: agencia zero, agencia acima da precisao, quantidade zero e instante impossivel
  "tstv05", 10L, 80L, "COD_AGENCIA", "0000",
  "tstv05", 10L, 81L, "COD_AGENCIA", "12345",
  "tstv05", 10L, 82L, "QUANTIDADE_11", "0",
  "tstv10", 10L, 8L, "ULT_ATUALIZACAO", "31/02/2026 10:00:00.000000000",
  # Mes 11: linha com campo a menos e a mais, separador de milhar e NOT NULL
  "tstv07", 11L, 90L, "LINHA", "curta",
  "tstv07", 11L, 91L, "LINHA", "longa",
  "tstv09", 11L, 95L, "VALOR_TRANSACAO", "1.234,56",
  "tstv06", 11L, 5L, "IND_SITUACAO", ""
) |>
  bind_rows(
    # Mes 7: a TST_PARCELA passa do limite de 2% (100 de 1.500 linhas)
    tibble(TABLE_CODE = "tstv05", MONTH = 7L, ROW = seq(15L, 1500L, 15L),
      COLUMN = "IND_PESSOA_FISCAL", VALUE = "X"),
    # Mes 10: a TST_AGENCIA passa do limite de 2% (5 de 98 linhas)
    tibble(TABLE_CODE = "tstv08", MONTH = 10L, ROW = 1:5, COLUMN = "UF", VALUE = "ZZ")
  )

# Meses em que a tabela passa do limite de proposito
annualFailures <- tibble(
  TABLE_CODE = c("tstv05", "tstv08"),
  MONTH = c(7L, 10L)
)

## Linhas do TXT da tabela no mes, com ou sem as violacoes do plano

ComposeAnnualLines <- function(tableCode, monthNumber, withViolations){

  # Colunas validas da tabela no mes
  tableColumns <- annualColumns[[tableCode]](monthNumber)

  # Violacoes da tabela no mes
  monthViolations <- annualViolations |>
    filter(
      TABLE_CODE == tableCode,
      MONTH == monthNumber,
      withViolations
    )

  # Troca o valor da coluna na linha, uma violacao por vez
  fieldViolations <- filter(monthViolations, COLUMN != "LINHA")
  tableColumns <- reduce(
    .x = seq_len(nrow(fieldViolations)),
    .f = function(violatedColumns, violationIndex){
      violatedColumn <- fieldViolations$COLUMN[violationIndex]
      violatedColumns[[violatedColumn]][fieldViolations$ROW[violationIndex]] <-
        fieldViolations$VALUE[violationIndex]
      violatedColumns
    },
    .init = tableColumns
  )

  # Linhas do TXT
  tableLines <- do.call(paste, c(as.list(tableColumns), sep = ";"))

  # Linha com um campo a menos ou a mais
  lineViolations <- filter(monthViolations, COLUMN == "LINHA")
  tableLines[lineViolations$ROW] <- fifelse(
    test = (lineViolations$VALUE == "curta"),
    yes = str_remove(tableLines[lineViolations$ROW], ";[^;]*$"),
    no = paste0(tableLines[lineViolations$ROW], ";EXTRA")
  )

  # Retorna as linhas do TXT
  return(tableLines)
}

####
## Fim
#
