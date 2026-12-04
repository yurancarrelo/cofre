#!/usr/bin/env bash
# Test runner in plain Bash. Everything happens inside a temporary folder.
set -uo pipefail

COFRE="$(cd "$(dirname "$0")/.." && pwd)/cofre"
PASSED=0
FAILED=0
WORK=""

setup() {
    WORK="$(mktemp -d)"
    mkdir -p "$WORK/origem/sub pasta" "$WORK/destino"
    echo "olá" >"$WORK/origem/a.txt"
    echo "relatório" >"$WORK/origem/sub pasta/relatório final.txt"
    cat >"$WORK/cofre.conf" <<CONF
# test config
DESTINO=$WORK/destino
ORIGEM=$WORK/origem
MANTER_DIARIOS=2
MANTER_SEMANAIS=2
MANTER_MENSAIS=2
CONF
}

teardown() { rm -rf -- "$WORK"; }

cofre() { "$COFRE" -c "$WORK/cofre.conf" "$@"; }
snap() { echo "$WORK/destino/instantaneos/$1/dados$WORK/origem"; }

ok() { PASSED=$((PASSED + 1)); echo "  ok    $1"; }
fail() { FAILED=$((FAILED + 1)); echo "  FALHA $1"; }
check() { # check "description" command...
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else fail "$name"; fi
}
check_fails() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then fail "$name"; else ok "$name"; fi
}
same_inode() { [[ "$(stat -c %i "$1")" == "$(stat -c %i "$2")" ]]; }

test_guardar_creates_snapshot() {
    COFRE_AGORA="2026-01-01 10:00:00" cofre guardar >/dev/null
    check "guardar cria o instantâneo" test -f "$(snap 2026-01-01_100000)/a.txt"
    check "guarda nomes com espaços e acentos" test -f "$(snap 2026-01-01_100000)/sub pasta/relatório final.txt"
    check "escreve o manifesto" grep -q "a.txt" "$WORK/destino/instantaneos/2026-01-01_100000/manifesto.sha256"
    check "não deixa pastas parciais" bash -c "! ls '$WORK/destino/instantaneos' | grep -q parcial"
}

test_unchanged_files_are_hard_links() {
    COFRE_AGORA="2026-01-01 10:00:00" cofre guardar >/dev/null
    echo "novo" >"$WORK/origem/b.txt"
    echo "alterado" >"$WORK/origem/sub pasta/relatório final.txt"
    COFRE_AGORA="2026-01-02 10:00:00" cofre guardar >/dev/null
    check "ficheiro igual partilha o inode" same_inode "$(snap 2026-01-01_100000)/a.txt" "$(snap 2026-01-02_100000)/a.txt"
    check_fails "ficheiro alterado não partilha o inode" same_inode \
        "$(snap 2026-01-01_100000)/sub pasta/relatório final.txt" "$(snap 2026-01-02_100000)/sub pasta/relatório final.txt"
    check "o instantâneo antigo mantém o conteúdo antigo" grep -q "relatório" "$(snap 2026-01-01_100000)/sub pasta/relatório final.txt"
    check "ficheiro novo só existe no novo" bash -c "test -f '$(snap 2026-01-02_100000)/b.txt' && ! test -e '$(snap 2026-01-01_100000)/b.txt'"
}

test_listar() {
    check "listar sem instantâneos avisa" bash -c "'$COFRE' -c '$WORK/cofre.conf' listar | grep -q 'Ainda não há'"
    COFRE_AGORA="2026-01-01 10:00:00" cofre guardar >/dev/null
    check "listar mostra o instantâneo" bash -c "'$COFRE' -c '$WORK/cofre.conf' listar | grep -q '2026-01-01_100000'"
}

test_repor() {
    COFRE_AGORA="2026-01-01 10:00:00" cofre guardar >/dev/null
    cofre repor ultimo "$WORK/reposto" >/dev/null
    check "repor traz o instantâneo completo" test -f "$WORK/reposto$WORK/origem/sub pasta/relatório final.txt"
    cofre repor 2026-01-01_100000 "$WORK/um" "$WORK/origem/a.txt" >/dev/null
    check "repor traz só um ficheiro" bash -c "test \"\$(ls '$WORK/um')\" = a.txt"
    check_fails "repor recusa destino não vazio" cofre repor ultimo "$WORK/um"
    check "repor --forcar escreve por cima" cofre repor ultimo "$WORK/um" --forcar
    check_fails "repor recusa instantâneo inexistente" cofre repor 1999-01-01_000000 "$WORK/x"
    check_fails "repor recusa caminhos com .." cofre repor ultimo "$WORK/y" "../../etc"
}

test_limpar_rotation() {
    local day
    for day in 2025-11-10 2025-12-01 2025-12-20 2026-01-05 2026-01-06 2026-01-07; do
        COFRE_AGORA="$day 10:00:00" cofre guardar >/dev/null
    done
    local plan
    plan="$(cofre limpar --simular)"
    check "simular não apaga nada" test -d "$WORK/destino/instantaneos/2025-11-10_100000"
    check "simular anuncia o mais antigo" grep -q "apagaria 2025-11-10_100000" <<<"$plan"
    cofre limpar >/dev/null
    # daily: 01-07, 01-06 · weekly: 01-07 (W02), 12-20 (W51) · monthly: 01-07, 12-20
    check "mantém os 2 diários mais recentes" test -d "$WORK/destino/instantaneos/2026-01-06_100000"
    check "mantém o mais recente de outra semana e mês" test -d "$WORK/destino/instantaneos/2025-12-20_100000"
    check_fails "apaga o que já não cabe na rotação" test -d "$WORK/destino/instantaneos/2025-11-10_100000"
    check_fails "apaga o segundo de um mês já representado" test -d "$WORK/destino/instantaneos/2025-12-01_100000"
    check "o que sobra continua legível" test -f "$(snap 2025-12-20_100000)/a.txt"
    check "limpar duas vezes não apaga mais" bash -c "'$COFRE' -c '$WORK/cofre.conf' limpar | grep -q 'Nada para apagar'"
}

test_verificar() {
    COFRE_AGORA="2026-01-01 10:00:00" cofre guardar >/dev/null
    check "verificar aceita instantâneo íntegro" cofre verificar
    # Replace the file (new inode) so only the snapshot copy changes.
    rm "$(snap 2026-01-01_100000)/a.txt"
    echo "corrompido" >"$(snap 2026-01-01_100000)/a.txt"
    cofre verificar >/dev/null 2>&1
    check "verificar deteta ficheiro alterado (código 3)" test $? -eq 3
}

test_lock() {
    mkdir -p "$WORK/destino/instantaneos"
    (
        exec 9>"$WORK/destino/.cofre.lock"
        flock -n 9
        cofre guardar >/dev/null 2>&1
        exit $?
    )
    check "recusa correr em simultâneo (código 2)" test $? -eq 2
}

test_config_errors() {
    check_fails "recusa configuração inexistente" "$COFRE" -c "$WORK/nao-existe.conf" listar
    echo "COMANDO=rm -rf /" >>"$WORK/cofre.conf"
    check_fails "recusa chaves desconhecidas" cofre listar
    printf 'DESTINO=%s\nORIGEM=%s\n' "$WORK/destino" "$WORK/nao-existe" >"$WORK/cofre.conf"
    check_fails "recusa origem inexistente" cofre guardar
    printf 'DESTINO=%s\nORIGEM=relativa\n' "$WORK/destino" >"$WORK/cofre.conf"
    check_fails "recusa origem relativa" cofre guardar
}

test_agendar() {
    local out
    out="$("$COFRE" -c "$WORK/cofre.conf" agendar 04:30)"
    check "agendar mostra a linha de cron" grep -q "^30 4 \* \* \* " <<<"$out"
    check_fails "agendar recusa hora inválida" "$COFRE" agendar 25:00
}

test_help() {
    check "ajuda funciona sem configuração" "$COFRE" ajuda
    check_fails "comando desconhecido falha" cofre inventado
}

for t in $(declare -F | awk '{print $3}' | grep '^test_'); do
    echo "$t"
    setup
    "$t"
    teardown
done

echo
echo "$PASSED passaram, $FAILED falharam"
((FAILED == 0))
