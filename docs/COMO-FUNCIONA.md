# Como funciona o cofre

Este documento percorre o script `cofre` de cima para baixo. O objetivo é que, depois de o ler com o código ao lado, se consiga explicar cada parte.

## A ideia em três frases

1. Cada execução de `guardar` cria uma pasta nova com a data no nome.
2. O `rsync` enche essa pasta, mas para os ficheiros iguais aos da pasta anterior cria *hard links* em vez de cópias.
3. Tudo o resto (listar, repor, limpar, verificar) são operações simples sobre essas pastas.

## O que é um hard link

Num sistema de ficheiros como o ext4, o nome de um ficheiro e os dados do ficheiro são coisas separadas. Os dados vivem num *inode*; o nome é uma entrada numa pasta que aponta para esse inode. Um *hard link* é um segundo nome para o mesmo inode.

- `ls -i ficheiro` mostra o número do inode.
- `stat -c %h ficheiro` mostra quantos nomes apontam para ele.
- Os dados só são libertados quando o último nome é apagado.

É por isso que se pode apagar um instantâneo antigo sem estragar os mais recentes.

## Estrutura no disco

```
DESTINO/
├── cofre.log                      registo de cada operação
├── .cofre.lock                    ficheiro de lock
└── instantaneos/
    ├── 2026-12-03_030000/
    │   ├── manifesto.sha256       um SHA-256 por ficheiro
    │   └── dados/home/…           as pastas, com o caminho completo
    └── 2026-12-04_030000/
        └── …
```

As pastas são guardadas com o caminho completo (`rsync --relative`) para duas origens com o mesmo nome, por exemplo `/home/a/docs` e `/srv/docs`, não se misturarem.

## O topo do script

- `set -euo pipefail`: o script pára ao primeiro erro (`-e`), trata variáveis não definidas como erro (`-u`) e um *pipeline* falha se qualquer comando dele falhar (`pipefail`).
- `die` escreve uma mensagem em `stderr` e sai com um código. Todos os erros passam por aqui.
- `log` escreve no ecrã e acrescenta ao `cofre.log`.

## `load_config`

Lê o ficheiro linha a linha com `while IFS= read -r`. Não usa `source`, porque isso executaria o ficheiro como código: uma linha errada ou maliciosa corria com as permissões do utilizador. Aqui, cada linha é dividida no primeiro `=` com expansões de parâmetros (`${line%%=*}` é o que está antes, `${line#*=}` o que está depois) e um `case` aceita só as chaves conhecidas.

## `now`

Devolve a data atual no formato pedido. Se a variável de ambiente `COFRE_AGORA` estiver definida, usa essa data. Serve só para os testes poderem simular vários dias sem esperar.

## `take_lock`

Abre o ficheiro de lock no descritor 9 (`exec 9>ficheiro`) e pede um lock exclusivo com `flock -n 9`. Se outro `cofre` já o tiver, o `flock` falha logo e o script sai com o código 2. O lock é libertado sozinho quando o processo termina, mesmo que seja morto.

## `cmd_guardar`

1. Confirma que cada origem é um caminho absoluto e existe.
2. Calcula o nome do instantâneo e procura o anterior (`snapshots | tail -n 1`).
3. Corre o `rsync -a --relative --link-dest=<anterior>/dados` para uma pasta `<nome>.parcial`.
4. Escreve o manifesto com `find … | sort | sha256sum`.
5. Só no fim faz `mv` de `.parcial` para o nome final.

O passo 5 é o que garante que um instantâneo interrompido a meio (falta de luz, disco cheio) nunca é confundido com um bom: `snapshots` ignora tudo o que termina em `.parcial`.

## `cmd_listar`

Chama o `du -sh` uma única vez com todos os instantâneos. O `du` conta cada inode só na primeira vez que o vê, por isso o número ao lado de cada instantâneo é o espaço que ele acrescentou.

## `cmd_repor`

Separa a opção `--forcar` dos outros argumentos, resolve `ultimo`, recusa caminhos com `..` (para não sair da pasta do instantâneo) e recusa escrever num destino que já tenha conteúdo. A cópia é feita outra vez com `rsync -a`, que preserva datas e permissões.

## `plan_rotation` e `cmd_limpar`

`plan_rotation` não apaga nada: só escreve `manter NOME` ou `apagar NOME`. Percorre os instantâneos do mais recente para o mais antigo e guarda em três *arrays* associativos os dias, semanas (`date +%G-%V`, a semana ISO) e meses que já têm representante. Um instantâneo fica se for o primeiro de um dia, semana ou mês ainda não representado e ainda houver vagas.

Separar o plano da execução tem duas vantagens: `limpar --simular` usa exatamente a mesma lógica que `limpar`, e os testes podem verificar o plano.

O comando que apaga usa `"${DEST:?}/instantaneos/${name:?}"`. O `:?` faz o Bash abortar se a variável estiver vazia, para o caminho nunca ficar reduzido a `/instantaneos/`.

## `cmd_verificar`

`sha256sum -c manifesto` recalcula cada soma e compara. Se alguma falhar, o script sai com o código 3, que um `cron` ou outro script pode testar.

## `cmd_agendar`

Valida a hora com uma expressão regular e escreve a linha de `cron`. O `%q` do `printf` põe as aspas necessárias se o caminho tiver espaços. O `10#` força a base 10, porque `08` seria lido como um número octal inválido.

## Os testes

`tests/run.sh` define `setup` (cria a pasta temporária e uma configuração), `teardown` (apaga-a) e quatro ajudas: `check`, `check_fails`, `ok` e `fail`. No fim, um ciclo descobre todas as funções cujo nome começa por `test_` com `declare -F` e corre-as uma a uma.

## Perguntas que podem surgir numa entrevista

- **Porque não usar `tar` todos os dias?** Cada arquivo ocuparia o tamanho todo, e para ver um ficheiro seria preciso extrair.
- **E se o computador se desligar a meio?** Fica uma pasta `.parcial`, que é ignorada e apagada na execução seguinte.
- **Porque é que a configuração não é um script?** Para um ficheiro de configuração não poder executar comandos.
- **Isto substitui uma cópia noutro sítio?** Não. Protege contra apagar ou estragar ficheiros por engano; não protege contra a avaria do disco de destino.
