<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/capa-cofre-dark.svg">
  <img src="docs/capa-cofre-light.svg" width="100%" alt="cofre: cópias de segurança incrementais em Bash">
</picture>

# cofre

[![CI](https://github.com/yurancarrelo/cofre/actions/workflows/ci.yml/badge.svg)](https://github.com/yurancarrelo/cofre/actions/workflows/ci.yml)

Um script em Bash que guarda instantâneos datados das tuas pastas. Cada instantâneo parece uma cópia completa, mas os ficheiros que não mudaram ocupam espaço uma única vez.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/sessao-dark.svg">
  <img src="docs/sessao-light.svg" width="100%" alt="Sessão de terminal: dois instantâneos, o segundo ocupa 8 KB em vez de 308 KB, verificação de integridade e reposição da versão de ontem de um ficheiro">
</picture>

A imagem acima reproduz a saída real dos comandos, corridos numa pasta temporária (o caminho dessa pasta foi abreviado para `~`).

## Como funciona

O `cofre` usa o `rsync` com a opção `--link-dest`. Ao criar um instantâneo novo, cada ficheiro é comparado com o do instantâneo anterior:

- se não mudou, o novo instantâneo recebe um *hard link*, isto é, um segundo nome para os mesmos dados em disco;
- se mudou ou é novo, é copiado.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/hardlinks-dark.svg">
  <img src="docs/hardlinks-light.svg" width="100%" alt="Esquema: os dois instantâneos apontam para os mesmos dados de fotos.tar e notas.md; só a nova versão de relatorio.md ocupa espaço adicional">
</picture>

Por isso qualquer instantâneo pode ser aberto, copiado ou apagado sozinho, sem depender dos outros: os dados só desaparecem do disco quando o último instantâneo que os refere é apagado.

A explicação do código, função a função, está em [docs/COMO-FUNCIONA.md](docs/COMO-FUNCIONA.md).

## Instalar

Precisa de Bash 4 ou superior, `rsync`, `flock` e `sha256sum`. Em Debian e Ubuntu só o `rsync` pode faltar; instala-se com o gestor de pacotes.

```bash
git clone https://github.com/yurancarrelo/cofre.git
cd cofre
mkdir -p ~/.config/cofre
cp cofre.conf.exemplo ~/.config/cofre/cofre.conf   # e editar
./cofre ajuda
```

## Configurar

O ficheiro de configuração é uma lista de `CHAVE=valor`. É lido linha a linha e nunca é executado.

```ini
DESTINO=/mnt/disco-externo/cofre
ORIGEM=/home/utilizador/Documentos
ORIGEM=/home/utilizador/Projetos
MANTER_DIARIOS=7
MANTER_SEMANAIS=4
MANTER_MENSAIS=6
```

Por omissão é lido `~/.config/cofre/cofre.conf`. Para usar outro: `cofre -c caminho/para/ficheiro.conf <comando>`.

## Comandos

| Comando | O que faz |
|---|---|
| `cofre guardar` | Cria um instantâneo novo, com o nome `AAAA-MM-DD_HHMMSS`. |
| `cofre listar` | Mostra os instantâneos, o número de ficheiros e o espaço que cada um acrescentou. |
| `cofre repor <instantâneo> <destino> [caminho]` | Repõe um instantâneo inteiro, ou só um ficheiro ou pasta. Recusa escrever num destino com conteúdo, a não ser com `--forcar`. |
| `cofre limpar` | Apaga os instantâneos que já não cabem na rotação. Com `--simular` só mostra o que apagaria. |
| `cofre verificar [instantâneo]` | Recalcula o SHA-256 de cada ficheiro e compara com o manifesto guardado. |
| `cofre agendar [HH:MM]` | Mostra a linha de `cron` para correr todos os dias. Não altera o crontab. |

Em `<instantâneo>` pode usar-se `ultimo`.

### Rotação

`limpar` percorre os instantâneos do mais recente para o mais antigo e mantém o mais recente de cada um dos últimos `MANTER_DIARIOS` dias, das últimas `MANTER_SEMANAIS` semanas e dos últimos `MANTER_MENSAIS` meses. O mais recente de todos fica sempre.

### Códigos de saída

| Código | Significado |
|---|---|
| 0 | Correu bem. |
| 1 | Erro de utilização ou de configuração. |
| 2 | Já há outro `cofre` a correr sobre o mesmo destino. |
| 3 | `verificar` encontrou ficheiros alterados ou em falta. |

## Testes

```bash
bash tests/run.sh
```

São 35 verificações em Bash puro, sem dependências. Cada teste cria uma pasta temporária com `mktemp -d`, trabalha só lá dentro e apaga-a no fim. Confirmam, entre outras coisas, que os ficheiros iguais partilham mesmo o *inode*, que a rotação apaga exatamente o que deve (com datas simuladas) e que um ficheiro corrompido é detetado.

No GitHub Actions corre também o `shellcheck`.

## Limitações

- Não cifra nem comprime: quem tiver acesso ao disco de destino lê os ficheiros.
- O destino tem de estar num sistema de ficheiros com *hard links* (ext4, btrfs, XFS, APFS). Em FAT ou exFAT não funciona.
- Um ficheiro partilhado por vários instantâneos existe uma só vez em disco. Se esses dados se estragarem, estragam-se em todos; `verificar` deteta-o, mas não repara. Para isso é preciso uma segunda cópia noutro sítio.
- Um ficheiro grande que mude um pouco é copiado por inteiro.
- Testado em Linux (Debian 13 e `ubuntu-latest` no CI). Em macOS, o `date` e o `stat` têm opções diferentes e o script não funciona sem as versões GNU.

## Licença

[MIT](LICENSE).
