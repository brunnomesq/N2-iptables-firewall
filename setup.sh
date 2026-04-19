#!/bin/bash
# ATIVIDADE 01 - N2 — Firewalls com iptables: Filter, NAT e Mangle
# Disciplina: CIC7019 - Segurança de Sistemas

set -e

echo "=========================================="
echo " PARTE 1 — Montagem do Ambiente Docker"
echo "=========================================="

echo ""
echo "--- Criando rede interna (net_interna) ---"
docker network create \
  --driver bridge \
  --subnet 172.20.0.0/24 \
  --opt com.docker.network.bridge.name=br-interna \
  net_interna

echo ""
echo "--- Criando rede DMZ (net_dmz) ---"
docker network create \
  --driver bridge \
  --subnet 172.21.0.0/24 \
  --opt com.docker.network.bridge.name=br-dmz \
  net_dmz

echo ""
echo "--- Criando contêiner gateway ---"
docker run -d \
  --name gateway \
  --network net_interna \
  --ip 172.20.0.1 \
  --cap-add NET_ADMIN \
  --cap-add NET_RAW \
  --sysctl net.ipv4.ip_forward=1 \
  alpine sleep infinity

echo ""
echo "--- Conectando gateway à DMZ ---"
docker network connect --ip 172.21.0.1 net_dmz gateway

echo ""
echo "--- Criando contêiner cliente ---"
docker run -d \
  --name cliente \
  --network net_interna \
  --ip 172.20.0.10 \
  alpine sleep infinity

echo ""
echo "--- Criando contêiner webserver (nginx) ---"
docker run -d \
  --name webserver \
  --network net_dmz \
  --ip 172.21.0.10 \
  nginx:alpine

echo ""
echo "--- Instalando iptables no gateway ---"
docker exec gateway apk add --no-cache iptables ip6tables conntrack-tools

echo ""
echo "--- Configurando rotas nos contêineres ---"
docker exec cliente ip route add default via 172.20.0.1
docker exec webserver ip route add 172.20.0.0/24 via 172.21.0.1

echo ""
echo "--- Verificando contêineres em execução ---"
docker ps

echo ""
echo "=========================================="
echo " PARTE 2 — Tabela Filter"
echo "=========================================="

docker exec gateway sh -c '
# 2.1 - Política padrão restritiva
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT ACCEPT

# 2.2 - Loopback sempre permitido
iptables -A INPUT -i lo -j ACCEPT

# 2.3 - Conexões já estabelecidas e relacionadas (stateful)
iptables -A INPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# 2.4 - Permitir cliente (172.20.0.10) acessar HTTP e HTTPS na DMZ
iptables -A FORWARD -s 172.20.0.10 -d 172.21.0.0/24 \
  -p tcp -m multiport --dports 80,443 \
  -m conntrack --ctstate NEW -j ACCEPT

# 2.5 - Bloquear acesso da DMZ à rede interna
iptables -A FORWARD -s 172.21.0.0/24 -d 172.20.0.0/24 -j DROP

# 2.6 - Chain customizada LOG_DROP para Telnet (porta 23)
iptables -N LOG_DROP
iptables -A LOG_DROP -j LOG --log-prefix "LOG_DROP: " --log-level 4
iptables -A LOG_DROP -j DROP
iptables -A INPUT -p tcp --dport 23 -j LOG_DROP
'

echo ""
echo "--- Regras Filter aplicadas ---"
docker exec gateway iptables -L -v -n --line-numbers

echo ""
echo "=========================================="
echo " PARTE 3 — Tabela NAT"
echo "=========================================="

docker exec gateway sh -c '
# 3.1 - MASQUERADE: pacotes da rede interna saem com IP do gateway pela DMZ
iptables -t nat -A POSTROUTING -s 172.20.0.0/24 -o eth1 -j MASQUERADE

# 3.2 - DNAT: porta 8080 do gateway (eth0 = net_interna) redireciona para webserver:80
iptables -t nat -A PREROUTING -i eth0 -p tcp --dport 8080 \
  -j DNAT --to-destination 172.21.0.10:80

# 3.3 - Regra FORWARD correspondente ao DNAT
iptables -A FORWARD -p tcp -d 172.21.0.10 --dport 80 \
  -m conntrack --ctstate NEW -j ACCEPT
'

echo ""
echo "--- Regras NAT aplicadas ---"
docker exec gateway iptables -t nat -L -v -n

echo ""
echo "=========================================="
echo " PARTE 4 — Tabela Mangle"
echo "=========================================="

docker exec gateway sh -c '
# 4.1 - Marcar tráfego HTTP com mark 1 e HTTPS com mark 2
iptables -t mangle -A FORWARD -p tcp --dport 80  -j MARK --set-mark 1
iptables -t mangle -A FORWARD -p tcp --dport 443 -j MARK --set-mark 2

# 4.2 - DSCP EF para tráfego marcado com mark 2 (HTTPS)
iptables -t mangle -A POSTROUTING -m mark --mark 2 \
  -j DSCP --set-dscp-class EF

# 4.3 - Correção automática de MSS para pacotes TCP SYN
iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN \
  -j TCPMSS --clamp-mss-to-pmtu
'

echo ""
echo "--- Regras Mangle aplicadas ---"
docker exec gateway iptables -t mangle -L -v -n

echo ""
echo "=========================================="
echo " TESTES DE VERIFICAÇÃO"
echo "=========================================="

echo ""
echo "--- Teste 2.4: cliente acessa HTTP no webserver ---"
docker exec cliente wget -qO- http://172.21.0.10/ | head -5

echo ""
echo "--- Teste 3.2 (DNAT): cliente acessa webserver via porta 8080 do gateway ---"
docker exec cliente wget -qO- http://172.20.0.1:8080/ | head -5

echo ""
echo "--- Inspecionar redes ---"
docker network inspect net_interna
docker network inspect net_dmz

echo ""
echo "=========================================="
echo " Atividade concluída com sucesso!"
echo "=========================================="
