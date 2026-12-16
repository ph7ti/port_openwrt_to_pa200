# PA-200 Community Scripts / Loja de Apps LXC (`v5.2.0`)

> **Languages / Idiomas:** [English](../COMMUNITY_SCRIPTS.md) | **Português** | [Español](../es/COMMUNITY_SCRIPTS.md)
>
> [Voltar ao README](../../README.md) | [Guia de Containers LXC](LXC_CONTAINERS.md) | [Repositório Independente (`ph7ti/octeon-openwrt-scripts`)](https://github.com/ph7ti/octeon-openwrt-scripts)

Inspirado no [Proxmox VE Community Scripts](https://community-scripts.org/), o **PA-200 Community Scripts** permite implantar serviços auto-hospedados isolados e prontos para uso dentro de **containers LXC MIPS64 Big-Endian (`mips64_octeonplus`)** em 1 clique — pela interface web LuCI (**Containers (LXC) → App Store / Scripts**) ou via CLI (`pa200-app-deploy`).

> **Conexão com a Internet Necessária:** A partir da **`v5.2.0`**, o catálogo e as receitas ficam em seu próprio repositório independente — **[`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts)** — permitindo evoluir aplicativos e correções sem depender de novas versões de firmware/kernel do PA-200.

---

## 1. Como Funciona

1. **Catálogo Desacoplado + Download Sob Demanda (`v5.2.0`):**
   - Clicar em **Sync Catalog (GitHub)** (ou executar `pa200-app-deploy sync`) baixa **apenas `catalog.json`** (~25 KB, `< 2s`) de [`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts) para `/srv/lxc/.pa200-scripts/`.
   - As receitas individuais (`apps/<app-id>.sh`) são baixadas **sob demanda** somente quando você clica em **Deploy** para aquele serviço, mantendo o firmware enxuto.
2. **Pré-Cache Automático da Imagem Base OpenWrt Lite (`v5.2.0`):**
   - Assim que o PA-200 detecta acesso à internet (`hotplug.d/iface/99-pa200-rootfs-prefetch`), ele sincroniza `catalog.json` e pré-baixa/enxuga automaticamente o rootfs **OpenWrt Lite** (`~2.2 MB`) em segundo plano para `/srv/lxc/.cache/`.
   - Quando você criar seu primeiro container, a imagem base já estará pronta localmente.
3. **Provisionamento Automatizado em 1 Clique:**
   - Usa o rootfs servidor **OpenWrt Lite** (`mips64_octeonplus`), construído a partir do repositório oficial `downloads.openwrt.org` sem LuCI/roteamento doméstico, mantendo `procd`, `netifd`, `dropbear`, `opkg` e `vi`/`vim`, com portas `:80/:443` livres (também suporta `Alpine`/`Gentoo` para receitas customizadas).
   - Configura rede (`dhcp` ou IP estático), **Gateway e DNS separados**, limites de RAM/CPU via `cgroup2`, diretório persistente opcional (`--data-dir /srv/lxc-data/<nome>` → `/data`), `/dev/net/tun` (para VPNs como Tailscale) e autostart.
   - Baixa e executa `apps/<app-id>.sh` dentro do container via `lxc-attach`.
   - Salva metadados em `/srv/lxc/<nome>/.pa200-app.json` para exibir o badge do app e botão direto **Web UI** ao lado do **Console** automático.

---

## 2. Uso via CLI (`pa200-app-deploy`)

```sh
# Listar todos os aplicativos disponíveis no catálogo ativo
pa200-app-deploy list

# Sincronizar o catálogo mais recente do GitHub
pa200-app-deploy sync

# Implantar AdGuard Home com IP estático e DNS personalizado
pa200-app-deploy install adguardhome \
  --name adguard \
  --ip 192.168.1.53/24 \
  --gw 192.168.1.1 \
  --dns 1.1.1.1 \
  --ram 512M \
  --autostart 1

# Implantar broker Mosquitto MQTT com DHCP
pa200-app-deploy install mosquitto --name mqtt --autostart 1
```

---

## 3. Catálogo Curado (Serviços Nativos `mips64_octeonplus` em 10 Categorias)

O catálogo completo e sempre atualizado (com **95+ serviços verificados E2E** cobrindo **VPN & Redes, DNS & Privacidade, Proxy, Produtividade & Ferramentas, Arquivos & Mídia, Monitoramento & Alertas, Autenticação & Segurança, Bancos de Dados, Automação & IoT e Web & Dev**) pode ser consultado diretamente no repositório oficial:

- **Catálogo completo:** [`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts)
- **Tabela de referência em inglês:** [COMMUNITY_SCRIPTS.md (EN)](../COMMUNITY_SCRIPTS.md#3-curated-catalog-81-verified-native-mips64_octeonplus-services-across-10-categories)

---

## 4. Contribuindo com Novas Receitas (OpenWrt, Alpine ou Gentoo)

Adicionar um novo serviço requer apenas **2 arquivos** (sem recompilar o firmware!):

1. **Crie `apps/<app-id>.sh`** (script POSIX `sh` executável que instala e habilita o serviço dentro do container e grava `/root/PA200_APP_INFO.txt`).
2. **Adicione uma entrada em `catalog.json`:**
   ```json
   {
     "id": "my-service",
     "name": "My Service",
     "category": "Web & Dev",
     "distro": "openwrt",
     "arch": "mips64",
     "default_name": "my-service",
     "default_ram": "512M",
     "default_cpus": "0-1",
     "ports": ["8080/tcp"],
     "web_proto": "http",
     "web_port": 8080,
     "web_path": "/",
     "description": "Resumo curto de uma linha do serviço."
   }
   ```
   - Defina `"distro": "alpine"` ou `"distro": "gentoo"` para receitas usando Alpine (`apk`) ou Gentoo (`emerge`).
   - Defina `"needs_tun": true` se o serviço precisar de `/dev/net/tun` dentro do container.
3. Faça merge na `main` — todo PA-200 passa a ver o novo app imediatamente ao clicar em **Sync Catalog (GitHub)**!

---

## 5. Testes Automatizados E2E

Antes de publicar novas receitas, execute [`scripts/test_community_apps.sh`](../../scripts/test_community_apps.sh) contra um PA-200 ativo:

```sh
# Validação completa + deploy real + testes funcionais em todos os apps
./scripts/test_community_apps.sh --host 192.168.0.130

# Apenas validação estática de schema e sintaxe POSIX (offline)
./scripts/test_community_apps.sh --static-only

# Testar um subconjunto específico e preservar containers com erro para inspeção
./scripts/test_community_apps.sh --host 192.168.0.130 --apps "mariadb nginx-php8 postgresql" --keep-failed
```
