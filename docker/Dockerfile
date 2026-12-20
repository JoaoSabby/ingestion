#' @title Imagem de teste do servidor de processamento (R, DuckDB e Instant Client)
#'
#' @description
#' Constrói uma imagem semelhante ao servidor de processamento do gpc.ingestion: R 4.6.1,
#' pacote R `duckdb` 2.0.1 com as extensões `quack`, `oracle`, `oraduck`, `encodings`, `json`
#' e `yaml`, Oracle Instant
#' Client 19.32 (Basic e SDK), os pacotes R usados pelo pipeline, inclusive o `ROracle`
#' compilado com o SDK, e o executável `duckdb` 2.0.1 dos servidores Quack, com as extensões
#' carregadas por `quack_server/duckdb_server_startup.sql`.
#'
#' @details
#' Usada pelo `docker/compose.yaml`, no serviço `ludu`. A construção precisa de
#' internet; a execução, não. Os caminhos repetem os do servidor:
#'
#' | Caminho | Conteúdo |
#' | --- | --- |
#' | `/opt/oracle/instantclient_19_32` | Instant Client 19.32 (Basic e SDK) |
#' | `/opt/hpc/R/library-latest` | biblioteca R (vínculo para a `site-library`) |
#' | `/opt/hpc/devtools/duckdb/extensions` | extensões do DuckDB (clientes R) |
#' | `/opt/hpc/duckdb/latest` | executável `duckdb` e extensões dos servidores Quack |
#' | `/opt/hpc/quarto/latest` | Quarto dos painéis, da release do GitHub |
#' | `/opt/hpc/voila/latest` | executável `voila`, servidor do monitor do pipeline, compilado da tag para x86-64 básico; o agente vem do pacote `voilatargets` |
#' | `/opt/hpc/scripts/voila` | `voila.yaml` de teste |
#' | `/opt/hpc/scripts/duckdb` | `duckdb_config.sh` de teste e scripts de `quack_server/` (montados pelo compose) |
#' | `/soft/bdq/link/ufrgs` | projeto e funções corporativas (montados pelo compose) |
#' | `/soft/bdq/data`, `/soft/bdq/backup` | entrada, store e backup (volumes) |
#'
#' Atrás de proxy com certificado próprio, o certificado pode ser entregue como segredo
#' de construção `ca_extra` (`docker build --secret id=ca_extra,src=<arquivo>`), com a
#' cadeia completa de certificados; ele vale só durante a construção e não fica na imagem.
#'
#' @references
#' Rocker Project. rocker/r-ver. \url{https://rocker-project.org/images/versioned/r-ver.html}
#'
#' Oracle Instant Client. \url{https://www.oracle.com/database/technologies/instant-client.html}
#'
#' DuckDB R client. \url{https://duckdb.org/docs/stable/clients/r}
#'
#' @md
#'
#' @author
#' {{< include /authors/authors.qmd >}}

# Versao do Voila, usada no estagio de compilacao e na imagem final
ARG VOILA_VERSION=1.2.0

# Voila compilado da tag para x86-64 basico: o binario da release exige AMD64 v4 (AVX-512),
# ausente nos runners do GitHub e em maquinas mais antigas
FROM golang:1.26 AS voila
ARG VOILA_VERSION
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export GIT_SSL_CAINFO=/run/secrets/ca_extra; fi \
    && git clone --depth 1 --branch "v${VOILA_VERSION}" https://github.com/JoaoSabby/voila.git /src/voila \
    && cd /src/voila \
    && CGO_ENABLED=0 GOAMD64=v1 go build -mod=vendor -trimpath \
       -ldflags "-s -w -X main.version=${VOILA_VERSION}" \
       -o /out/voila ./cmd/voila

FROM rocker/r-ver:4.6.1

# Versoes fixadas do ambiente
ARG INSTANT_CLIENT_DIR=1932000
ARG INSTANT_CLIENT_VERSION=19.32.0.0.0dbru
ARG DUCKDB_R_VERSION=2.0.1
ARG VOILA_VERSION
ARG QUARTO_VERSION=1.11.9

# Variaveis de ambiente equivalentes as do servidor
ENV ORACLE_HOME_CLIENT=/opt/oracle/instantclient_19_32 \
    LD_LIBRARY_PATH=/opt/oracle/instantclient_19_32 \
    DUCKDB_HOME_DIRECTORY=/opt/hpc/devtools/duckdb \
    DUCKDB_EXTENSION_DIRECTORY=/opt/hpc/devtools/duckdb/extensions \
    R_DIR_GERAIS=/soft/bdq/link/ufrgs/gpc.gerais/Funcoes \
    R_DIR_TEMPLATE=/soft/bdq/link/ufrgs/gpc.ingestion/gpc.templates \
    TMPDIR=/tmp \
    TZ=America/Sao_Paulo \
    LANG=C.UTF-8

# Bibliotecas do sistema exigidas pelo Instant Client e pelos pacotes R
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && apt-get update \
    && apt-get install -y --no-install-recommends libaio1t64 libglpk40 libuv1t64 libhiredis1.1.0 socat unzip curl ca-certificates tzdata procps iproute2 \
    && rm -rf /var/lib/apt/lists/*

# Oracle Instant Client Basic 19.32, com o vinculo do libaio exigido no Ubuntu 24.04
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && mkdir -p /opt/oracle \
    && curl -fsSL -o /tmp/instantclient.zip \
       "https://download.oracle.com/otn_software/linux/instantclient/${INSTANT_CLIENT_DIR}/instantclient-basic-linux.x64-${INSTANT_CLIENT_VERSION}.zip" \
    && unzip -q /tmp/instantclient.zip -d /opt/oracle \
    && rm -rf /tmp/instantclient.zip /opt/oracle/META-INF \
    && ln -s /usr/lib/x86_64-linux-gnu/libaio.so.1t64 /opt/oracle/instantclient_19_32/libaio.so.1

# Pacotes R do pipeline, com o duckdb na versao do servidor
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && Rscript -e 'install.packages(c("remotes", "DBI", "cli", "rlang", "glue", "targets", "tarchetypes", "autometric", "logger", "zip", "digest", "crew", "snakecase", "tibble", "dplyr", "dbplyr", "tidyr", "lubridate", "pacman", "data.table", "collapse", "magrittr", "purrr", "stringr", "conflicted", "jsonlite", "htmltools", "bslib", "reactable", "echarts4r", "redux", "filelock"))' \
    && Rscript -e 'remotes::install_version("duckdb", version = Sys.getenv("DUCKDB_R_VERSION"), repos = "https://p3m.dev/cran/__linux__/noble/latest", upgrade = "never")' \
    && Rscript -e 'stopifnot(as.character(packageVersion("duckdb")) == Sys.getenv("DUCKDB_R_VERSION"))' \
    && Rscript -e 'invisible(lapply(c("targets", "tarchetypes", "igraph", "fs", "autometric", "duckdb", "bslib", "reactable", "echarts4r", "redux"), loadNamespace))' \
    && rm -rf /tmp/downloaded_packages /tmp/Rtmp*

# Extensoes do DuckDB instaladas na pasta usada pelo servidor
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && mkdir -p "${DUCKDB_EXTENSION_DIRECTORY}" \
    && Rscript -e 'con <- DBI::dbConnect(duckdb::duckdb(config = list(extension_directory = Sys.getenv("DUCKDB_EXTENSION_DIRECTORY")))); invisible(lapply(c("INSTALL quack", "INSTALL encodings", "INSTALL json", "INSTALL oracle FROM community", "INSTALL oraduck FROM community", "INSTALL yaml FROM community", "SET allow_extension_repositories = '"'"'allowed'"'"'", "CREATE EXTENSION REPOSITORY IF NOT EXISTS query_farm WITH PREFIX '"'"'https://duckdb-extensions.query.farm'"'"'", "INSTALL json_schema FROM query_farm"), function(sqlInstall) DBI::dbExecute(con, sqlInstall))); DBI::dbDisconnect(con, shutdown = TRUE)' \
    && rm -rf /tmp/Rtmp*

# Executavel duckdb dos servidores Quack (pacote duckdb-cli do PyPI), na pasta da versao com o link latest, como no servidor
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && mkdir -p "/opt/hpc/duckdb/v${DUCKDB_R_VERSION}/bin" \
    && v_url_wheel=$(curl -fsSL "https://pypi.org/pypi/duckdb-cli/${DUCKDB_R_VERSION}/json" | grep -o '"url": *"[^"]*manylinux[^"]*x86_64[^"]*\.whl"' | head -1 | sed 's/.*"\(https[^"]*\)"/\1/') \
    && curl -fsSL -o /tmp/duckdb_cli.whl "${v_url_wheel:?wheel do duckdb-cli nao encontrada}" \
    && unzip -q -j /tmp/duckdb_cli.whl duckdb_cli/duckdb -d "/opt/hpc/duckdb/v${DUCKDB_R_VERSION}/bin" \
    && chmod 755 "/opt/hpc/duckdb/v${DUCKDB_R_VERSION}/bin/duckdb" \
    && rm -f /tmp/duckdb_cli.whl \
    && ln -sfn "/opt/hpc/duckdb/v${DUCKDB_R_VERSION}" /opt/hpc/duckdb/latest \
    && /opt/hpc/duckdb/latest/bin/duckdb -version

# Extensoes carregadas pelos servidores Quack, na pasta de extension_directories do duckdb_server_startup.sql
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && for v_name_extension in icu encodings httpfs quack json core_functions; do \
         /opt/hpc/duckdb/latest/bin/duckdb -c "SET extension_directory = '/opt/hpc/duckdb/latest/extensions'; INSTALL ${v_name_extension};" || exit 1; \
       done \
    && for v_name_extension in oracle oraduck yaml; do \
         /opt/hpc/duckdb/latest/bin/duckdb -c "SET extension_directory = '/opt/hpc/duckdb/latest/extensions'; INSTALL ${v_name_extension} FROM community;" || exit 1; \
       done

# Pacotes R do pipeline acrescentados depois (bit64 e arrow, este lido pelo formato parquet do
# targets), sem trocar o duckdb
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && Rscript -e 'options(repos = c(CRAN = "https://p3m.dev/cran/__linux__/noble/latest")); install.packages(c("bit64", "arrow"), dependencies = NA)' \
    && Rscript -e 'invisible(lapply(c("bit64", "arrow"), loadNamespace)); stopifnot(as.character(packageVersion("duckdb")) == Sys.getenv("DUCKDB_R_VERSION"))' \
    && rm -rf /tmp/downloaded_packages /tmp/Rtmp*

# ROracle compilado com o SDK do Instant Client 19.32, como no servidor
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && curl -fsSL -o /tmp/instantclient_sdk.zip \
       "https://download.oracle.com/otn_software/linux/instantclient/${INSTANT_CLIENT_DIR}/instantclient-sdk-linux.x64-${INSTANT_CLIENT_VERSION}.zip" \
    && unzip -q -o /tmp/instantclient_sdk.zip -d /opt/oracle \
    && rm -f /tmp/instantclient_sdk.zip \
    && OCI_LIB=/opt/oracle/instantclient_19_32 OCI_INC=/opt/oracle/instantclient_19_32/sdk/include \
       Rscript -e 'install.packages("ROracle", repos = "https://cloud.r-project.org", type = "source"); loadNamespace("ROracle")' \
    && rm -rf /tmp/downloaded_packages /tmp/Rtmp*

# Voila, monitor do pipeline, compilado no estagio voila, na pasta da versao com o link latest
COPY --from=voila /out/voila /opt/hpc/voila/v${VOILA_VERSION}/bin/voila
RUN ln -sfn "/opt/hpc/voila/v${VOILA_VERSION}" /opt/hpc/voila/latest \
    && /opt/hpc/voila/latest/bin/voila version

# Go do estagio voila, usado so para compilar o Voila do pacote voilatargets na instalacao
COPY --from=voila /usr/local/go /usr/local/go

# Pacote voilatargets, que liga cada pipeline ao Voila (agente e plano), fixado no commit e
# baixado pelo arquivo do GitHub, sem a API, que limita requisicoes sem token
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && PATH="/usr/local/go/bin:$PATH" Rscript -e 'remotes::install_url("https://github.com/JoaoSabby/voilatargets/archive/95f0b6800b3e2b91db431447b5783d8f061f2e1e.tar.gz", upgrade = "never"); loadNamespace("voilatargets")' \
    && rm -rf /tmp/downloaded_packages /tmp/Rtmp*

# Quarto dos paineis, da release do GitHub conferida pelo SHA-256, na pasta da versao com o link latest
RUN --mount=type=secret,id=ca_extra,required=false \
    if [ -s /run/secrets/ca_extra ]; then export CURL_CA_BUNDLE=/run/secrets/ca_extra SSL_CERT_FILE=/run/secrets/ca_extra; fi \
    && v_name_tar="quarto-${QUARTO_VERSION}-linux-amd64.tar.gz" \
    && v_url_release="https://github.com/quarto-dev/quarto-cli/releases/download/v${QUARTO_VERSION}" \
    && mkdir -p "/opt/hpc/quarto/${QUARTO_VERSION}" \
    && cd /tmp \
    && curl -fsSLO "${v_url_release}/${v_name_tar}" \
    && curl -fsSL -o quarto_checksums.txt "${v_url_release}/quarto-${QUARTO_VERSION}-checksums.txt" \
    && grep " ${v_name_tar}\$" quarto_checksums.txt | sha256sum -c - \
    && tar -xzf "${v_name_tar}" -C "/opt/hpc/quarto/${QUARTO_VERSION}" --strip-components=1 \
    && rm -f "${v_name_tar}" quarto_checksums.txt \
    && ln -sfn "/opt/hpc/quarto/${QUARTO_VERSION}" /opt/hpc/quarto/latest \
    && ln -sfn /opt/hpc/quarto/latest/bin/quarto /usr/local/bin/quarto \
    && quarto --version

# Biblioteca R no caminho do servidor, usada pelo _targets.R
RUN mkdir -p /opt/hpc/R \
    && ln -sfn /usr/local/lib/R/site-library /opt/hpc/R/library-latest

# Pastas do servidor usadas pelo pipeline e pelos servidores Quack
RUN mkdir -p /soft/bdq/link/ufrgs /soft/bdq/data/Entrada/extratoresantigos \
      /soft/bdq/data/ufrgs/gpc.ingestion /soft/bdq/data/ufrgs/gpc.duckdb /soft/bdq/backup/csv \
      /opt/hpc/scripts/duckdb /opt/hpc/scripts/voila /opt/hpc/oracle

# Inicializacao dos servidores Quack, que mantem o conteiner ativo
COPY quack/iniciar_ludu.sh /opt/gi/
COPY quack/duckdb_config.sh /opt/hpc/scripts/duckdb/
COPY voila/voila.yaml /opt/hpc/scripts/voila/

WORKDIR /soft/bdq/link/ufrgs/gpc.ingestion
ENTRYPOINT ["bash", "/opt/gi/iniciar_ludu.sh"]
