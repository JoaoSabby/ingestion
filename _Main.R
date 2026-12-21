####
## Ingestao mensal
#
# Pacotes e funcoes do projeto
setwd("/soft/bdq/link/ufrgs/gpc.ingestion")
source("/soft/bdq/link/ufrgs/gpc.ingestion/_Setup.R")

# Erros e avisos de qualquer funcao passam a guardar a pilha de chamadas; so no nivel
# superior, pois o R recusa o registro com tratadores ativos, como no _targets.R
global_entrace(enable = TRUE)

#### Ingestao do mes #####

# Limpesa do lock durante a fase de testes (NAO DEVE PERMANECER)
unlink("/soft/bdq/data/ufrgs/gpc.ingestion/Dados/pipeline.lock", force = TRUE, recursive = TRUE)
dir.exists("/soft/bdq/data/ufrgs/gpc.ingestion/Dados/pipeline.lock")


# Carga do mes corrente: todas as tabelas qualificadas com ZIP na entrada
IngestCurrent()


# Carga a partir do backup: implementacao futura
# IngestBackup()

# Carga a partir do backup: implementacao futura
# IngestCkeck()

####
## Fim
#

