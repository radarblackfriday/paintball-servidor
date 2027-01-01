#!/bin/bash
# Instala o servidor do Paintball Arena numa VPS Ubuntu (22.04 ou mais novo; testado para 26.04 na Hostinger).
# Uso (na VPS, como root):   bash instalar_servidor.sh
# Precisa do arquivo paintball_servidor.zip na mesma pasta.
set -e
GODOT_VER="4.7.2"
DIR="/opt/paintball"
GODOT_DIR="/opt/godot"
DATA="/var/lib/paintball"      # CONTAS dos jogadores: fica fora da pasta do jogo (não some ao atualizar)
case "$(uname -m)" in
  x86_64)  GODOT_ARCH="x86_64" ;;
  aarch64) GODOT_ARCH="arm64" ;;    # Oracle Ampere (ARM)
  *) echo "Processador não suportado: $(uname -m)"; exit 1 ;;
esac
GODOT_BIN="$GODOT_DIR/Godot_v${GODOT_VER}-stable_linux.${GODOT_ARCH}"
MAPA="splatwar"               # desde 2026-12-12 o online tem só a SPLATWAR ARENA (os mapas antigos saíram do jogo)
MAPA_DOM="splatwar"
TIME_DOM="${TIME_DOM:-5}"     # jogadores por time na Dominação (5 = 5x5)
LIDER="${LIDER:-}"            # CONTA LÍDER: apelido de uma conta JÁ CRIADA (ex.: LIDER=MeuApelido bash instalar_servidor.sh).
                              # Fica só na VPS ($DATA/lider.json). Sem LIDER, a conta líder que já existia continua.

cd "$(dirname "$0")"
if [ ! -f paintball_servidor.zip ]; then
  echo "ERRO: coloque o paintball_servidor.zip na mesma pasta deste script."; exit 1
fi

echo "== 1/5 Instalando ferramentas"
apt-get update -y >/dev/null
apt-get install -y unzip wget curl ca-certificates python3 >/dev/null

echo "== 2/5 Baixando a Godot ${GODOT_VER} (sem tela)"
mkdir -p "$GODOT_DIR"
if [ ! -x "$GODOT_BIN" ]; then
  wget -q "https://github.com/godotengine/godot/releases/download/${GODOT_VER}-stable/Godot_v${GODOT_VER}-stable_linux.${GODOT_ARCH}.zip" -O /tmp/godot.zip
  unzip -o -q /tmp/godot.zip -d "$GODOT_DIR"
  chmod +x "$GODOT_BIN"
fi

echo "== 3/5 Copiando o jogo"
id paintball >/dev/null 2>&1 || useradd --system --home-dir "$DIR" --shell /usr/sbin/nologin paintball
rm -rf "$DIR.novo" && mkdir -p "$DIR.novo"
unzip -o -q paintball_servidor.zip -d "$DIR.novo"
rm -rf "$DIR" && mv "$DIR.novo" "$DIR"
chown -R paintball:paintball "$DIR"
mkdir -p "$DATA"
chown paintball:paintball "$DATA"
chmod 700 "$DATA"
[ -f "$DATA/contas.json" ] && cp "$DATA/contas.json" "$DATA/contas.backup.json"   # cópia antes de atualizar
if [ -n "$LIDER" ]; then
  # só aceita uma conta que existe (o apelido é conferido no contas.json, sem diferenciar maiúsculas)
  if [ -f "$DATA/contas.json" ] && grep -qiF "\"name\": \"$LIDER\"" "$DATA/contas.json"; then
    NOME=$(grep -oiF "\"name\": \"$LIDER\"" "$DATA/contas.json" | head -n1 | sed 's/.*: "\(.*\)"/\1/')
    printf '{"lider": "%s"}\n' "$NOME" > "$DATA/lider.json"
    chown paintball:paintball "$DATA/lider.json"
    chmod 600 "$DATA/lider.json"
    echo "Conta líder definida: $NOME"
  else
    echo "ATENÇÃO: não existe conta com o apelido '$LIDER'. A conta líder NÃO foi definida."
    echo "Contas parecidas:"; grep -oi "\"name\": \"[^\"]*${LIDER:0:4}[^\"]*\"" "$DATA/contas.json" 2>/dev/null | head -n 10 || true
  fi
fi

# RECARGA DE DIAMANTES por PIX (Mercado Pago): MP=1 bash instalar_servidor.sh pede o Access Token
# (o texto não aparece na tela enquanto você cola). Fica só na VPS ($DATA/mercadopago.json).
[ -f "$DATA/pagamentos.json" ] && cp "$DATA/pagamentos.json" "$DATA/pagamentos.backup.json"
if [ "${MP:-}" = "1" ]; then
  read -rsp "Cole o Access Token de PRODUÇÃO do Mercado Pago (começa com APP_USR-) e aperte Enter: " MPTOKEN < /dev/tty
  echo
  MPTOKEN=$(printf '%s' "$MPTOKEN" | tr -d '[:space:]"\\')
  if [ "${MPTOKEN#APP_USR-}" != "$MPTOKEN" ] && [ ${#MPTOKEN} -gt 30 ]; then
    printf '{"access_token": "%s"}\n' "$MPTOKEN" > "$DATA/mercadopago.json"
    chown paintball:paintball "$DATA/mercadopago.json"
    chmod 600 "$DATA/mercadopago.json"
    echo "Recarga PIX: chave do Mercado Pago guardada."
    # pergunta ao Mercado Pago se a chave vale (ela vai pela entrada, não aparece na lista de processos)
    MPME=$(printf 'header = "Authorization: Bearer %s"\n' "$MPTOKEN" | curl -s -m 20 -K - https://api.mercadopago.com/users/me || true)
    case "$MPME" in
      *test_user*) echo "ATENÇÃO: essa chave é de TESTE. Os PIX NÃO vão receber dinheiro de verdade. Use a de PRODUÇÃO." ;;
      *'"id"'*) echo "Recarga PIX: o Mercado Pago ACEITOU a chave." ;;
      *) echo "ATENÇÃO: o Mercado Pago NÃO reconheceu a chave. Confira se copiou inteira e rode de novo." ;;
    esac
    unset MPME
  else
    echo "ATENÇÃO: isso não parece um Access Token de produção (APP_USR-...). A recarga NÃO foi ligada."
  fi
  unset MPTOKEN
fi
# LOGIN COM GMAIL E FACEBOOK: LOGIN=1 bash instalar_servidor.sh pede as chaves (as secretas não aparecem na tela).
# Ficam só na VPS ($DATA/login_social.json). Enter em branco = não mexe naquela parte.
if [ "${LOGIN:-}" = "1" ]; then
  read -rp  "GOOGLE - ID do cliente (termina com .apps.googleusercontent.com), ou Enter para pular: " G_ID < /dev/tty
  G_SEC=""; [ -n "$G_ID" ] && { read -rsp "GOOGLE - chave secreta do cliente: " G_SEC < /dev/tty; echo; }
  read -rp  "FACEBOOK - ID do aplicativo (só números), ou Enter para pular: " F_ID < /dev/tty
  F_TOK=""; [ -n "$F_ID" ] && { read -rsp "FACEBOOK - token do cliente (Configurações > Avançado): " F_TOK < /dev/tty; echo; }
  G_ID="$G_ID" G_SEC="$G_SEC" F_ID="$F_ID" F_TOK="$F_TOK" ARQ="$DATA/login_social.json" python3 - <<'PY'
import json, os
arq = os.environ["ARQ"]
try:
    d = json.load(open(arq))
except Exception:
    d = {}
g, gs, f, ft = (os.environ[k].strip() for k in ("G_ID", "G_SEC", "F_ID", "F_TOK"))
if g:
    if g.endswith(".apps.googleusercontent.com") and gs:
        d["google"] = {"client_id": g, "client_secret": gs}
        print("Login com Gmail: guardado.")
    else:
        print("ATENÇÃO: o ID do Google precisa terminar com .apps.googleusercontent.com e ter a chave secreta. NÃO foi ligado.")
if f:
    if f.isdigit() and ft:
        d["facebook"] = {"app_id": f, "client_token": ft}
        print("Login com Facebook: guardado.")
    else:
        print("ATENÇÃO: o ID do Facebook tem só números e precisa do token do cliente. NÃO foi ligado.")
fd = os.open(arq, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as h:
    json.dump(d, h)
PY
  chown paintball:paintball "$DATA/login_social.json"
  chmod 600 "$DATA/login_social.json"
  unset G_SEC F_TOK
fi
# JOGO ABERTO (27): não existe mais chave de acesso. O acesso.json continua só para lembrar o celular de quem for bloqueado.
sed -i 's/\r$//' "$DIR/servidor/acesso.sh" 2>/dev/null || true
if [ ! -f "$DATA/acesso.json" ]; then
  echo '{"chaves": {}}' > "$DATA/acesso.json"
  chown paintball:paintball "$DATA/acesso.json" 2>/dev/null || true
  chmod 600 "$DATA/acesso.json"
fi

# COMANDO "diamantes" (enviar diamantes para uma conta): diamantes APELIDO 100
printf '#!/bin/bash\nexec python3 %s/servidor/diamantes.py "$@"\n' "$DIR" > /usr/local/bin/diamantes
chmod 755 /usr/local/bin/diamantes
# COMANDO "expulsar" (fecha a conta, o aparelho e a internet de alguem): expulsar APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/expulsar.py "$@"\n' "$DIR" > /usr/local/bin/expulsar
chmod 755 /usr/local/bin/expulsar
# COMANDO "excluir" (apaga uma conta, com 30 dias para desfazer): excluir APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/excluir.py "$@"\n' "$DIR" > /usr/local/bin/excluir
chmod 755 /usr/local/bin/excluir
# COMANDO "criar" (cria uma conta com apelido e senha): criar APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/criar.py "$@"\n' "$DIR" > /usr/local/bin/criar
chmod 755 /usr/local/bin/criar
# COMANDO "skin" (libera uma skin para uma conta, sem cobrar): skin APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/skin.py "$@"\n' "$DIR" > /usr/local/bin/skin
chmod 755 /usr/local/bin/skin
# COMANDO "passe" (libera o passe inteiro para uma conta, sem cobrar): passe APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/passe.py "$@"\n' "$DIR" > /usr/local/bin/passe
chmod 755 /usr/local/bin/passe
# COMANDO "visao" (libera a aba VISAO para uma conta): visao APELIDO
printf '#!/bin/bash\nexec python3 %s/servidor/visao.py "$@"\n' "$DIR" > /usr/local/bin/visao
chmod 755 /usr/local/bin/visao

echo "== 4/5 Preparando os arquivos do jogo (pode levar 1-2 minutos)"
sudo -u paintball HOME="$DIR" "$GODOT_BIN" --headless --path "$DIR" --import >/dev/null 2>&1 || true

echo "== 5/5 Ligando o servidor (liga sozinho quando a VPS reinicia)"
cat > /etc/systemd/system/paintball.service <<SVC
[Unit]
Description=Paintball Arena - servidor da partida
After=network-online.target
Wants=network-online.target

[Service]
User=paintball
WorkingDirectory=$DIR
Environment=HOME=$DIR
ExecStart=$GODOT_BIN --headless --path $DIR res://scenes/server.tscn -- --port 7777 --mm-port 7778 --mm-alt 443 --map $MAPA --dom-port 7779 --dom-map $MAPA_DOM --team-size $TIME_DOM --elim-port 7781 --bomb-port 7780 --modes ctf,dom,elim --contas $DATA/contas.json
# a entrada reserva usa a porta 443 (abaixo de 1024): so esta permissao, sem virar root
AmbientCapabilities=CAP_NET_BIND_SERVICE
# muitos celulares conectados ao mesmo tempo (o padrao do Linux e 1024 arquivos/conexoes)
LimitNOFILE=65536
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
SVC
systemctl daemon-reload
systemctl enable paintball >/dev/null 2>&1
systemctl restart paintball

# firewall da própria VPS (se estiver ligado)
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow 7777/udp >/dev/null
  ufw allow 7778/tcp >/dev/null
  ufw allow 443/tcp >/dev/null           # entrada reserva do login/lobby
  ufw allow 7779/udp >/dev/null
  ufw allow 7781/udp >/dev/null
  ufw allow 7780/udp >/dev/null
  ufw allow 7782:7841/udp >/dev/null      # partidas abertas na hora: salas com código, Operação Bandeira e salas extras
fi
# algumas VPS (ex.: Oracle) vêm com regras de iptables bloqueando tudo: libera as portas do jogo
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p udp --dport 7777 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 7777 -j ACCEPT
  iptables -C INPUT -p tcp --dport 7778 -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport 7778 -j ACCEPT
  iptables -C INPUT -p tcp --dport 443 -j ACCEPT 2>/dev/null || iptables -I INPUT -p tcp --dport 443 -j ACCEPT
  iptables -C INPUT -p udp --dport 7779 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 7779 -j ACCEPT
  iptables -C INPUT -p udp --dport 7781 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 7781 -j ACCEPT
  iptables -C INPUT -p udp --dport 7780 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 7780 -j ACCEPT
  iptables -C INPUT -p udp --dport 7782:7841 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 7782:7841 -j ACCEPT
  command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
fi

sleep 8
IP=$(curl -s -4 https://api.ipify.org || hostname -I | awk '{print $1}')
echo ""
if systemctl is-active --quiet paintball; then
  echo "PRONTO! Servidor ligado."
  echo "No jogo: Configurações > Online > endereço:  ws://$IP:7778"
  journalctl -u paintball -n 80 --no-pager | grep -i "entrada reserva" | tail -1 || true
  echo "Ver o que está acontecendo:   journalctl -u paintball -f"
else
  echo "O servidor não ligou. Veja o erro com:  journalctl -u paintball -n 50"
fi
echo "Sala personalizada: todos os mapas (Splatwar, Forest War, Campo Aberto, Natal e Operação Bandeira)."
echo "Salas: CAPTURA DA BANDEIRA ($MAPA) na UDP 7777, DOMINAÇÃO ($MAPA_DOM, ${TIME_DOM}x${TIME_DOM}) na UDP 7779"
echo "       e ELIMINAÇÃO EM EQUIPE (5x5, Splatwar Arena) na UDP 7781; CAMPEONATO (4x4, ranqueada, botão da base) na UDP 7780."
echo "       OPERAÇÃO BANDEIRA 4x4 (ranqueada): abre nas UDP 7782 a 7841."
echo "       Salas com código (Partida Personalizada) e salas EXTRAS quando a partida rápida enche: até 60 partidas ao mesmo tempo, UDP 7782 a 7841."
echo "Contas dos jogadores: $DATA/contas.json (as senhas não ficam salvas, só o resumo)."
echo ""
echo "JOGO ABERTO: qualquer pessoa cria conta e entra, sem chave de acesso."
echo "  esqueceu a senha: bash $DIR/servidor/acesso.sh senha APELIDO"
echo "EXPULSAR ALGUEM:    expulsar APELIDO          (outros: expulsar perdoar APELIDO | expulsar lista)"
echo "CRIAR UMA CONTA:    criar APELIDO"
echo "EXCLUIR UMA CONTA:  excluir APELIDO           (outros: excluir desfazer APELIDO | excluir lista)"
echo "LIBERAR VISAO:      visao APELIDO             (outros: visao tirar APELIDO | visao lista)"
echo "LIBERAR SKIN:       skin APELIDO              (outros: skin tirar APELIDO | skin historico)"
echo "ENVIAR DIAMANTES:   diamantes APELIDO 100     (outros: diamantes saldo APELIDO | diamantes historico)"
if [ -f "$DATA/mercadopago.json" ]; then echo "Recarga de diamantes por PIX: LIGADA."; else echo "Recarga de diamantes por PIX: desligada (para ligar: MP=1 bash instalar_servidor.sh)."; fi
if grep -q '"google"' "$DATA/login_social.json" 2>/dev/null; then echo "Entrar com Gmail: LIGADO."; else echo "Entrar com Gmail: desligado (para ligar: LOGIN=1 bash instalar_servidor.sh)."; fi
if grep -q '"facebook"' "$DATA/login_social.json" 2>/dev/null; then echo "Entrar com Facebook: LIGADO."; else echo "Entrar com Facebook: desligado."; fi
echo "Lembre de liberar no painel da VPS (firewall/security group): UDP 7777, TCP 7778, UDP 7779, UDP 7780, UDP 7781 e UDP 7782 a 7841."
