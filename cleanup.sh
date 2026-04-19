#!/bin/bash
# Limpeza do ambiente Docker

echo "--- Removendo contêineres ---"
docker rm -f gateway cliente webserver 2>/dev/null || true

echo "--- Removendo redes ---"
docker network rm net_interna net_dmz 2>/dev/null || true

echo "--- Ambiente limpo! ---"
docker ps
docker network ls
